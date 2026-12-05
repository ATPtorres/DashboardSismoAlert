import 'package:flutter_test/flutter_test.dart';
import 'package:sismoalert_mobile/models/status_snapshot.dart';
import 'package:sismoalert_mobile/models/system_state.dart';

void main() {
  test('parses public status freshness metadata', () {
    final snapshot = StatusSnapshot.fromJson({
      'estado': 'ALERTA',
      'source': 'TELEMETRY',
      'receivedAtUtc': '2026-04-25T10:15:30.000Z',
      'ageMs': 3200,
      'linkState': 'STALE',
      'staleAfterMs': 2500,
    });

    expect(snapshot.state, SystemState.alert);
    expect(snapshot.source, 'TELEMETRY');
    expect(snapshot.receivedAtUtc, DateTime.utc(2026, 4, 25, 10, 15, 30));
    expect(snapshot.ageMs, 3200);
    expect(snapshot.linkState, 'STALE');
    expect(snapshot.staleAfterMs, 2500);
  });

  test('remains compatible with the old status-only response', () {
    final snapshot = StatusSnapshot.fromJson({'estado': 'NORMAL'});
    expect(snapshot.state, SystemState.normal);
    expect(snapshot.source, isNull);
    expect(snapshot.ageMs, isNull);
    expect(snapshot.receivedAtUtc, isNull);
  });
}
