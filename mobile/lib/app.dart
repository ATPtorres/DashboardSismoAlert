import 'package:flutter/material.dart';

import 'config.dart';
import 'controller/status_controller.dart';
import 'theme.dart';
import 'ui/home_screen.dart';

class SismoAlertApp extends StatelessWidget {
  const SismoAlertApp({super.key, required this.controller});

  final StatusController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: HomeScreen(controller: controller),
    );
  }
}
