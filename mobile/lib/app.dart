import 'package:flutter/material.dart';

import 'config.dart';
import 'controller/status_controller.dart';
import 'services/accessibility_settings.dart';
import 'theme.dart';
import 'ui/home_screen.dart';

class SismoAlertApp extends StatelessWidget {
  const SismoAlertApp({
    super.key,
    required this.controller,
    required this.accessibility,
  });

  final StatusController controller;
  final AccessibilitySettings accessibility;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      builder: (context, child) => AnimatedBuilder(
        animation: accessibility,
        builder: (context, _) => accessibility.largeText
            ? MediaQuery.withClampedTextScaling(
                minScaleFactor: 1.25,
                maxScaleFactor: 3,
                child: child ?? const SizedBox.shrink(),
              )
            : child ?? const SizedBox.shrink(),
      ),
      home: HomeScreen(controller: controller, accessibility: accessibility),
    );
  }
}
