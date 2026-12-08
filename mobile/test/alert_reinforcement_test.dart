import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sismoalert_mobile/services/alert_reinforcement.dart';
import 'package:sismoalert_mobile/services/notification_service.dart';

class _ScheduledCall {
  const _ScheduledCall({
    required this.id,
    required this.title,
    required this.body,
    required this.when,
    this.payload,
  });

  final int id;
  final String title;
  final String body;
  final DateTime when;
  final String? payload;
}

class _FakeReinforcementSink implements ReinforcementNotificationSink {
  final List<_ScheduledCall> scheduled = <_ScheduledCall>[];
  final List<int> cancelled = <int>[];

  @override
  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime when,
    String? payload,
  }) async {
    scheduled.add(
      _ScheduledCall(
        id: id,
        title: title,
        body: body,
        when: when,
        payload: payload,
      ),
    );
  }

  @override
  Future<void> cancel(int id) async {
    cancelled.add(id);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('schedules one reinforcement with a distinct id after the delay',
      () async {
    final sink = _FakeReinforcementSink();
    final now = DateTime.utc(2026, 12, 7, 10, 0, 0);
    final reinforcement = AlertReinforcement(sink: sink, clock: () => now);

    await reinforcement.schedule(eventId: 'alert-1');

    expect(sink.scheduled, hasLength(1));
    expect(sink.scheduled.single.id,
        AlertReinforcement.reinforcementNotificationId);
    expect(sink.scheduled.single.id,
        isNot(NotificationService.alarmNotificationId));
    expect(
        sink.scheduled.single.when, now.add(AlertReinforcement.defaultDelay));
    expect(sink.scheduled.single.title, contains('REFUERZO'));
    expect(sink.scheduled.single.body, contains('alerta continúa'));
  });

  test('does not schedule twice for the same alert even after the delay',
      () async {
    final sink = _FakeReinforcementSink();
    var now = DateTime.utc(2026, 12, 7, 10, 0, 0);
    final reinforcement = AlertReinforcement(sink: sink, clock: () => now);
    await reinforcement.schedule(eventId: 'alert-1');

    now = now.add(const Duration(minutes: 5));
    await reinforcement.schedule(eventId: 'alert-1');

    expect(sink.scheduled, hasLength(1));
    expect(sink.cancelled, isEmpty);
  });

  test('a polling confirmation never postpones or duplicates the reinforcement',
      () async {
    final sink = _FakeReinforcementSink();
    var now = DateTime.utc(2026, 12, 7, 10, 0, 0);
    final reinforcement = AlertReinforcement(sink: sink, clock: () => now);
    await reinforcement.schedule(eventId: 'alert-1');
    final firstWhen = sink.scheduled.single.when;

    now = now.add(const Duration(seconds: 10));
    await reinforcement.schedule();

    expect(sink.scheduled, hasLength(1));
    expect(sink.scheduled.single.when, firstWhen);
    expect(sink.cancelled, isEmpty);
  });

  test('keeps a reinforcement scheduled by another isolate', () async {
    // El handler de FCM escribe estas claves desde su propio isolate.
    SharedPreferences.setMockInitialValues({
      'alert_reinforcement_for_ms':
          DateTime.utc(2026, 12, 7, 10, 0, 45).millisecondsSinceEpoch,
      'alert_reinforcement_event_id': 'alert-1',
    });
    final sink = _FakeReinforcementSink();
    final reinforcement = AlertReinforcement(sink: sink);

    await reinforcement.schedule(eventId: 'alert-1');

    expect(sink.scheduled, isEmpty);
    expect(sink.cancelled, isEmpty);
  });

  test('a new alert transition replaces the previous pending reinforcement',
      () async {
    final sink = _FakeReinforcementSink();
    final now = DateTime.utc(2026, 12, 7, 10, 0, 0);
    final reinforcement = AlertReinforcement(sink: sink, clock: () => now);
    await reinforcement.schedule(eventId: 'alert-1');

    await reinforcement.schedule(eventId: 'alert-2');

    expect(sink.cancelled, [AlertReinforcement.reinforcementNotificationId]);
    expect(sink.scheduled, hasLength(2));
  });

  test('cancelling clears the record so a later alert can schedule again',
      () async {
    final sink = _FakeReinforcementSink();
    final now = DateTime.utc(2026, 12, 7, 10, 0, 0);
    final reinforcement = AlertReinforcement(sink: sink, clock: () => now);
    await reinforcement.schedule(eventId: 'alert-1');
    await reinforcement.cancel();

    expect(sink.cancelled, [AlertReinforcement.reinforcementNotificationId]);

    await reinforcement.schedule(eventId: 'alert-2');
    expect(sink.scheduled, hasLength(2));
  });

  test('cancelling twice only cancels the fixed id once', () async {
    final sink = _FakeReinforcementSink();
    final reinforcement = AlertReinforcement(sink: sink);
    await reinforcement.schedule(eventId: 'alert-1');

    await reinforcement.cancel();
    await reinforcement.cancel();

    expect(sink.cancelled, [AlertReinforcement.reinforcementNotificationId]);
    expect(sink.scheduled, hasLength(1));
  });

  test('cancelling without a pending reinforcement is a no-op', () async {
    final sink = _FakeReinforcementSink();
    await AlertReinforcement(sink: sink).cancel();
    expect(sink.cancelled, isEmpty);
    expect(sink.scheduled, isEmpty);
  });
}
