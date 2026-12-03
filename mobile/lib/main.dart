import 'package:flutter/material.dart';

import 'app.dart';
import 'controller/status_controller.dart';
import 'services/alarm_service.dart';
import 'services/api_client.dart';
import 'services/local_store.dart';
import 'services/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final notifications = NotificationService();
  try {
    await notifications.init();
  } catch (_) {
    // Si el sistema deniega la inicialización, la app sigue funcionando.
  }

  final api = ApiClient();
  final store = LocalStore();
  final alarm = AlarmService(notifications);
  final controller = StatusController(api: api, store: store, alarm: alarm);

  try {
    await controller.loadPersisted();
  } catch (_) {}

  runApp(SismoAlertApp(controller: controller));

  controller.start();
}
