import 'system_state.dart';

/// Una alerta recibida y guardada en el historial local de la app.
///
/// Solo se persiste en el dispositivo (SharedPreferences): tipo de alerta y
/// momento en que se recibió. No se consulta ni se envía a ningún servidor.
class AlertHistoryEntry {
  const AlertHistoryEntry({
    required this.state,
    required this.createdAt,
  });

  factory AlertHistoryEntry.fromJson(Map<String, dynamic> json) {
    final createdAtMs = json['createdAtMs'];
    return AlertHistoryEntry(
      state: SystemState.fromRaw(json['state'] as String?),
      createdAt: createdAtMs is int
          ? DateTime.fromMillisecondsSinceEpoch(createdAtMs)
          : DateTime.now(),
    );
  }

  /// Tipo de alerta (ALERTA, ALERTA MANUAL, …).
  final SystemState state;

  /// Momento local en que se recibió.
  final DateTime createdAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'state': state.raw,
        'createdAtMs': createdAt.millisecondsSinceEpoch,
      };
}
