import 'package:flutter_test/flutter_test.dart';
import 'package:puesto_uco/core/errores.dart';
import 'package:puesto_uco/domain/modelos.dart';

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
}
