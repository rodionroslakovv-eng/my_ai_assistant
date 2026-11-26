import 'package:flutter/material.dart';

/// Палитра взята из проекта «Кибер-академия».
class AppColors {
  const AppColors._();
  static const bg = Color(0xFF0A0E16);
  static const panel = Color(0xFF111827);
  static const panel2 = Color(0xFF0D1320);
  static const border = Color(0xFF1F2A3D);
  static const text = Color(0xFFE5E7EB);
  static const muted = Color(0xFF8B98AD);
  static const blue = Color(0xFF4C8DFF);
  static const blueDark = Color(0xFF2A5FD6);
  static const green = Color(0xFF2FD072);
  static const red = Color(0xFFF05252);
  static const yellow = Color(0xFFF5B73B);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.blue,
    brightness: Brightness.dark,
  ).copyWith(
    surface: AppColors.panel,
    primary: AppColors.blue,
    error: AppColors.red,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.bg,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.panel2,
      foregroundColor: AppColors.text,
      elevation: 0,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.panel,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(24),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(24),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    ),
    dividerColor: AppColors.border,
  );
}
