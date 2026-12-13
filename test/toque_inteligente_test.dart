import 'package:flutter_test/flutter_test.dart';
import 'package:puesto_uco/core/ajustes.dart';
import 'package:puesto_uco/domain/modelos.dart';
import 'package:puesto_uco/domain/toque_inteligente.dart';

import 'helpers.dart';

void main() {
  final ajustes = Ajustes.normales();
  final ahora = DateTime(2026, 12, 14, 10);

  group('Toque inteligente (RF-05)', () {
    test('mi reserva en estado Reservado sugiere check-in', () async {
      final reloj = RelojFalso(ahora);
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'u0';
      await b.reservarPuesto('p1', ahora, const Duration(hours: 1));
      final c = await b.contextoEtiqueta('tokpuesto1');
      final d = decidirToque(c, ahora, ajustes);
      expect(d.sugerida, AccionEtiqueta.checkIn);
      expect(d.estadoTexto, 'Reservado por ti');
      expect(d.otras, contains(AccionEtiqueta.reportarIncidencia));
    });

    test('puesto ocupado por otra persona no revela quién y no ofrece reservar', () async {
      final reloj = RelojFalso(ahora);
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'u1';
      final r = await b.reservarPuesto('p1', ahora, const Duration(hours: 1));
      await b.hacerCheckIn(r.id);
      b.usuarioActualId = 'u0';
      final c = await b.contextoEtiqueta('tokpuesto1');
      final d = decidirToque(c, ahora, ajustes);
      expect(d.sugerida, isNull);
      expect(d.estadoTexto, 'Ocupado');
      expect(d.explicacion.contains('Estudiante'), isFalse);
    });

    test('puesto libre sugiere reservar ahora', () async {
      final reloj = RelojFalso(ahora);
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'u0';
      final d = decidirToque(await b.contextoEtiqueta('tokpuesto2'), ahora, ajustes);
      expect(d.sugerida, AccionEtiqueta.reservarAhora);
    });

    test('ocupado por mí sin pausas sugiere liberar', () async {
      final reloj = RelojFalso(ahora);
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'u0';
      final r = await b.reservarPuesto('p1', ahora, const Duration(hours: 4));
      await b.hacerCheckIn(r.id);
      b.reservas[r.id] = b.reservas[r.id]!.copyWith(pausasUsadas: 2);
      final d = decidirToque(await b.contextoEtiqueta('tokpuesto1'), ahora, ajustes);
      expect(d.sugerida, AccionEtiqueta.liberar);
    });

    test('material disponible sugiere retirar; prestado a mí sugiere devolver', () async {
      final reloj = RelojFalso(ahora);
      final b = backendDePrueba(reloj);
      b.usuarioActualId = 'u0';
      expect(decidirToque(await b.contextoEtiqueta('tokmat001'), ahora, ajustes).sugerida,
          AccionEtiqueta.retirarMaterial);
      await b.retirarMaterial('m1');
      expect(decidirToque(await b.contextoEtiqueta('tokmat001'), ahora, ajustes).sugerida,
          AccionEtiqueta.devolverMaterial);
    });

    test('etiqueta desconocida lanza error', () async {
      final b = backendDePrueba(RelojFalso(ahora));
      b.usuarioActualId = 'u0';
      await expectLater(b.contextoEtiqueta('no-existe-123'), throwsA(anything));
    });

    test('objeto perdido de otra persona permite avisar al dueño', () async {
      final b = backendDePrueba(RelojFalso(ahora));
      b.objetos['o1'] = const ObjetoPersonal(
          id: 'o1', duenoId: 'u1', nombre: 'Estuche', categoria: 'estuche', token: 'tokobjeto1', perdido: true);
      b.usuarioActualId = 'u0';
      final d = decidirToque(await b.contextoEtiqueta('tokobjeto1'), ahora, ajustes);
      expect(d.sugerida, AccionEtiqueta.avisarDueno);
      await b.avisarDueno('tokobjeto1', 'Lo he dejado en el mostrador');
      expect(b.avisos.where((a) => a.usuarioId == 'u1').length, 1);
      expect(b.avisos.first.cuerpo.contains('e0@uco.es'), isFalse);
    });
  });
}
