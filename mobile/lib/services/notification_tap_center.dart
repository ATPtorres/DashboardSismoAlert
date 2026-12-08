import 'package:flutter/foundation.dart';

import '../models/notification_details.dart';

/// Puente entre el clic de una notificación y la interfaz.
///
/// Un clic puede ocurrir antes de que la pantalla esté montada (app cerrada o
/// recién iniciada), así que los detalles quedan pendientes hasta que la UI los
/// consume. También descarta el mismo evento repetido cuando FCM entrega la
/// apertura por más de una vía (`getInitialMessage` y `onMessageOpenedApp`).
class NotificationTapCenter {
  NotificationTapCenter._();

  static final NotificationTapCenter instance = NotificationTapCenter._();

  final ValueNotifier<NotificationDetails?> _pending =
      ValueNotifier<NotificationDetails?>(null);

  NotificationDetails? _lastPublished;
  DateTime? _lastPublishedAt;

  void addListener(VoidCallback listener) => _pending.addListener(listener);

  void removeListener(VoidCallback listener) =>
      _pending.removeListener(listener);

  /// Publica los detalles de una notificación abierta.
  void publish(NotificationDetails details) {
    final now = DateTime.now();
    final last = _lastPublished;
    final lastAt = _lastPublishedAt;
    if (last != null &&
        lastAt != null &&
        now.difference(lastAt) < const Duration(seconds: 2) &&
        _sameEvent(last, details)) {
      return;
    }
    _lastPublished = details;
    _lastPublishedAt = now;
    _pending.value = details;
  }

  /// Devuelve y limpia los detalles pendientes, si los hay.
  NotificationDetails? takePending() {
    final details = _pending.value;
    _pending.value = null;
    return details;
  }

  /// Descarta cualquier detalle pendiente. Se usa al iniciar una prueba o al
  /// cambiar de pantalla para no mostrar avisos antiguos.
  void clear() {
    _pending.value = null;
    _lastPublished = null;
    _lastPublishedAt = null;
  }

  bool _sameEvent(NotificationDetails a, NotificationDetails b) {
    return a.eventId == b.eventId &&
        a.title == b.title &&
        a.body == b.body &&
        a.stateRaw == b.stateRaw;
  }
}
