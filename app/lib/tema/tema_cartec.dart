import 'package:flutter/material.dart';

/// Paleta de Academia CARTEC (tomada de la imagen de colores de la marca).
class ColoresCartec {
  static const azulMarino = Color(0xFF112641);
  static const dorado = Color(0xFFA88950);
  static const doradoClaro = Color(0xFFDDC89D);
  static const crema = Color(0xFFF7F1E1);
  static const blanco = Color(0xFFFFFFFF);
  static const exito = Color(0xFF2E7D5B);
  static const error = Color(0xFFB3261E);
}

ThemeData temaCartec() {
  const esquema = ColorScheme(
    brightness: Brightness.light,
    primary: ColoresCartec.azulMarino,
    onPrimary: ColoresCartec.crema,
    secondary: ColoresCartec.dorado,
    onSecondary: ColoresCartec.azulMarino,
    tertiary: ColoresCartec.doradoClaro,
    onTertiary: ColoresCartec.azulMarino,
    error: ColoresCartec.error,
    onError: ColoresCartec.blanco,
    surface: ColoresCartec.blanco,
    onSurface: ColoresCartec.azulMarino,
    surfaceContainerHighest: ColoresCartec.crema,
  );

  final base = ThemeData(colorScheme: esquema, useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: ColoresCartec.crema,
    appBarTheme: const AppBarTheme(
      backgroundColor: ColoresCartec.azulMarino,
      foregroundColor: ColoresCartec.crema,
      elevation: 0,
      centerTitle: false,
    ),
    textTheme: base.textTheme.copyWith(
      headlineLarge: base.textTheme.headlineLarge?.copyWith(
        color: ColoresCartec.azulMarino,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
      ),
      headlineSmall: base.textTheme.headlineSmall?.copyWith(
        color: ColoresCartec.azulMarino,
        fontWeight: FontWeight.w700,
      ),
    ),
    cardTheme: CardThemeData(
      color: ColoresCartec.blanco,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: ColoresCartec.doradoClaro),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: ColoresCartec.azulMarino,
        foregroundColor: ColoresCartec.crema,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ColoresCartec.azulMarino,
        side: const BorderSide(color: ColoresCartec.dorado, width: 1.5),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: ColoresCartec.blanco,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: ColoresCartec.doradoClaro),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: ColoresCartec.dorado, width: 2),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: ColoresCartec.dorado,
      linearTrackColor: ColoresCartec.doradoClaro,
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: ColoresCartec.crema,
      side: const BorderSide(color: ColoresCartec.doradoClaro),
      labelStyle: const TextStyle(color: ColoresCartec.azulMarino, fontWeight: FontWeight.w600),
    ),
  );
}
