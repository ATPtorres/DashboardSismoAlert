import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sismoalert_mobile/controller/status_controller.dart';
import 'package:sismoalert_mobile/models/live_update.dart';
import 'package:sismoalert_mobile/models/push_update.dart';
import 'package:sismoalert_mobile/models/status_snapshot.dart';
import 'package:sismoalert_mobile/models/system_state.dart';
import 'package:sismoalert_mobile/services/alarm_service.dart';
import 'package:sismoalert_mobile/services/alert_reinforcement.dart';
import 'package:sismoalert_mobile/services/api_client.dart';
import 'package:sismoalert_mobile/services/local_store.dart';

class PollApi extends ApiClient {
  PollApi() : super(defaultBaseUrl: 'https://example.test');

  bool fail = true;
  SystemState state = SystemState.alert;
  String source = 'TELEMETRY';
  int ageMs = 200;

  @override
  Future<StatusSnapshot> fetchStatusSnapshot() async {
    if (fail) throw ApiException('sin red');
    return StatusSnapshot(
      state: state,
      source: source,
      ageMs: ageMs,
      linkState: 'CONNECTED',
      receivedAtUtc:
          DateTime.now().toUtc().subtract(const Duration(seconds: 9)),
    );
  }
}

class FakeAlarm implements AlarmRunner {
  final List<SystemState> started = [];
  int stopped = 0;
  int selfTestRuns = 0;

  @override
  bool get isRunning => started.isNotEmpty && stopped == 0;

  @override
  Future<void> start(SystemState state) async {
    started.add(state);
  }

  @override
  Future<void> stop() async {
    stopped++;
  }

  @override
  Future<void> runSelfTest() async {
    selfTestRuns++;
  }
}

class FakeReinforcement implements ReinforcementScheduler {
  final List<String?> scheduled = <String?>[];
  int cancels = 0;

  @override
  Future<void> schedule({String? eventId}) async {
    scheduled.add(eventId);
  }

  @override
  Future<void> cancel() async {
    cancels++;
  }
}

Future<void> pump() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('polling remains the fallback when the API temporarily fails', () async {
    final api = PollApi();
    final alarm = FakeAlarm();
    final controller =
        StatusController(api: api, store: LocalStore(), alarm: alarm);
    await controller.loadPersisted();

    await controller.refresh();
    expect(controller.online, isFalse);

    api.fail = false;
    await controller.refresh();
    expect(controller.online, isTrue);
    expect(controller.displayState, SystemState.alert);
    expect(controller.statusFreshnessLabel,
        contains('Muestra del sensor reciente'));
    expect(alarm.started, contains(SystemState.alert));

    api.fail = true;
    await controller.refresh();
    expect(controller.statusFreshnessLabel,
        contains('no confirma la situación actual'));
    controller.dispose();
  });

  test('manual alert freshness uses its own timestamp, not sensor age',
      () async {
    final api = PollApi()
      ..fail = false
      ..source = 'MANUAL';
    api.state = SystemState.alert;
    final controller =
        StatusController(api: api, store: LocalStore(), alarm: FakeAlarm());
    await controller.loadPersisted();
    await controller.refresh();
    expect(controller.displayState, SystemState.manualAlert);
    expect(controller.statusFreshnessLabel,
        contains('Alerta manual registrada hace'));
    expect(controller.statusFreshnessLabel,
        isNot(contains('última muestra hace')));
    controller.dispose();
  });

  test('stale telemetry is not labeled as a recent sample', () async {
    final api = PollApi()
      ..fail = false
      ..ageMs = 3000;
    final controller =
        StatusController(api: api, store: LocalStore(), alarm: FakeAlarm());
    await controller.loadPersisted();
    await controller.refresh();
    expect(controller.statusFreshnessLabel, contains('no está vigente'));
    expect(controller.statusFreshnessLabel,
        isNot(contains('Muestra del sensor reciente')));
    controller.dispose();
  });

  test('FCM self-test messages never activate the real alarm', () async {
    final api = PollApi();
    final alarm = FakeAlarm();
    final controller =
        StatusController(api: api, store: LocalStore(), alarm: alarm);
    await controller.loadPersisted();
    controller.applyPushUpdate(PushUpdate(
      estadoRaw: 'ALERTA',
      testId: 'a' * 64,
    ));
    await pump();
    expect(alarm.started, isEmpty);
    expect(controller.alarmActive, isFalse);
    controller.dispose();
  });

  test('local alarm self-test runs only while there is no real alert',
      () async {
    final api = PollApi()
      ..fail = false
      ..state = SystemState.normal;
    final alarm = FakeAlarm();
    final controller =
        StatusController(api: api, store: LocalStore(), alarm: alarm);
    await controller.loadPersisted();
    await controller.refresh();
    await controller.runLocalAlarmTest();
    expect(alarm.selfTestRuns, 1);

    api.state = SystemState.alert;
    await controller.refresh();
    await expectLater(controller.runLocalAlarmTest(), throwsStateError);
    expect(alarm.selfTestRuns, 1);
    controller.dispose();
  });

  test('duplicate foreground push does not restart the alarm', () async {
    final api = PollApi()..fail = false;
    final alarm = FakeAlarm();
    final controller =
        StatusController(api: api, store: LocalStore(), alarm: alarm);
    await controller.loadPersisted();
    await controller.refresh();

    final update = PushUpdate(
      estadoRaw: 'ALERTA',
      eventId: 'e1',
      sequence: 1,
      sentAt: DateTime.now().toUtc(),
    );
    controller.applyPushUpdate(update);
    await pump();
    final starts = alarm.started.length;
    expect(starts, greaterThan(0));

    controller.applyPushUpdate(update);
    await pump();
    expect(alarm.started.length, starts);
    expect(controller.displayState, SystemState.alert);
    controller.dispose();
  });

  test('normal push stops the active alarm and stale push is ignored',
      () async {
    final api = PollApi()..fail = false;
    final alarm = FakeAlarm();
    final controller =
        StatusController(api: api, store: LocalStore(), alarm: alarm);
    await controller.loadPersisted();
    await controller.refresh();

    controller.applyPushUpdate(PushUpdate(
      estadoRaw: 'ALERTA',
      eventId: 'alert-1',
      sequence: 2,
      sentAt: DateTime.now().toUtc(),
    ));
    await pump();
    expect(controller.alarmState, SystemState.alert);

    // The authoritative source also reports NORMAL; the push must not leave
    // the alarm running after reconciliation.
    api.state = SystemState.normal;
    controller.applyPushUpdate(PushUpdate(
      estadoRaw: 'NORMAL',
      eventId: 'normal-1',
      sequence: 3,
      sentAt: DateTime.now().toUtc(),
    ));
    await pump();
    expect(controller.alarmState, isNull);
    expect(alarm.stopped, greaterThan(0));

    controller.applyPushUpdate(PushUpdate(
      estadoRaw: 'ALERTA',
      eventId: 'old-alert',
      sequence: 1,
      sentAt: DateTime.utc(2020, 1, 1),
    ));
    await pump();
    expect(controller.alarmState, isNull);
    controller.dispose();
  });

  test('foreground WebSocket state updates the UI without replacing polling',
      () async {
    final api = PollApi()..fail = false;
    final alarm = FakeAlarm();
    final controller =
        StatusController(api: api, store: LocalStore(), alarm: alarm);
    await controller.loadPersisted();
    controller.applyLiveUpdate(LiveUpdate(
      estadoRaw: 'ALERTA',
      receivedAt: DateTime.utc(2030, 1, 1),
    ));
    expect(controller.displayState, SystemState.alert);
    expect(controller.online, isTrue);
    expect(alarm.started, contains(SystemState.alert));
    controller.dispose();
  });

  test('a real alert push schedules exactly one reinforcement', () async {
    final api = PollApi();
    final reinforcement = FakeReinforcement();
    final controller = StatusController(
      api: api,
      store: LocalStore(),
      alarm: FakeAlarm(),
      reinforcement: reinforcement,
    );
    await controller.loadPersisted();
    final update = PushUpdate(
      estadoRaw: 'ALERTA',
      eventId: 'alert-1',
      sequence: 1,
      sentAt: DateTime.now().toUtc(),
    );

    controller.applyPushUpdate(update);
    await pump();
    controller.applyPushUpdate(update);
    await pump();

    expect(reinforcement.scheduled, ['alert-1']);
  });

  test('tests and NORMAL transitions never schedule a reinforcement', () async {
    final api = PollApi();
    final reinforcement = FakeReinforcement();
    final controller = StatusController(
      api: api,
      store: LocalStore(),
      alarm: FakeAlarm(),
      reinforcement: reinforcement,
    );
    await controller.loadPersisted();

    controller.applyPushUpdate(PushUpdate(
      estadoRaw: 'ALERTA',
      testId: 'a' * 64,
    ));
    await pump();
    expect(reinforcement.scheduled, isEmpty);

    final cancelsBefore = reinforcement.cancels;
    api.fail = false;
    api.state = SystemState.normal;
    controller.applyPushUpdate(PushUpdate(
      estadoRaw: 'NORMAL',
      eventId: 'normal-1',
      sequence: 2,
      sentAt: DateTime.now().toUtc(),
    ));
    await pump();
    expect(reinforcement.scheduled, isEmpty);
    expect(reinforcement.cancels, greaterThan(cancelsBefore));
  });

  test('returning to NORMAL by polling cancels the pending reinforcement',
      () async {
    final api = PollApi();
    final reinforcement = FakeReinforcement();
    final controller = StatusController(
      api: api,
      store: LocalStore(),
      alarm: FakeAlarm(),
      reinforcement: reinforcement,
    );
    await controller.loadPersisted();
    controller.applyPushUpdate(PushUpdate(
      estadoRaw: 'ALERTA',
      eventId: 'alert-1',
      sequence: 1,
      sentAt: DateTime.now().toUtc(),
    ));
    await pump();
    expect(reinforcement.scheduled, ['alert-1']);

    final cancelsBefore = reinforcement.cancels;
    api.fail = false;
    api.state = SystemState.normal;
    await controller.refresh();
    await pump();

    expect(reinforcement.cancels, greaterThan(cancelsBefore));
  });
}
