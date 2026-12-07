import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sismoalert_mobile/controller/status_controller.dart';
import 'package:sismoalert_mobile/models/alert_history_entry.dart';
import 'package:sismoalert_mobile/models/status_snapshot.dart';
import 'package:sismoalert_mobile/models/system_state.dart';
import 'package:sismoalert_mobile/services/alarm_service.dart';
import 'package:sismoalert_mobile/services/api_client.dart';
import 'package:sismoalert_mobile/services/local_store.dart';

class AlertApi extends ApiClient {
  AlertApi() : super(defaultBaseUrl: 'https://example.test');

  SystemState state = SystemState.alert;

  @override
  Future<StatusSnapshot> fetchStatusSnapshot() async {
    return StatusSnapshot(
      state: state,
      source: 'TELEMETRY',
      ageMs: 200,
      linkState: 'CONNECTED',
      receivedAtUtc: DateTime.now().toUtc().subtract(const Duration(seconds: 9)),
    );
  }
}

class NoopAlarm implements AlarmRunner {
  @override
  bool get isRunning => false;

  @override
  Future<void> start(SystemState state) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> runSelfTest() async {}
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('el historial local se limita a 100 eventos y sobrevive a reinicios',
      () async {
    SharedPreferences.setMockInitialValues({});
    final store = LocalStore();

    for (var i = 0; i < 110; i++) {
      await store.appendAlertHistory(
        AlertHistoryEntry(
          state: SystemState.alert,
          createdAt: DateTime.fromMillisecondsSinceEpoch(i),
        ),
      );
    }

    // Una instancia nueva equivale a cerrar y volver a abrir la app.
    final reloaded = await LocalStore().loadAlertHistory();

    expect(reloaded, hasLength(LocalStore.maxAlertHistoryEntries));
    expect(reloaded.first.createdAt.millisecondsSinceEpoch, 109);
    expect(reloaded.last.createdAt.millisecondsSinceEpoch, 10);
    expect(reloaded.first.state, SystemState.alert);
  });

  test('el controlador registra cada alerta recibida en el historial',
      () async {
    SharedPreferences.setMockInitialValues({});
    final api = AlertApi();
    final controller = StatusController(
      api: api,
      store: LocalStore(),
      alarm: NoopAlarm(),
    );
    addTearDown(controller.dispose);
    await controller.loadPersisted();
    expect(controller.alertHistory, isEmpty);

    // Primera alerta: se registra una vez.
    await controller.refresh();
    await settle();
    expect(controller.alertHistory, hasLength(1));
    expect(controller.alertHistory.first.state, SystemState.alert);

    // El sondeo continúa viendo la misma alerta: no duplica el evento.
    await controller.refresh();
    await settle();
    expect(controller.alertHistory, hasLength(1));

    // Vuelta a normal y nueva alerta: se registra un segundo evento.
    api.state = SystemState.normal;
    await controller.refresh();
    await settle();
    api.state = SystemState.manualAlert;
    await controller.refresh();
    await settle();
    expect(controller.alertHistory, hasLength(2));
    expect(controller.alertHistory.first.state, SystemState.manualAlert);

    // El historial quedó escrito en el almacenamiento local.
    final persisted = await LocalStore().loadAlertHistory();
    expect(persisted, hasLength(2));
    expect(persisted.first.state, SystemState.manualAlert);
  });
}
