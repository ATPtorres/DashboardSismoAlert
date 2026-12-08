import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../models/notification_details.dart' as model;
import 'notification_service.dart';

/// Contrato usado por [StatusController] para programar y cancelar el único
/// refuerzo de una alerta. Se mantiene abstracto para poder probar la lógica
/// sin canales de plataforma.
abstract interface class ReinforcementScheduler {
  Future<void> schedule({String? eventId});
  Future<void> cancel();
}

/// Abstracción mínima del plugin de notificaciones locales. Permite inyectar
/// un doble de prueba sin inicializar Android.
abstract interface class ReinforcementNotificationSink {
  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime when,
    String? payload,
  });

  Future<void> cancel(int id);
}

/// Programa una segunda notificación crítica (refuerzo) entre 30 y 60 segundos
/// después de una alerta real. Solo puede existir un refuerzo pendiente por
/// ciclo de alerta: la primera notificación la muestra FCM o la alarma local.
///
/// El registro se guarda en SharedPreferences porque el handler de FCM de
/// segundo plano y el isolate principal son procesos distintos. Se limpia en
/// cuanto el estado vuelve a NORMAL o cambia de ciclo.
class AlertReinforcement implements ReinforcementScheduler {
  AlertReinforcement({
    ReinforcementNotificationSink? sink,
    Duration delay = defaultDelay,
    DateTime Function()? clock,
  })  : _sink = sink ?? PluginReinforcementNotificationSink(),
        _delay = delay,
        _clock = clock ?? DateTime.now;

  static const Duration defaultDelay = Duration(seconds: 45);
  static const int reinforcementNotificationId =
      NotificationService.alarmNotificationId + 1;
  static const String reinforcementTitle = 'ALERTA SÍSMICA · REFUERZO';
  static const String reinforcementBody =
      'La alerta continúa activa. Evacúa ahora siguiendo el plan de evacuación.';

  static const String _keyScheduledFor = 'alert_reinforcement_for_ms';
  static const String _keyEventId = 'alert_reinforcement_event_id';

  final ReinforcementNotificationSink _sink;
  final Duration _delay;
  final DateTime Function() _clock;

  /// Programa el refuerzo si no existe uno para este mismo ciclo de alerta.
  ///
  /// - Una entrega duplicada del mismo `eventId` no crea otra notificación,
  ///   aunque el refuerzo ya haya sonado.
  /// - Una confirmación por sondeo (`eventId == null`) nunca pospone ni
  ///   duplica el refuerzo ya programado.
  /// - Una transición de alerta distinta reemplaza el refuerzo anterior para
  ///   mantener como máximo una notificación de refuerzo pendiente.
  @override
  Future<void> schedule({String? eventId}) async {
    final prefs = await SharedPreferences.getInstance();
    // El handler de FCM corre en otro isolate con su propia caché. Sin recargar
    // se podría repetir la cuenta atrás de un refuerzo ya programado.
    await prefs.reload();
    final hasPending = prefs.getInt(_keyScheduledFor) != null;
    final pendingEvent = prefs.getString(_keyEventId);
    if (hasPending) {
      if (eventId == null || pendingEvent == null || pendingEvent == eventId) {
        return;
      }
      // Nuevo ciclo de alerta: se descarta el refuerzo pendiente anterior.
      await _sink.cancel(reinforcementNotificationId);
    }

    final now = _clock();
    final when = now.add(_delay);
    final payload = model.NotificationDetails(
      title: reinforcementTitle,
      body: reinforcementBody,
      stateRaw: 'ALERTA',
      occurredAt: when,
      eventId: eventId,
      source: 'Refuerzo de alerta',
    ).encodePayload();
    try {
      await _sink.schedule(
        id: reinforcementNotificationId,
        title: reinforcementTitle,
        body: reinforcementBody,
        when: when,
        payload: payload,
      );
    } catch (_) {
      // Sin canal/permiso disponible no se guarda un refuerzo fantasma.
      await prefs.remove(_keyScheduledFor);
      await prefs.remove(_keyEventId);
      return;
    }
    await prefs.setInt(_keyScheduledFor, when.millisecondsSinceEpoch);
    if (eventId != null) {
      await prefs.setString(_keyEventId, eventId);
    } else {
      await prefs.remove(_keyEventId);
    }
  }

  /// Cancela el refuerzo pendiente o ya visible. La recarga evita depender de
  /// la caché de este isolate cuando el handler de FCM fue quien lo programó.
  @override
  Future<void> cancel() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    if (prefs.getInt(_keyScheduledFor) == null) return;
    try {
      await _sink.cancel(reinforcementNotificationId);
    } catch (_) {
      // Se conserva el registro para reintentar en la siguiente confirmación.
      return;
    }
    await prefs.remove(_keyScheduledFor);
    await prefs.remove(_keyEventId);
  }
}

/// Implementación con `flutter_local_notifications`.
///
/// Usa el mismo canal de máxima importancia y el mismo sonido de alarma que la
/// notificación inicial, pero con un ID distinto, por lo que Android vuelve a
/// reproducir sonido y vibración. En Android 12+ intenta usar una alarma exacta
/// y, si el usuario no concedió `SCHEDULE_EXACT_ALARM`, cae a una alarma
/// inexacta sin bloquear la alerta.
class PluginReinforcementNotificationSink
    implements ReinforcementNotificationSink {
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  Future<void>? _initializing;

  Future<void> _ensureInitialized() {
    return _initializing ??= _initialize();
  }

  Future<void> _initialize() async {
    const androidInit =
        AndroidInitializationSettings('@drawable/ic_stat_sismo');
    const settings = InitializationSettings(android: androidInit);
    await _plugin.initialize(settings);

    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    const channel = AndroidNotificationChannel(
      NotificationService.alarmChannelId,
      'Alarma sísmica',
      description: 'Alertas de sismo del edificio',
      importance: Importance.max,
      playSound: true,
      sound: RawResourceAndroidNotificationSound('alarm'),
      enableVibration: true,
      enableLights: true,
    );
    await android?.createNotificationChannel(channel);
  }

  @override
  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime when,
    String? payload,
  }) async {
    await _ensureInitialized();
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final exactAllowed =
        await android?.canScheduleExactNotifications() ?? false;
    final scheduled = tz.TZDateTime.from(when.toUtc(), tz.UTC);
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        NotificationService.alarmChannelId,
        'Alarma sísmica',
        channelDescription: 'Alertas de sismo del edificio',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.alarm,
        fullScreenIntent: false,
        ongoing: false,
        autoCancel: true,
        playSound: true,
        sound: const RawResourceAndroidNotificationSound('alarm'),
        enableVibration: true,
        vibrationPattern: Int64List.fromList(<int>[0, 800, 400, 800, 400, 800]),
        visibility: NotificationVisibility.public,
        audioAttributesUsage: AudioAttributesUsage.alarm,
      ),
    );

    Future<void> scheduleWith(AndroidScheduleMode mode) {
      return _plugin.zonedSchedule(
        id,
        title,
        body,
        scheduled,
        details,
        androidScheduleMode: mode,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        payload: payload ?? 'alert-reinforcement',
      );
    }

    final preferred = exactAllowed
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
    try {
      await scheduleWith(preferred);
    } on PlatformException {
      if (preferred == AndroidScheduleMode.inexactAllowWhileIdle) rethrow;
      // El permiso exacto puede haber cambiado entre la comprobación y la
      // programación. El refuerzo sigue siendo válido como alarma inexacta.
      await scheduleWith(AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }

  @override
  Future<void> cancel(int id) async {
    await _ensureInitialized();
    await _plugin.cancel(id);
  }
}
