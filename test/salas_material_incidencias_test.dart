import 'package:flutter_test/flutter_test.dart';
import 'package:puesto_uco/core/errores.dart';
import 'package:puesto_uco/data/fake/fake_backend.dart';
import 'package:puesto_uco/domain/modelos.dart';
import 'package:puesto_uco/domain/reglas_prestamo.dart';

import 'helpers.dart';

Matcher conCodigo(String codigo) => isA<AppException>().having((e) => e.codigo, 'codigo', codigo);

void main() {
  late RelojFalso reloj;

  setUp(() => reloj = RelojFalso(DateTime(2026, 12, 14, 16, 0)));

  group('Test-08 Salas: liberación por quórum', () {
    Future<Reserva> crear(FakeBackend b) {
      b.usuarioActualId = 'u0';
      return b.reservarSala('s1', reloj.ahora, const Duration(hours: 2), ['e1@uco.es', 'e2@uco.es', 'e3@uco.es']);
    }

    test('con 1 llegada la sala se libera y se avisa a los miembros', () async {
      final b = backendDePrueba(reloj, estudiantes: 4);
      final r = await crear(b);
      expect(b.miembros.where((m) => m.reservaId == r.id).length, 4);
      await b.confirmarLlegada(r.id);
      reloj.avanzar(const Duration(minutes: 16));
      b.procesarVencimientos();
      expect(b.reservas[r.id]!.motivo, MotivoLiberacion.sinQuorum);
      expect(b.avisos.where((a) => a.titulo == 'Sala liberada').length, 4);
    });

    test('con 2 llegadas pasa a Ocupada', () async {
      final b = backendDePrueba(reloj, estudiantes: 4);
      final r = await crear(b);
      await b.confirmarLlegada(r.id);
      b.usuarioActualId = 'u1';
      await b.confirmarLlegada(r.id);
      expect(b.reservas[r.id]!.estado, EstadoReserva.ocupado);
      reloj.avanzar(const Duration(minutes: 16));
      b.procesarVencimientos();
      expect(b.reservas[r.id]!.estado, EstadoReserva.ocupado);
    });

    test('no se puede superar la capacidad', () async {
      final b = backendDePrueba(reloj, estudiantes: 6);
      b.usuarioActualId = 'u0';
      await expectLater(
        b.reservarSala('s1', reloj.ahora, const Duration(hours: 1),
            ['e1@uco.es', 'e2@uco.es', 'e3@uco.es', 'e4@uco.es']),
        throwsA(conCodigo('AFORO')),
      );
    });
  });

  group('Test-11 Préstamo: devolución fuera de plazo y con daños', () {
    test('reglas puras', () {
      final plazo = DateTime(2026, 12, 14, 12);
      final tarde = evaluarDevolucion(devolucion: plazo.add(const Duration(days: 1)), plazo: plazo, conDanos: false);
      expect(tarde.estadoFinal, EstadoMaterial.disponible);
      expect(tarde.sumaStrike, isTrue);
      final danada = evaluarDevolucion(devolucion: plazo, plazo: plazo, conDanos: true);
      expect(danada.estadoFinal, EstadoMaterial.mantenimiento);
      expect(danada.sumaStrike, isFalse);
    });

    test('flujo completo: retirar, devolver tarde y revisar', () async {
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'u0';
      await b.retirarMaterial('m1');
      reloj.avanzar(const Duration(days: 1));
      await b.devolverMaterial('m1');
      b.usuarioActualId = 'staff';
      final pendiente = b.prestamos.values.firstWhere((p) => p.estado == EstadoPrestamo.pendienteRevision);
      await b.confirmarRevision(pendiente.id);
      expect(estadoMaterial(b.recursos['m1']!, b.prestamos.values, reloj.ahora), EstadoMaterial.disponible);
      expect(b.strikes.where((s) => s.usuarioId == 'u0' && s.motivo == MotivoStrike.retraso).length, 1);
    });

    test('con daños pasa a mantenimiento sin strike', () async {
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'u0';
      await b.retirarMaterial('m1');
      await b.devolverMaterial('m1');
      b.usuarioActualId = 'staff';
      final pendiente = b.prestamos.values.firstWhere((p) => p.estado == EstadoPrestamo.pendienteRevision);
      await b.confirmarRevision(pendiente.id, conDanos: true, descripcion: 'Pantalla rota');
      expect(estadoMaterial(b.recursos['m1']!, b.prestamos.values, reloj.ahora), EstadoMaterial.mantenimiento);
      expect(b.strikes, isEmpty);
    });

    test('con un préstamo retrasado no se puede reservar más material', () async {
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'u0';
      await b.retirarMaterial('m1');
      reloj.avanzar(const Duration(hours: 5));
      await expectLater(b.reservarMaterial('m1'), throwsA(conCodigo('PRESTAMO_RETRASADO')));
    });
  });

  group('Test-12 reportarIncidencia: agrupación de avisos repetidos', () {
    test('3 «enchufe» + 1 «silla» = 2 incidencias y 2 avisos al personal', () async {
      final b = backendDePrueba(reloj, estudiantes: 4);
      final futuros = <Future<Object?>>[];
      for (var i = 0; i < 3; i++) {
        b.usuarioActualId = 'u$i';
        futuros.add(b.reportarIncidencia(recursoId: 'p1', tipo: TipoIncidencia.enchufe, utilizable: true));
      }
      b.usuarioActualId = 'u3';
      futuros.add(b.reportarIncidencia(recursoId: 'p1', tipo: TipoIncidencia.silla, utilizable: true));
      await Future.wait(futuros);

      final abiertas = b.incidencias.values.where((i) => i.estado == EstadoIncidencia.abierta).toList();
      expect(abiertas.length, 2);
      expect(abiertas.firstWhere((i) => i.tipo == TipoIncidencia.enchufe).confirmaciones, 3);
      expect(abiertas.firstWhere((i) => i.tipo == TipoIncidencia.silla).confirmaciones, 1);
      expect(b.avisos.where((a) => a.usuarioId == 'staff').length, 2);
    });
  });
}
