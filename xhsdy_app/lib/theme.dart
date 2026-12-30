import 'package:flutter/material.dart';

class C {
  static const primary = Color(0xFF2F6BFF);
  static const primaryDark = Color(0xFF2C5FCE);
  static const green = Color(0xFF34A853);
  static const greenDark = Color(0xFF2C8C47);
  static const bg = Color(0xFFF5F6FA);
  static const card = Colors.white;
  static const text = Color(0xFF1B1D26);
  static const sub = Color(0xFF7A8095);
  static const line = Color(0xFFE3E6EF);
  static const infoBg = Color(0xFFEAF2FF);
  static const infoText = Color(0xFF33538F);
}

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: C.primary,
      primary: C.primary,
    ),
    scaffoldBackgroundColor: C.bg,
    fontFamily: null,
  );
  return base.copyWith(
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: C.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      titleTextStyle: TextStyle(
        color: C.text,
        fontSize: 18,
        fontWeight: FontWeight.w600,
      ),
    ),
    dividerColor: C.line,
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Color(0xFF2B2F3A),
    ),
  );
}
