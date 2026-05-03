import 'package:flutter/material.dart';

class AppTheme {
  static const Color primary = Color(0xFF4285F4);
  static const Color primaryLight = Color(0xFF8AB4F8);
  static const Color bgBase = Color(0xFF0F1115);
  static const Color bgSurface = Color(0xFF1A1D23);
  static const Color bgElevated = Color(0xFF252932);
  static const Color danger = Color(0xFFEF4444);
  static const Color dangerLight = Color(0xFFF87171);
  static const Color success = Color(0xFF10B981);
  static const Color textMain = Color(0xFFF1F3F4);
  static const Color textMuted = Color(0xFF9AA0A6);
  static const Color border = Color(0xFF3C4043);

  static final ThemeData dark = ThemeData.dark().copyWith(
    scaffoldBackgroundColor: bgBase,
    primaryColor: primary,
    colorScheme: const ColorScheme.dark(
      primary: primary,
      secondary: primaryLight,
      surface: bgSurface,
      error: danger,
    ),
    textTheme: const TextTheme(
      headlineLarge: TextStyle(color: textMain, fontWeight: FontWeight.w800, letterSpacing: -0.5),
      headlineMedium: TextStyle(color: textMain, fontWeight: FontWeight.w700),
      bodyLarge: TextStyle(color: textMain, fontSize: 16),
      bodyMedium: TextStyle(color: textMuted, fontSize: 14),
    ),
    // cardTheme: CardTheme(
    //   color: bgSurface,
    //   shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: border)),
    //   elevation: 0,
    // ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: primary,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        elevation: 0,
      ),
    ),
  );
}
