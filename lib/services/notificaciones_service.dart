import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdatos;
import 'package:timezone/timezone.dart' as tz;

/// Notificaciones locales programadas (RF-06): llegan aunque la app esté en
/// segundo plano o cerrada. Detrás de una interfaz para poder sustituirla en
/// los tests.
abstract interface class NotificacionesService {
  Future<void> iniciar();

  /// Programa (o sustituye, si ya existe [id]) una notificación para [cuando].
  Future<void> programar({required int id, required DateTime cuando, required String titulo, required String cuerpo});

  Future<void> cancelar(int id);
}

/// Identificadores fijos: programar con el mismo id sustituye a la anterior.
class IdNotificacion {
  IdNotificacion._();
  static const pomodoro = 7001;
}

class NotificacionesLocales implements NotificacionesService {
  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _lista = false;

  static const _detalles = NotificationDetails(
    android: AndroidNotificationDetails(
      'puestouco_avisos',
      'Pomodoro y vencimientos',
      channelDescription: 'Fin de cada fase del pomodoro y avisos de reservas',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  @override
  Future<void> iniciar() async {
    try {
      tzdatos.initializeTimeZones();
      tz.setLocalLocation(tz.getLocation('Europe/Madrid'));
      await _plugin.initialize(
        const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      );
      // Android 13+ pide permiso para mostrar notificaciones.
      await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      _lista = true;
    } catch (_) {
      _lista = false; // sin notificaciones la app sigue funcionando
    }
  }

  @override
  Future<void> programar(
      {required int id, required DateTime cuando, required String titulo, required String cuerpo}) async {
    if (!_lista) return;
    if (!cuando.isAfter(DateTime.now())) {
      await _plugin.show(id, titulo, cuerpo, _detalles);
      return;
    }
    final momento = tz.TZDateTime.from(cuando, tz.local);
    try {
      // Hora exacta si el sistema lo permite (alarmas exactas activadas)...
      await _plugin.zonedSchedule(id, titulo, cuerpo, momento, _detalles,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime);
    } on PlatformException {
      // ...y si no, aproximada (Android puede retrasarla un poco).
      await _plugin.zonedSchedule(id, titulo, cuerpo, momento, _detalles,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime);
    }
  }

  @override
  Future<void> cancelar(int id) async {
    if (!_lista) return;
    await _plugin.cancel(id);
  }
}

/// Para tests y plataformas sin notificaciones: guarda lo programado.
class NotificacionesEnMemoria implements NotificacionesService {
  final Map<int, (DateTime, String, String)> programadas = {};

  @override
  Future<void> iniciar() async {}

  @override
  Future<void> programar(
      {required int id, required DateTime cuando, required String titulo, required String cuerpo}) async {
    programadas[id] = (cuando, titulo, cuerpo);
  }

  @override
  Future<void> cancelar(int id) async {
    programadas.remove(id);
  }
}
