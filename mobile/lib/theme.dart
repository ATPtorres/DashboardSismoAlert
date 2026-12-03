import 'package:flutter/material.dart';

const Color kGreen = Color(0xFF22C55E);
const Color kRed = Color(0xFFEF4444);
const Color kOrange = Color(0xFFF97316);
const Color kGray = Color(0xFF6B7280);

const Color kBackground = Color(0xFFF3F6F4);

ThemeData buildAppTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: kGreen,
    brightness: Brightness.light,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: kBackground,
    appBarTheme: const AppBarTheme(
      centerTitle: true,
      elevation: 0,
      backgroundColor: kBackground,
      surfaceTintColor: Colors.transparent,
      foregroundColor: Color(0xFF1F2937),
      titleTextStyle: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w800,
        color: Color(0xFF1F2937),
      ),
    ),
  );
}
