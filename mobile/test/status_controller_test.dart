import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sismoalert_mobile/controller/status_controller.dart';
import 'package:sismoalert_mobile/models/live_update.dart';
import 'package:sismoalert_mobile/models/push_update.dart';
import 'package:sismoalert_mobile/models/system_state.dart';
import 'package:sismoalert_mobile/services/alarm_service.dart';
import 'package:sismoalert_mobile/services/api_client.dart';
import 'package:sismoalert_mobile/services/local_store.dart';

class PollApi extends ApiClient {
  PollApi() : super(defaultBaseUrl: 'https://example.test');

  bool fail = true;
  SystemState state = SystemState.alert;

  @override
  Future<SystemState> fetchStatus() async {
    if (fail) throw ApiException('sin red');
    return state;
  }
}

class FakeAlarm implements AlarmRunner {
  final List<SystemState> started = [];
  int stopped = 0;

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
    final controller = StatusController(api: api, store: LocalStore(), alarm: alarm);
    await controller.loadPersisted();

    await controller.refresh();
    expect(controller.online, isFalse);

    api.fail = false;
    await controller.refresh();
    expect(controller.online, isTrue);
    expect(controller.displayState, SystemState.alert);
    expect(alarm.started, contains(SystemState.alert));
    controller.dispose();
  });

  test('duplicate foreground push does not restart the alarm', () async {
    final api = PollApi()..fail = false;
    final alarm = FakeAlarm();
    final controller = StatusController(api: api, store: LocalStore(), alarm: alarm);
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

  test('normal push stops the active alarm and stale push is ignored', () async {
    final api = PollApi()..fail = false;
    final alarm = FakeAlarm();
    final controller = StatusController(api: api, store: LocalStore(), alarm: alarm);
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

  test('foreground WebSocket state updates the UI without replacing polling', () async {
    final api = PollApi()..fail = false;
    final alarm = FakeAlarm();
    final controller = StatusController(api: api, store: LocalStore(), alarm: alarm);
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
}
