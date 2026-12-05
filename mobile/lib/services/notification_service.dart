import 'dart:typed_data';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Notificaciones locales de máxima importancia para alertas.
class NotificationService {
  static const String alarmChannelId = 'sismoalert_alarm_v1';
  static const String infoChannelId = 'sismoalert_info_v1';
  static const int alarmNotificationId = 1001;

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    const androidInit = AndroidInitializationSettings('@drawable/ic_stat_sismo');
    const settings = InitializationSettings(android: androidInit);
    await _plugin.initialize(settings);

    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    const channel = AndroidNotificationChannel(
      alarmChannelId,
      'Alarma sísmica',
      description: 'Alertas de sismo del edificio',
      importance: Importance.max,
      playSound: true,
      sound: RawResourceAndroidNotificationSound('alarm'),
      enableVibration: true,
      enableLights: true,
    );
    await android?.createNotificationChannel(channel);
    const info = AndroidNotificationChannel(
      infoChannelId,
      'Estado del sistema',
      description: 'Avisos de estado normal enviados por SismoAlert',
      importance: Importance.defaultImportance,
      playSound: false,
      enableVibration: false,
    );
    await android?.createNotificationChannel(info);
    await android?.requestNotificationsPermission();
    _initialized = true;
  }

  Future<void> showAlarm({required String title, required String body}) async {
    final androidDetails = AndroidNotificationDetails(
      alarmChannelId,
      'Alarma sísmica',
      channelDescription: 'Alertas de sismo del edificio',
      importance: Importance.max,
      priority: Priority.max,
      category: AndroidNotificationCategory.alarm,
      fullScreenIntent: true,
      ongoing: true,
      autoCancel: false,
      playSound: true,
      enableVibration: true,
      vibrationPattern: Int64List.fromList(<int>[0, 800, 400, 800, 400, 800]),
      visibility: NotificationVisibility.public,
    );
    await _plugin.show(
      alarmNotificationId,
      title,
      body,
      NotificationDetails(android: androidDetails),
    );
  }

  Future<void> showAlarmTest() async {
    const androidDetails = AndroidNotificationDetails(
      alarmChannelId,
      'Alarma sísmica',
      channelDescription: 'Prueba local de sonido y vibración.',
      importance: Importance.max,
      priority: Priority.max,
      category: AndroidNotificationCategory.alarm,
      fullScreenIntent: false,
      ongoing: false,
      autoCancel: true,
      playSound: true,
      enableVibration: true,
      visibility: NotificationVisibility.public,
    );
    await _plugin.show(
      alarmNotificationId,
      'PRUEBA DE ALARMA',
      'Simulacro local del teléfono. No es una alerta real.',
      const NotificationDetails(android: androidDetails),
    );
  }

  Future<void> cancelAlarm() async {
    await _plugin.cancel(alarmNotificationId);
  }
}
