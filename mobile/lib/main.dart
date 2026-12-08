import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'app.dart';
import 'controller/status_controller.dart';
import 'models/notification_details.dart';
import 'services/alarm_service.dart';
import 'services/accessibility_settings.dart';
import 'services/alert_reinforcement.dart';
import 'services/api_client.dart';
import 'services/firebase_push_gateway.dart';
import 'services/local_store.dart';
import 'services/notification_service.dart';
import 'services/notification_tap_center.dart';
import 'services/push_coordinator.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  configureFirebaseBackgroundHandler();

  final notifications = NotificationService();
  try {
    await notifications.init();
  } catch (_) {
    // Si el sistema deniega la inicialización, la app sigue funcionando.
  }

  final api = ApiClient();
  final store = LocalStore();
  final accessibility = AccessibilitySettings(store);
  final alarm = AlarmService(notifications);
  final reinforcement = AlertReinforcement();
  final controller = StatusController(
    api: api,
    store: store,
    alarm: alarm,
    reinforcement: reinforcement,
  );

  try {
    await controller.loadPersisted();
  } catch (_) {}
  await accessibility.load();

  final push = PushCoordinator(
    api: api,
    store: store,
    gateway: FirebasePushGateway(),
    onForeground: controller.applyPushUpdate,
    onOpened: (update) async {
      NotificationTapCenter.instance.publish(
        NotificationDetails.fromPush(update),
      );
      await controller.handlePushOpened(update);
    },
    onChanged: controller.notifyExternalChange,
    appVersion: () async => (await PackageInfo.fromPlatform()).version,
  );
  controller.attachPush(push);

  runApp(SismoAlertApp(controller: controller, accessibility: accessibility));

  controller.start();
}
