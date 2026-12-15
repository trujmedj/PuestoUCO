import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puesto_uco/features/estudio/pomodoro.dart';
import 'package:puesto_uco/providers.dart';
import 'package:puesto_uco/services/notificaciones_service.dart';

import 'helpers.dart';

void main() {
  test('el pomodoro programa una notificación para el fin de cada fase', () async {
    final reloj = RelojFalso(DateTime(2026, 12, 14, 10));
    final b = backendDePrueba(reloj);
    b.usuarioActualId = 'u0';
    final r = await b.reservarPuesto('p1', reloj.ahora, const Duration(hours: 2));
    await b.hacerCheckIn(r.id);

    final notificaciones = NotificacionesEnMemoria();
    final contenedor = ProviderContainer(overrides: [
      backendProvider.overrideWithValue(b),
      notificacionesProvider.overrideWithValue(notificaciones),
    ]);
    addTearDown(contenedor.dispose);

    final pomodoro = contenedor.read(pomodoroProvider.notifier);
    await pomodoro.iniciar();
    final aviso = notificaciones.programadas[IdNotificacion.pomodoro];
    expect(aviso, isNotNull);
    expect(aviso!.$1, reloj.ahora.add(const Duration(minutes: 25)));
    expect(aviso.$2, contains('Descanso'));

    // Pausar cancela la notificación; seguir la vuelve a programar.
    pomodoro.pausarOReanudar();
    expect(notificaciones.programadas.containsKey(IdNotificacion.pomodoro), isFalse);
    pomodoro.pausarOReanudar();
    expect(notificaciones.programadas.containsKey(IdNotificacion.pomodoro), isTrue);

    await pomodoro.terminar();
    expect(notificaciones.programadas, isEmpty);
  });
}
