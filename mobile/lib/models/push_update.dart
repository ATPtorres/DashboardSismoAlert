import 'system_state.dart';

/// Evento recibido por FCM. Es una pista de transición: la app siempre
/// reconcilia después con `GET /api/public/status`.
class PushUpdate {
  const PushUpdate({
    required this.estadoRaw,
    this.eventId,
    this.sequence,
    this.sentAt,
    this.manual = false,
    this.testId,
    this.title,
    this.body,
  });

  final String estadoRaw;
  final String? eventId;
  final int? sequence;
  final DateTime? sentAt;
  final bool manual;
  final String? testId;
  final String? title;
  final String? body;

  SystemState get state => SystemState.fromRaw(estadoRaw);
  bool get isAlert => state.triggersAlarm;
  bool get isValid => state != SystemState.unknown;

  static PushUpdate? fromData(
    Map<String, dynamic> data, {
    String? title,
    String? body,
  }) {
    final raw = (data['estado'] ?? data['state'] ?? '').toString().trim();
    if (raw.isEmpty ||
        raw.length > 40 ||
        !RegExp(
          r'^(NORMAL|ALERTA|ALERTA_MANUAL|SIN_ENLACE|REFERENCIA|ERROR_SENSOR|DESCONOCIDO|FUTURO_[A-Z][A-Z0-9_]{0,31})$',
        ).hasMatch(raw)) {
      return null;
    }
    final parsed = SystemState.fromRaw(raw);
    final eventId = (data['transitionId'] ?? data['eventId'] ?? '').toString();
    final sequenceRaw = data['sequence'];
    final sequence = sequenceRaw is int
        ? sequenceRaw
        : int.tryParse(sequenceRaw?.toString() ?? '');
    final sentRaw = data['sentAt']?.toString();
    final sentAt = sentRaw == null ? null : DateTime.tryParse(sentRaw);
    final transitionRaw = data['transitionAt']?.toString();
    final transitionAt = transitionRaw == null ? null : DateTime.tryParse(transitionRaw);
    final manualRaw = (data['manual'] ?? '').toString().toLowerCase();
    final manual = manualRaw == '1' || manualRaw == 'true';
    final testRaw = (data['test'] ?? '').toString().toLowerCase();
    final testId = (data['testId'] ?? '').toString();
    final isTest = testRaw == '1' || testRaw == 'true';
    if (isTest && !RegExp(r'^[a-f0-9]{64}$').hasMatch(testId)) return null;
    return PushUpdate(
      estadoRaw: parsed.raw,
      eventId: eventId.isEmpty ? null : eventId,
      sequence: sequence,
      sentAt: transitionAt ?? sentAt,
      manual: manual,
      testId: isTest ? testId : null,
      title: title,
      body: body,
    );
  }
}
