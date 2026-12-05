import 'package:flutter_test/flutter_test.dart';
import 'package:sismoalert_mobile/models/live_update.dart';
import 'package:sismoalert_mobile/models/push_update.dart';
import 'package:sismoalert_mobile/models/system_state.dart';
import 'package:sismoalert_mobile/services/push_event_gate.dart';

void main() {
  group('PushUpdate', () {
    test('parses the minimal FCM payload', () {
      final update = PushUpdate.fromData({
        'estado': 'ALERTA',
        'transitionId': 'abc123',
        'sequence': '42',
        'sentAt': '2026-12-04T10:00:00Z',
        'manual': '1',
      }, title: 'ALERTA MANUAL', body: 'Abre SismoAlert.');
      expect(update, isNotNull);
      expect(update!.state, SystemState.alert);
      expect(update.eventId, 'abc123');
      expect(update.sequence, 42);
      expect(update.manual, isTrue);
      expect(update.title, 'ALERTA MANUAL');
      expect(update.sentAt, DateTime.utc(2026, 12, 4, 10));
    });

    test('ignores malformed states and preserves bounded unknown future states', () {
      expect(PushUpdate.fromData({}), isNull);
      final unknown = PushUpdate.fromData({'estado': 'FUTURO_ESTADO'});
      expect(unknown, isNotNull);
      expect(unknown!.state, SystemState.unknown);
      expect(unknown.isAlert, isFalse);
      expect(PushUpdate.fromData({'estado': 'ALERTA<script>'}), isNull);
      expect(PushUpdate.fromData({'estado': 'UNRECOGNIZED'}), isNull);
    });

    test('uses transition time rather than delayed delivery time', () {
      final update = PushUpdate.fromData({
        'estado': 'ALERTA',
        'transitionAt': '2026-12-04T09:00:00Z',
        'sentAt': '2026-12-04T10:00:00Z',
      });
      expect(update!.sentAt, DateTime.utc(2026, 12, 4, 9));
    });

    test('recognizes only well-formed device self-test messages', () {
      final testId = 'a' * 64;
      final update = PushUpdate.fromData({
        'estado': 'ALERTA',
        'test': '1',
        'testId': testId,
      });
      expect(update?.testId, testId);
      expect(PushUpdate.fromData({'estado': 'ALERTA', 'test': '1'}), isNull);
    });
  });

  group('PushEventGate', () {
    test('suppresses duplicate transition IDs and older sequences', () {
      final gate = PushEventGate();
      final first = PushUpdate(estadoRaw: 'ALERTA', eventId: 'e1', sequence: 5);
      expect(gate.accept(first), isTrue);
      expect(gate.accept(first), isFalse);
      expect(gate.accept(PushUpdate(estadoRaw: 'ALERTA', eventId: 'e2', sequence: 4)), isFalse);
      expect(gate.accept(PushUpdate(estadoRaw: 'NORMAL', eventId: 'e3', sequence: 6)), isTrue);
    });

    test('rejects a push older than the last authoritative observation', () {
      final gate = PushEventGate();
      final stale = PushUpdate(
        estadoRaw: 'ALERTA',
        eventId: 'old',
        sentAt: DateTime.utc(2026, 12, 4, 9, 0),
      );
      expect(
        gate.accept(stale, lastAuthoritativeUpdate: DateTime.utc(2026, 12, 4, 10, 0)),
        isFalse,
      );
    });

    test('markSeen suppresses a later duplicate without applying it', () {
      final gate = PushEventGate();
      final opened = PushUpdate(estadoRaw: 'ALERTA', eventId: 'open-1', sequence: 7);
      gate.markSeen(opened);
      expect(gate.accept(opened), isFalse);
    });
  });

  group('LiveUpdate', () {
    test('accepts only the minimal public state and rejects older messages', () {
      final update = LiveUpdate.fromJson({
        'type': 'status',
        'estado': 'NORMAL',
        'receivedAt': '2026-12-04T10:00:00Z',
        'nodes': [{'id': 'private'}],
      });
      expect(update, isNotNull);
      expect(update!.state, SystemState.normal);
      final gate = LiveUpdateGate();
      expect(gate.accept(update), isTrue);
      expect(gate.accept(update), isFalse);
      final older = LiveUpdate.fromJson({
        'type': 'status',
        'estado': 'ALERTA',
        'receivedAt': '2026-12-04T09:59:59Z',
      });
      expect(gate.accept(older!), isFalse);
      final unknown = LiveUpdate.fromJson({'type': 'status', 'estado': 'FUTURO_ESTADO'});
      expect(unknown, isNotNull);
      expect(unknown!.state, SystemState.unknown);
      expect(LiveUpdate.fromJson({'type': 'status', 'estado': 'ALERTA<script>'}), isNull);
      expect(LiveUpdate.fromJson({'type': 'status', 'estado': 'UNRECOGNIZED'}), isNull);
    });
  });
}
