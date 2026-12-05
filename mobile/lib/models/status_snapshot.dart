import 'system_state.dart';

class StatusSnapshot {
  const StatusSnapshot({
    required this.state,
    this.source,
    this.receivedAtUtc,
    this.ageMs,
    this.linkState,
    this.staleAfterMs,
  });

  final SystemState state;
  final String? source;
  final DateTime? receivedAtUtc;
  final int? ageMs;
  final String? linkState;
  final int? staleAfterMs;

  factory StatusSnapshot.fromJson(Map<dynamic, dynamic> json) {
    final age = json['ageMs'];
    final staleAfter = json['staleAfterMs'];
    return StatusSnapshot(
      state: SystemState.fromRaw(json['estado'] is String ? json['estado'] as String : null),
      source: json['source'] is String ? json['source'] as String : null,
      receivedAtUtc: json['receivedAtUtc'] is String
          ? DateTime.tryParse(json['receivedAtUtc'] as String)?.toUtc()
          : null,
      ageMs: age is int ? age : int.tryParse(age?.toString() ?? ''),
      linkState: json['linkState'] is String ? json['linkState'] as String : null,
      staleAfterMs: staleAfter is int
          ? staleAfter
          : int.tryParse(staleAfter?.toString() ?? ''),
    );
  }
}
