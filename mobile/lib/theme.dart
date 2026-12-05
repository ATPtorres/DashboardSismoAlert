import 'package:flutter/material.dart';

/// Paleta base de SismoAlert móvil: blanco, texto oscuro, azul marino y amarillo.
const Color kBackground = Color(0xFFFFFFFF);
const Color kSurface = Color(0xFFFFFFFF);
const Color kSurfaceMuted = Color(0xFFF8FAFC);
const Color kNavy = Color(0xFF0F172A);
const Color kNavyLight = Color(0xFF1E3A8A);
const Color kYellow = Color(0xFFFACC15);
const Color kYellowDark = Color(0xFFEAB308);
const Color kDarkText = Color(0xFF111827);
const Color kGrayText = Color(0xFF6B7280);
const Color kLine = Color(0xFFE5E7EB);

/// Colores de estado (planos, sin degradados).
const Color kGreen = Color(0xFF16A34A);
const Color kRed = Color(0xFFDC2626);
const Color kOrange = Color(0xFFD97706);
const Color kBlue = Color(0xFF2563EB);

/// Color de acento amarillo suave para fondos de chips.
const Color kYellowSoft = Color(0xFFFEF9C3);

ThemeData buildAppTheme() {
  const scheme = ColorScheme.light(
    primary: kNavy,
    onPrimary: Colors.white,
    primaryContainer: kNavyLight,
    onPrimaryContainer: Colors.white,
    secondary: kYellow,
    onSecondary: kNavy,
    secondaryContainer: kYellowSoft,
    onSecondaryContainer: kNavy,
    surface: kSurface,
    onSurface: kDarkText,
    surfaceContainerHighest: kSurfaceMuted,
    onSurfaceVariant: kGrayText,
    outline: kLine,
    outlineVariant: kLine,
    error: kRed,
    onError: Colors.white,
  );

  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: kBackground,
  );

  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: kDarkText,
      displayColor: kDarkText,
    ),
    appBarTheme: const AppBarTheme(
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: kBackground,
      surfaceTintColor: Colors.transparent,
      foregroundColor: kNavy,
      titleSpacing: 20,
      iconTheme: IconThemeData(color: kNavy),
      titleTextStyle: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.3,
        color: kNavy,
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: kLine,
      thickness: 1,
      space: 1,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: kSurface,
      elevation: 0,
      height: 72,
      surfaceTintColor: Colors.transparent,
      indicatorColor: kNavy,
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      iconTheme: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return const IconThemeData(color: kYellow, size: 24);
        }
        return const IconThemeData(color: kGrayText, size: 24);
      }),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: kNavy,
          );
        }
        return const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: kGrayText,
        );
      }),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: kNavy,
        foregroundColor: Colors.white,
        elevation: 0,
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        textStyle: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: kNavy,
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        side: const BorderSide(color: kNavy, width: 1.4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        textStyle: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: kNavy,
        textStyle: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: kSurfaceMuted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      labelStyle: const TextStyle(color: kGrayText),
      hintStyle: const TextStyle(color: kGrayText),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: kLine),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: kLine),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: kNavy, width: 1.6),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: kSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      ),
      titleTextStyle: const TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w800,
        color: kNavy,
      ),
      contentTextStyle: const TextStyle(
        fontSize: 15,
        color: kDarkText,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: kNavy,
      contentTextStyle: const TextStyle(color: Colors.white),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: kNavy,
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: kNavy,
      textColor: kDarkText,
    ),
  );
}
