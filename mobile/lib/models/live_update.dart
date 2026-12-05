import 'system_state.dart';

/// Mensaje mínimo del WebSocket de primer plano. Solo contiene el estado
/// público; nunca incluye sectores, nodos, coordenadas ni diagnósticos.
class LiveUpdate {
  const LiveUpdate({
    required this.estadoRaw,
    this.receivedAt,
    this.sequence,
  });

  final String estadoRaw;
  final DateTime? receivedAt;
  final int? sequence;

  SystemState get state => SystemState.fromRaw(estadoRaw);

  static LiveUpdate? fromJson(Map<String, dynamic> json) {
    if (json['type'] != null && json['type'] != 'status') return null;
    final raw = (json['estado'] ?? '').toString().trim();
    if (raw.isEmpty ||
        raw.length > 40 ||
        !RegExp(
          r'^(NORMAL|ALERTA|ALERTA_MANUAL|SIN_ENLACE|REFERENCIA|ERROR_SENSOR|DESCONOCIDO|FUTURO_[A-Z][A-Z0-9_]{0,31})$',
        ).hasMatch(raw)) {
      return null;
    }
    final receivedRaw = json['receivedAt']?.toString();
    final sequenceRaw = json['sequence'];
    return LiveUpdate(
      estadoRaw: raw,
      receivedAt: receivedRaw == null ? null : DateTime.tryParse(receivedRaw),
      sequence: sequenceRaw is int
          ? sequenceRaw
          : int.tryParse(sequenceRaw?.toString() ?? ''),
    );
  }
}
