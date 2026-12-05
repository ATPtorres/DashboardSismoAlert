import '../models/live_update.dart';
import '../models/push_update.dart';

/// Suprime eventos push duplicados o claramente anteriores a la última
/// observación autoritativa. No sustituye la reconciliación con la API.
class PushEventGate {
  PushEventGate({String? lastEventId, int? lastSequence})
      : _lastEventId = lastEventId,
        _lastSequence = lastSequence;

  String? _lastEventId;
  int? _lastSequence;

  bool accept(
    PushUpdate update, {
    DateTime? lastAuthoritativeUpdate,
    Duration clockSkew = const Duration(seconds: 60),
  }) {
    if (!update.isValid) return false;
    final eventId = update.eventId;
    if (eventId != null && eventId == _lastEventId) return false;
    final sequence = update.sequence;
    if (sequence != null && _lastSequence != null && sequence <= _lastSequence!) {
      return false;
    }
    final sentAt = update.sentAt;
    if (sentAt != null &&
        lastAuthoritativeUpdate != null &&
        sentAt.isBefore(lastAuthoritativeUpdate.subtract(clockSkew))) {
      return false;
    }
    if (eventId != null) _lastEventId = eventId;
    if (sequence != null) _lastSequence = sequence;
    return true;
  }

  void reset() {
    _lastEventId = null;
    _lastSequence = null;
  }

  /// Marca un evento como visto sin aplicarlo a la UI (por ejemplo, al abrir
  /// una notificación y reconciliar con la API).
  void markSeen(PushUpdate update) {
    if (update.eventId != null) _lastEventId = update.eventId;
    if (update.sequence != null) _lastSequence = update.sequence;
  }
}

/// Descarta mensajes WebSocket repetidos o con marca de tiempo anterior.
class LiveUpdateGate {
  DateTime? _lastReceivedAt;

  bool accept(LiveUpdate update) {
    final receivedAt = update.receivedAt;
    if (receivedAt != null && _lastReceivedAt != null && !receivedAt.isAfter(_lastReceivedAt!)) {
      return false;
    }
    if (receivedAt != null) _lastReceivedAt = receivedAt;
    return true;
  }

  void reset() => _lastReceivedAt = null;
}
