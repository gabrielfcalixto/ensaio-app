import 'package:flutter/material.dart';

ThemeData buildEnsaioTheme() {
  const accent = Color(0xFFA9EBC7);
  const canvas = Color(0xFF0F1412);
  const panel = Color(0xFF181F1B);
  const border = Color(0xFF303B35);
  const muted = Color(0xFFABB8B0);
  final scheme = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: Brightness.dark,
  ).copyWith(
    primary: accent,
    onPrimary: const Color(0xFF10261C),
    secondary: const Color(0xFFECC987),
    error: const Color(0xFFFBA293),
    surface: canvas,
    surfaceContainerLow: panel,
    surfaceContainer: const Color(0xFF1D2721),
    surfaceContainerHigh: const Color(0xFF25332B),
    surfaceContainerHighest: const Color(0xFF324238),
    onSurface: const Color(0xFFF1F5F2),
    onSurfaceVariant: muted,
    outline: muted,
    outlineVariant: border,
  );
  final base = ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    scaffoldBackgroundColor: canvas,
  );
  final text = base.textTheme;
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  OutlineInputBorder inputBorder(Color color) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color),
      );

  return base.copyWith(
    textTheme: text.copyWith(
      displaySmall: text.displaySmall?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -1.6,
        height: 1.05,
      ),
      headlineMedium: text.headlineMedium?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.7,
        height: 1.14,
      ),
      titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.35),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      titleSmall: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: canvas,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
    ),
    dividerTheme: const DividerThemeData(color: border, space: 1, thickness: 1),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 46),
        padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 12),
        shape: shape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: scheme.onSurface,
        minimumSize: const Size(0, 46),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
        side: const BorderSide(color: border),
        shape: shape,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: panel,
      enabledBorder: inputBorder(border),
      focusedBorder: inputBorder(accent),
      border: inputBorder(border),
    ),
    sliderTheme: const SliderThemeData(trackHeight: 4),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
