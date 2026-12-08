import 'dart:typed_data';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/notification_details.dart' as model;
import 'notification_tap_center.dart';

/// Notificaciones locales de máxima importancia para alertas.
class NotificationService {
  static const String alarmChannelId = 'sismoalert_alarm_v1';
  static const String infoChannelId = 'sismoalert_info_v1';
  static const int alarmNotificationId = 1001;
  static const String _keyExactAlarmAsked = 'exact_alarm_permission_asked';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    const androidInit =
        AndroidInitializationSettings('@drawable/ic_stat_sismo');
    final settings = InitializationSettings(
      android: androidInit,
    );
    await _plugin.initialize(
      settings,
      onDidReceiveNotificationResponse: _onNotificationResponse,
    );

    // Si la app se abrió tocando una notificación local mientras estaba cerrada.
    try {
      final launch = await _plugin.getNotificationAppLaunchDetails();
      final response = launch?.notificationResponse;
      if ((launch?.didNotificationLaunchApp ?? false) &&
          response != null &&
          (response.payload?.trim().isNotEmpty ?? false)) {
        NotificationTapCenter.instance
            .publish(model.NotificationDetails.fromPayload(response.payload));
      }
    } catch (_) {
      // No bloquear el arranque por un detalle de lanzamiento.
    }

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
    try {
      // Android 12+ requires this special permission for exact alarms. Se
      // solicita una sola vez para no abrir Ajustes en cada arranque; si se
      // deniega, el refuerzo usa una alarma inexacta.
      final canExact = await android?.canScheduleExactNotifications();
      if (canExact == false) {
        final prefs = await SharedPreferences.getInstance();
        if (!(prefs.getBool(_keyExactAlarmAsked) ?? false)) {
          await prefs.setBool(_keyExactAlarmAsked, true);
          await android?.requestExactAlarmsPermission();
        }
      }
    } catch (_) {
      // La app sigue funcionando con notificaciones no exactas.
    }
    _initialized = true;
  }

  void _onNotificationResponse(NotificationResponse response) {
    final payload = response.payload;
    if (payload == null || payload.trim().isEmpty) return;
    NotificationTapCenter.instance
        .publish(model.NotificationDetails.fromPayload(payload));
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
    final payload = model.NotificationDetails(
      title: title,
      body: body,
      stateRaw:
          title.toUpperCase().contains('MANUAL') ? 'ALERTA_MANUAL' : 'ALERTA',
      occurredAt: DateTime.now(),
      source: 'Alarma local',
    ).encodePayload();
    await _plugin.show(
      alarmNotificationId,
      title,
      body,
      NotificationDetails(android: androidDetails),
      payload: payload,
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
    final payload = const model.NotificationDetails(
      title: 'PRUEBA DE ALARMA',
      body: 'Simulacro local del teléfono. No es una alerta real.',
      source: 'Prueba local',
      test: true,
    ).encodePayload();
    await _plugin.show(
      alarmNotificationId,
      'PRUEBA DE ALARMA',
      'Simulacro local del teléfono. No es una alerta real.',
      const NotificationDetails(android: androidDetails),
      payload: payload,
    );
  }

  Future<void> cancelAlarm() async {
    await _plugin.cancel(alarmNotificationId);
  }
}
