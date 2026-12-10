import 'package:flutter/material.dart';

abstract final class AppTheme {
  static const navy = Color(0xFF10263B);
  static const teal = Color(0xFF16786C);
  static const mint = Color(0xFF7BE6D0);
  static const background = Color(0xFFF6F7F8);

  static final light = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(seedColor: teal, surface: background),
    scaffoldBackgroundColor: background,
    appBarTheme: const AppBarTheme(backgroundColor: background),
    visualDensity: VisualDensity.standard,
  );
}
