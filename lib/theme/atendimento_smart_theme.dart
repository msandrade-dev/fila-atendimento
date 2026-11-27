import 'package:flutter/material.dart';

/// Design tokens oficiais do Atendimento Smart.
abstract final class AtendimentoSmartColors {
  static const petroleum = Color(0xFF023047);
  static const turquoise = Color(0xFF06B6D4);
  static const blueGray = Color(0xFF64748B);
  static const warmWhite = Color(0xFFF8FAFC);
}

/// Tema inicial de referência. Ajustar componentes conforme as telas reais.
abstract final class AtendimentoSmartTheme {
  static ThemeData light() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AtendimentoSmartColors.petroleum,
      brightness: Brightness.light,
      primary: AtendimentoSmartColors.petroleum,
      secondary: AtendimentoSmartColors.turquoise,
      surface: AtendimentoSmartColors.warmWhite,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AtendimentoSmartColors.warmWhite,
      appBarTheme: const AppBarTheme(
        backgroundColor: AtendimentoSmartColors.petroleum,
        foregroundColor: Colors.white,
        centerTitle: false,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AtendimentoSmartColors.petroleum,
          foregroundColor: Colors.white,
        ),
      ),
      textTheme: const TextTheme(
        titleLarge: TextStyle(fontWeight: FontWeight.w700),
        titleMedium: TextStyle(fontWeight: FontWeight.w600),
        bodyLarge: TextStyle(fontWeight: FontWeight.w400),
        labelLarge: TextStyle(fontWeight: FontWeight.w600),
      ),
    );
  }
}
