import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sismoalert_mobile/config.dart';
import 'package:sismoalert_mobile/controller/status_controller.dart';
import 'package:sismoalert_mobile/models/system_state.dart';
import 'package:sismoalert_mobile/models/status_snapshot.dart';
import 'package:sismoalert_mobile/services/alarm_service.dart';
import 'package:sismoalert_mobile/services/accessibility_settings.dart';
import 'package:sismoalert_mobile/services/api_client.dart';
import 'package:sismoalert_mobile/services/local_store.dart';
import 'package:sismoalert_mobile/ui/home_screen.dart';

class OfflineApi extends ApiClient {
  OfflineApi() : super(defaultBaseUrl: 'https://example.test');

  bool fail = true;

  @override
  Future<StatusSnapshot> fetchStatusSnapshot() async {
    if (fail) throw ApiException('sin red');
    return const StatusSnapshot(state: SystemState.normal);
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const backupChannel = MethodChannel('com.sismoalert/mobile/backup');
  final calls = <MethodCall>[];
  bool onBackupNetwork = true;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'SismoAlert',
      packageName: 'com.sismoalert.sismoalert_mobile',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    calls.clear();
    onBackupNetwork = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(backupChannel, (call) async {
      calls.add(call);
      if (call.method == 'isBackupNetworkConnected') return onBackupNetwork;
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(backupChannel, null);
  });

  testWidgets(
      'shows the Softapp fallback once per outage and opens its actions',
      (tester) async {
    final api = OfflineApi();
    final controller = StatusController(
      api: api,
      store: LocalStore(),
      alarm: NoopAlarm(),
    );
    final accessibility = AccessibilitySettings(LocalStore());
    await accessibility.load();
    await controller.loadPersisted();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          controller: controller,
          accessibility: accessibility,
        ),
      ),
    );
    await controller.refresh();
    await tester.pumpAndSettle();

    expect(find.text('¿Sin internet?'), findsOneWidget);
    expect(find.textContaining('SismoAlert_Offline'), findsOneWidget);
    expect(find.textContaining('Desactiva los datos móviles'), findsOneWidget);

    await tester.tap(find.text('Abrir Wi-Fi'));
    await tester.pump();
    await tester.tap(find.text('Abrir panel'));
    await tester.pumpAndSettle();
    expect(calls.map((call) => call.method), [
      'openWifiSettings',
      'isBackupNetworkConnected',
      'openBackupPanel',
    ]);
    expect(calls.last.arguments, {'url': AppConfig.backupPanelUrl});

    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    await controller.refresh();
    await tester.pumpAndSettle();
    expect(find.text('¿Sin internet?'), findsNothing);
    expect(find.text('Sin conexión con el servidor'), findsOneWidget);

    // El icono de la tarjeta vuelve a abrir las opciones del SoftAp.
    await tester.tap(find.byIcon(Icons.cloud_off));
    await tester.pumpAndSettle();
    expect(find.text('¿Sin internet?'), findsOneWidget);

    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();

    api.fail = false;
    await controller.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Sin conexión con el servidor'), findsNothing);
    api.fail = true;
    await controller.refresh();
    await tester.pumpAndSettle();
    expect(find.text('¿Sin internet?'), findsOneWidget);
  });

  testWidgets(
      'warns to disable mobile data when opening the panel off the SoftAp',
      (tester) async {
    onBackupNetwork = false;
    final api = OfflineApi();
    final controller = StatusController(
      api: api,
      store: LocalStore(),
      alarm: NoopAlarm(),
    );
    final accessibility = AccessibilitySettings(LocalStore());
    await accessibility.load();
    await controller.loadPersisted();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          controller: controller,
          accessibility: accessibility,
        ),
      ),
    );
    await controller.refresh();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.cloud_off));
    await tester.pumpAndSettle();

    expect(find.text('Conéctate al SoftAp'), findsOneWidget);
    expect(
      find.textContaining('apagar los datos móviles'),
      findsOneWidget,
    );
    expect(
      calls.map((call) => call.method),
      isNot(contains('openBackupPanel')),
    );
  });
}
