import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sismoalert_mobile/models/push_update.dart';
import 'package:sismoalert_mobile/services/api_client.dart';
import 'package:sismoalert_mobile/services/local_store.dart';
import 'package:sismoalert_mobile/services/push_coordinator.dart';
import 'package:sismoalert_mobile/services/push_gateway.dart';

class FakeApi extends ApiClient {
  FakeApi() : super(defaultBaseUrl: 'https://example.test');

  final List<String> registrations = [];
  final List<String> revocations = [];
  final List<String> versions = [];

  @override
  Future<void> registerPushToken({
    required String installationId,
    required String token,
    String platform = 'android',
    String appVersion = '',
  }) async {
    registrations.add(token);
    versions.add(appVersion);
  }

  @override
  Future<void> revokePushToken({
    required String installationId,
    required String token,
  }) async {
    revocations.add(token);
  }
}

class FakeGateway implements PushGateway {
  FakeGateway({this.permission = PushPermission.authorized, this.token = 'token-1'});

  PushPermission permission;
  String? token;
  PushMessage? initial;
  int deleteCount = 0;

  final StreamController<String> tokenRefresh = StreamController<String>.broadcast();
  final StreamController<PushMessage> foreground = StreamController<PushMessage>.broadcast();
  final StreamController<PushMessage> opened = StreamController<PushMessage>.broadcast();

  @override
  Future<void> initialize() async {}

  @override
  Future<PushPermission> requestPermission() async => permission;

  @override
  Future<String?> getToken() async => token;

  @override
  Stream<String> get onTokenRefresh => tokenRefresh.stream;

  @override
  Stream<PushMessage> get onForeground => foreground.stream;

  @override
  Stream<PushMessage> get onOpened => opened.stream;

  @override
  Future<PushMessage?> getInitialMessage() async => initial;

  @override
  Future<void> deleteToken() async {
    deleteCount++;
    token = null;
  }

  Future<void> close() async {
    await tokenRefresh.close();
    await foreground.close();
    await opened.close();
  }
}

Future<void> pump() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('permission denial keeps the app on polling without registering', () async {
    final api = FakeApi();
    final gateway = FakeGateway(permission: PushPermission.denied);
    final coordinator = PushCoordinator(
      api: api,
      store: LocalStore(),
      gateway: gateway,
      onForeground: (_) {},
      onOpened: (_) async {},
      onChanged: () {},
    );
    await coordinator.start();
    expect(coordinator.permission, PushPermission.denied);
    expect(coordinator.statusLabel, 'Permiso denegado');
    expect(api.registrations, isEmpty);
    await coordinator.dispose();
    await gateway.close();
  });

  test('authorized token is registered and token refresh re-registers', () async {
    final api = FakeApi();
    final gateway = FakeGateway();
    final coordinator = PushCoordinator(
      api: api,
      store: LocalStore(),
      gateway: gateway,
      onForeground: (_) {},
      onOpened: (_) async {},
      onChanged: () {},
      appVersion: () async => '1.2.3',
    );
    await coordinator.start();
    await pump();
    expect(api.registrations, ['token-1']);
    expect(api.versions, ['1.2.3']);
    expect(coordinator.registered, isTrue);
    expect(coordinator.statusLabel, 'Activas');

    gateway.tokenRefresh.add('token-2');
    await pump();
    await pump();
    expect(api.registrations, ['token-1', 'token-2']);
    await coordinator.dispose();
    await gateway.close();
  });

  test('foreground and opened messages reach their handlers', () async {
    final api = FakeApi();
    final gateway = FakeGateway();
    final foreground = <PushUpdate>[];
    final opened = <PushUpdate>[];
    final coordinator = PushCoordinator(
      api: api,
      store: LocalStore(),
      gateway: gateway,
      onForeground: foreground.add,
      onOpened: (update) async => opened.add(update),
      onChanged: () {},
    );
    await coordinator.start();
    gateway.foreground.add(const PushMessage(data: {'estado': 'ALERTA', 'transitionId': 'fg-1'}));
    gateway.opened.add(const PushMessage(data: {'estado': 'NORMAL', 'transitionId': 'open-1'}));
    await pump();
    await pump();
    expect(foreground.single.state.raw, 'ALERTA');
    expect(opened.single.state.raw, 'NORMAL');
    await coordinator.dispose();
    await gateway.close();
  });

  test('notification-open from a cold start is routed to reconciliation', () async {
    final api = FakeApi();
    final gateway = FakeGateway()
      ..initial = const PushMessage(data: {'estado': 'ALERTA', 'transitionId': 'cold-1'});
    final opened = <PushUpdate>[];
    final coordinator = PushCoordinator(
      api: api,
      store: LocalStore(),
      gateway: gateway,
      onForeground: (_) {},
      onOpened: (update) async => opened.add(update),
      onChanged: () {},
    );
    await coordinator.start();
    expect(opened.single.eventId, 'cold-1');
    expect(opened.single.state.raw, 'ALERTA');
    await coordinator.dispose();
    await gateway.close();
  });

  test('background push context is persisted without triggering UI', () async {
    final store = LocalStore();
    await store.saveBackgroundPush({
      'transitionId': 'bg-1',
      'estado': 'ALERTA',
      'sentAt': '2026-12-04T10:00:00Z',
    });
    final background = await store.loadBackgroundPush();
    expect(background?['eventId'], 'bg-1');
    expect(background?['estado'], 'ALERTA');
  });
}
