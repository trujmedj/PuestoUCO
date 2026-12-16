import 'package:flutter_test/flutter_test.dart';
import 'package:puesto_uco/core/ajustes.dart';
import 'package:puesto_uco/core/errores.dart';
import 'package:puesto_uco/domain/modelos.dart';
import 'package:puesto_uco/features/puestos/reservar_puesto_sheet.dart';

import 'helpers.dart';

Matcher conCodigo(String codigo) => isA<AppException>().having((e) => e.codigo, 'codigo', codigo);

void main() {
  late RelojFalso reloj;

  setUp(() => reloj = RelojFalso(DateTime(2026, 12, 14, 10, 0)));

  group('Test-03 Vencimientos: check-in fuera de la ventana', () {
    test('a los 14:59 se acepta', () async {
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'u0';
      final r = await b.reservarPuesto('p1', reloj.ahora, const Duration(hours: 2));
      reloj.avanzar(const Duration(minutes: 14, seconds: 59));
      await b.hacerCheckIn(r.id);
      expect(b.reservas[r.id]!.estado, EstadoReserva.ocupado);
    });

    test('a los 15:01 se rechaza con VENTANA_VENCIDA', () async {
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'u0';
      final r = await b.reservarPuesto('p1', reloj.ahora, const Duration(hours: 2));
      reloj.avanzar(const Duration(minutes: 15, seconds: 1));
      await expectLater(b.hacerCheckIn(r.id), throwsA(conCodigo('VENTANA_VENCIDA')));
      expect(b.reservas[r.id]!.estado, isNot(EstadoReserva.ocupado));
    });

    test('fuera de la red de la universidad se rechaza', () async {
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'u0';
      await b.setEnRedUniversidad(false);
      final r = await b.reservarPuesto('p1', reloj.ahora, const Duration(hours: 1));
      await expectLater(b.hacerCheckIn(r.id), throwsA(conCodigo('FUERA_RED')));
    });
  });

  group('Test-04 reservarPuesto: concurrencia', () {
    test('20 usuarios a la vez: exactamente 1 reserva', () async {
      final b = backendDePrueba(reloj, estudiantes: 20);
      final futuros = <Future<Object?>>[];
      for (var i = 0; i < 20; i++) {
        b.usuarioActualId = 'u$i'; // cada petición lleva su propia sesión
        futuros.add(b
            .reservarPuesto('p1', reloj.ahora, const Duration(hours: 1))
            .then<Object?>((r) => r, onError: (Object e) => e));
      }
      final resultados = await Future.wait(futuros);
      final ok = resultados.whereType<Reserva>().length;
      final yaReservado =
          resultados.whereType<AppException>().where((e) => e.codigo == 'YA_RESERVADO').length;
      expect(ok, 1);
      expect(yaReservado, 19);
      expect(b.reservas.values.where((r) => r.recursoId == 'p1' && r.estado.activa).length, 1);
    });
  });

  group('Test-05 una reserva de puesto activa por persona', () {
    test('segundo puesto LIMITE_RESERVAS, la sala sí se crea', () async {
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'u0';
      await b.reservarPuesto('p1', reloj.ahora, const Duration(hours: 1));
      await expectLater(
          b.reservarPuesto('p2', reloj.ahora, const Duration(hours: 1)), throwsA(conCodigo('LIMITE_RESERVAS')));
      expect(b.reservas.values.where((r) => r.recursoId == 'p2').isEmpty, isTrue);
      final sala = await b.reservarSala('s1', reloj.ahora, const Duration(hours: 1), const []);
      expect(sala.estado, EstadoReserva.reservado);
    });
  });

  group('Test-06 procesarVencimientos: liberación y penalización', () {
    test('libera sin check-in y pausa vencida; tercer no-show bloquea 48 h', () async {
      final b = backendDePrueba(reloj);
      // u0 ya tiene 2 no-shows en los últimos 14 días.
      for (final d in [3, 7]) {
        b.strikes.add(Strike(
            usuarioId: 'u0', fecha: reloj.ahora.subtract(Duration(days: d)), motivo: MotivoStrike.noShow));
      }
      b.usuarioActualId = 'u0';
      final sinCheckIn = await b.reservarPuesto('p1', reloj.ahora, const Duration(hours: 2));
      b.usuarioActualId = 'u1';
      final conPausa = await b.reservarPuesto('p2', reloj.ahora, const Duration(hours: 2));
      await b.hacerCheckIn(conPausa.id);
      await b.pausar(conPausa.id);

      reloj.avanzar(const Duration(minutes: 31));
      b.procesarVencimientos();

      expect(b.reservas[sinCheckIn.id]!.motivo, MotivoLiberacion.noShow);
      expect(b.reservas[conPausa.id]!.motivo, MotivoLiberacion.pausaVencida);
      expect(b.estadoRecurso(b.recursos['p1']!, reloj.ahora), EstadoRecurso.libre);
      expect(b.estadoRecurso(b.recursos['p2']!, reloj.ahora), EstadoRecurso.libre);
      final u0 = b.perfiles['u0']!;
      expect(u0.penalizado(reloj.ahora), isTrue);
      expect(u0.bloqueadoHasta, reloj.ahora.add(const Duration(hours: 48)));
      expect(b.eventos.where((e) => e.tipo == 'reserva_noShow').length, 1);
      expect(b.eventos.where((e) => e.tipo == 'penalizacion').length, 1);

      b.usuarioActualId = 'u0';
      await expectLater(
          b.reservarPuesto('p1', reloj.ahora, const Duration(hours: 1)), throwsA(conCodigo('PENALIZADO')));
    });
  });

  group('Pausas y ampliación', () {
    test('máximo 2 pausas al día', () async {
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'u0';
      final r = await b.reservarPuesto('p1', reloj.ahora, const Duration(hours: 4));
      await b.hacerCheckIn(r.id);
      for (var i = 0; i < 2; i++) {
        await b.pausar(r.id);
        reloj.avanzar(const Duration(minutes: 5));
        await b.reanudar(r.id);
      }
      await expectLater(b.pausar(r.id), throwsA(conCodigo('SIN_PAUSAS')));
    });

    test('no se amplía si la franja siguiente está reservada', () async {
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'u0';
      final r = await b.reservarPuesto('p1', reloj.ahora, const Duration(hours: 1));
      await b.hacerCheckIn(r.id);
      b.usuarioActualId = 'u1';
      await b.reservarPuesto('p1', reloj.ahora.add(const Duration(hours: 1)), const Duration(hours: 1));
      b.usuarioActualId = 'u0';
      await expectLater(
          b.ampliarReserva(r.id, const Duration(minutes: 30)), throwsA(conCodigo('SIGUIENTE_RESERVADA')));
    });
  });

  group('Horario de la biblioteca', () {
    test('no se reserva ni se amplía más allá del cierre', () async {
      final b = backendDePrueba(reloj); // 10:00
      b.usuarioActualId = 'staff';
      await b.setHorario(8 * 60, 12 * 60); // 08:00-12:00
      b.usuarioActualId = 'u0';
      await expectLater(b.reservarPuesto('p1', reloj.ahora, const Duration(hours: 3)),
          throwsA(conCodigo('FUERA_HORARIO')));
      final r = await b.reservarPuesto('p1', reloj.ahora, const Duration(hours: 1));
      await b.hacerCheckIn(r.id);
      await expectLater(b.ampliarReserva(r.id, const Duration(minutes: 90)), throwsA(conCodigo('CIERRE')));
      await b.ampliarReserva(r.id, const Duration(minutes: 60));
      expect(b.reservas[r.id]!.fin, DateTime(2026, 12, 14, 12));
    });

    test('solo el personal cambia el horario', () async {
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'u0';
      await expectLater(b.setHorario(8 * 60, 20 * 60), throwsA(conCodigo('SOLO_PERSONAL')));
      b.usuarioActualId = 'staff';
      await expectLater(b.setHorario(20 * 60, 8 * 60), throwsA(conCodigo('HORARIO')));
    });
  });

  group('Etiquetas y objetos', () {
    test('al grabar una etiqueta nueva la anterior deja de funcionar', () async {
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'staff';
      await b.vincularEtiqueta('p1', 'tnueva123');
      await expectLater(b.contextoEtiqueta('tokpuesto1'), throwsA(isA<AppException>()));
      final c = await b.contextoEtiqueta('tnueva123');
      expect(c.token, 'tnueva123');
      b.usuarioActualId = 'u0';
      await expectLater(b.vincularEtiqueta('p1', 'totra4567'), throwsA(conCodigo('SOLO_PERSONAL')));
    });

    test('un objeto se puede registrar sin etiqueta', () async {
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'u0';
      await b.registrarObjeto(nombre: 'Botella', categoria: 'botella');
      final o = b.objetos.values.single;
      expect(o.token, isEmpty);
      await b.marcarPerdido(o.id, true);
      expect(b.objetos[o.id]!.perdido, isTrue);
    });
  });

  group('Reserva in situ atómica (ocuparPuestoAhora)', () {
    test('ocupa el puesto directamente con check-in hecho', () async {
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'u0';
      final r = await b.ocuparPuestoAhora('p1', const Duration(hours: 2));
      expect(r.estado, EstadoReserva.ocupado);
      expect(r.checkIn, isNotNull);
      expect(b.reservas.length, 1);
    });

    test('si falla por red no deja ninguna reserva cancelada en el historial', () async {
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'u0';
      await b.setEnRedUniversidad(false);
      await expectLater(b.ocuparPuestoAhora('p1', const Duration(hours: 2)), throwsA(conCodigo('FUERA_RED')));
      expect(b.reservas, isEmpty);
    });
  });

  group('Horas de inicio disponibles y ampliación hasta cierre', () {
    test('excluye las horas que ya están reservadas por otras personas', () {
      final ajustes = Ajustes.normales(); // 08:30-21:30
      final ahora = DateTime(2026, 12, 16, 13, 10);
      final ocupados = [
        Periodo(DateTime(2026, 12, 16, 14, 0), DateTime(2026, 12, 16, 16, 0)),
      ];
      final opciones = opcionesInicioDisponibles(ahora, ajustes, manana: false, ocupados: ocupados);
      expect(opciones, contains(null)); // Ahora mismo (13:10) está libre (>= 15 min antes de 14:00)
      expect(opciones, contains(DateTime(2026, 12, 16, 13, 30)));
      expect(opciones, isNot(contains(DateTime(2026, 12, 16, 14, 0))));
      expect(opciones, isNot(contains(DateTime(2026, 12, 16, 14, 30))));
      expect(opciones, isNot(contains(DateTime(2026, 12, 16, 15, 0))));
      expect(opciones, isNot(contains(DateTime(2026, 12, 16, 15, 30))));
      expect(opciones, contains(DateTime(2026, 12, 16, 16, 0)));

      // Si ahora cae dentro de la reserva ajena, tampoco se ofrece «Ahora mismo».
      final enMedio = opcionesInicioDisponibles(
        DateTime(2026, 12, 16, 14, 20),
        ajustes,
        manana: false,
        ocupados: ocupados,
      );
      expect(enMedio, isNot(contains(null)));
      expect(enMedio.first, DateTime(2026, 12, 16, 16, 0));
    });

    test('permite ampliar más de 4 horas hasta la hora de cierre', () async {
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'u0';
      final r = await b.ocuparPuestoAhora('p1', const Duration(hours: 2)); // 10:00-12:00
      // Ampliar 6 horas hasta las 18:00 (antes del cierre a las 21:30).
      await b.ampliarReserva(r.id, const Duration(hours: 6));
      expect(b.reservas[r.id]!.fin, DateTime(2026, 12, 14, 18, 0));
    });

    test('AppException.desdeCodigo ignora «Bad Request» genérico de PostgREST', () {
      final e = AppException.desdeCodigo('DURACION', 'Bad Request');
      expect(e.mensaje, AppException.duracion.mensaje);
      final custom = AppException.desdeCodigo('CIERRE', 'No se puede ampliar más allá del cierre (21:30).');
      expect(custom.mensaje, 'No se puede ampliar más allá del cierre (21:30).');
    });
  });

  group('Administración de objetos personales', () {
    test('permite modificar, cambiar/quitar etiqueta y eliminar si no está perdido', () async {
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'u0';
      await b.registrarObjeto(nombre: 'Mochila verde', categoria: 'mochila', descripcion: 'Con llavero');
      final o = b.objetos.values.last;

      await b.modificarObjeto(o.id, nombre: 'Mochila gris', categoria: 'portatil', descripcion: 'Actualizada');
      expect(b.objetos[o.id]!.nombre, 'Mochila gris');
      expect(b.objetos[o.id]!.categoria, 'portatil');
      expect(b.objetos[o.id]!.descripcion, 'Actualizada');

      await b.vincularEtiquetaObjeto(o.id, 'toknuevo123');
      expect(b.objetos[o.id]!.token, 'toknuevo123');

      await b.vincularEtiquetaObjeto(o.id, null);
      expect(b.objetos[o.id]!.token, isEmpty);

      await b.eliminarObjeto(o.id);
      expect(b.objetos.containsKey(o.id), isFalse);
    });

    test('bloquea modificar, cambiar etiqueta y eliminar mientras el objeto está perdido', () async {
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'u0';
      await b.registrarObjeto(nombre: 'Botella azul', categoria: 'botella', token: 'tokbotella1');
      final o = b.objetos.values.last;
      await b.marcarPerdido(o.id, true);

      await expectLater(
        b.modificarObjeto(o.id, nombre: 'Otra', categoria: 'otro'),
        throwsA(isA<AppException>().having((e) => e.codigo, 'codigo', 'OBJETO_PERDIDO')),
      );
      await expectLater(
        b.vincularEtiquetaObjeto(o.id, null),
        throwsA(isA<AppException>().having((e) => e.codigo, 'codigo', 'OBJETO_PERDIDO')),
      );
      await expectLater(
        b.eliminarObjeto(o.id),
        throwsA(isA<AppException>().having((e) => e.codigo, 'codigo', 'OBJETO_PERDIDO')),
      );

      // Al marcarlo como recuperado, vuelve a poderse eliminar.
      await b.marcarPerdido(o.id, false);
      await b.eliminarObjeto(o.id);
      expect(b.objetos.containsKey(o.id), isFalse);
    });
  });
}
