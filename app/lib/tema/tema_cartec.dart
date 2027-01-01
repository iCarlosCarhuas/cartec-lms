import 'package:flutter/material.dart';

/// Paleta de Academia CARTEC (de la imagen de colores de la marca) y los
/// tonos derivados que necesitamos para que el texto se lea bien.
///
/// Regla de accesibilidad (WCAG AA): el texto normal necesita contraste
/// 4.5:1 con su fondo. El dorado de la marca sobre crema da ~2.6:1, así
/// que el dorado se usa para bordes, íconos y fondos, y para TEXTO
/// usamos `doradoTexto`, más oscuro (~5:1 sobre crema).
class ColoresCartec {
  static const azulMarino = Color(0xFF112641);
  static const azulProfundo = Color(0xFF0B1A2E);
  static const azulSuave = Color(0xFF2A4365);
  static const dorado = Color(0xFFA88950);
  static const doradoTexto = Color(0xFF7A6230);
  static const doradoClaro = Color(0xFFDDC89D);
  static const crema = Color(0xFFF7F1E1);
  static const cremaProfunda = Color(0xFFEFE5CC);
  static const blanco = Color(0xFFFFFFFF);
  static const tinta = Color(0xFF1C2635);
  static const gris = Color(0xFF5B6472);
  static const exito = Color(0xFF2E7D5B);
  static const exitoFondo = Color(0xFFE3F1EA);
  static const aviso = Color(0xFF9A5B00);
  static const avisoFondo = Color(0xFFFBEFD9);
  static const error = Color(0xFFB3261E);
  static const errorFondo = Color(0xFFF9E3E1);
}

/// Espaciados en múltiplos de 4: todo el diseño respira igual.
class Espacio {
  static const xs = 4.0, s = 8.0, m = 12.0, l = 16.0, xl = 24.0, xxl = 32.0, xxxl = 48.0;
}

/// Puntos de quiebre del diseño responsivo.
class Pantalla {
  static const movil = 600.0;
  static const tableta = 900.0;
  static const escritorio = 1200.0;
  static bool esMovil(BuildContext c) => MediaQuery.sizeOf(c).width < movil;
  static bool esAncha(BuildContext c) => MediaQuery.sizeOf(c).width >= tableta;
}

ThemeData temaCartec() {
  const esquema = ColorScheme(
    brightness: Brightness.light,
    primary: ColoresCartec.azulMarino,
    onPrimary: ColoresCartec.crema,
    primaryContainer: ColoresCartec.azulSuave,
    onPrimaryContainer: ColoresCartec.crema,
    secondary: ColoresCartec.dorado,
    onSecondary: ColoresCartec.azulMarino,
    secondaryContainer: ColoresCartec.doradoClaro,
    onSecondaryContainer: ColoresCartec.azulMarino,
    tertiary: ColoresCartec.doradoTexto,
    onTertiary: ColoresCartec.blanco,
    error: ColoresCartec.error,
    onError: ColoresCartec.blanco,
    errorContainer: ColoresCartec.errorFondo,
    onErrorContainer: ColoresCartec.error,
    surface: ColoresCartec.blanco,
    onSurface: ColoresCartec.tinta,
    onSurfaceVariant: ColoresCartec.gris,
    surfaceContainerLowest: ColoresCartec.blanco,
    surfaceContainerLow: ColoresCartec.crema,
    surfaceContainer: ColoresCartec.crema,
    surfaceContainerHigh: ColoresCartec.cremaProfunda,
    surfaceContainerHighest: ColoresCartec.cremaProfunda,
    outline: ColoresCartec.dorado,
    outlineVariant: ColoresCartec.doradoClaro,
  );

  final base = ThemeData(colorScheme: esquema, useMaterial3: true, visualDensity: VisualDensity.standard);
  final t = base.textTheme.apply(bodyColor: ColoresCartec.tinta, displayColor: ColoresCartec.azulMarino);
  final redondeo = BorderRadius.circular(14);

  return base.copyWith(
    scaffoldBackgroundColor: ColoresCartec.crema,
    textTheme: t.copyWith(
      displaySmall: t.displaySmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -1, height: 1.1),
      headlineLarge: t.headlineLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5),
      headlineMedium: t.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.4),
      headlineSmall: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
      titleLarge: t.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: t.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      bodyLarge: t.bodyLarge?.copyWith(height: 1.55),
      bodyMedium: t.bodyMedium?.copyWith(height: 1.5),
      labelLarge: t.labelLarge?.copyWith(fontWeight: FontWeight.w700),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: ColoresCartec.azulMarino,
      foregroundColor: ColoresCartec.crema,
      elevation: 0,
      scrolledUnderElevation: 2,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      color: ColoresCartec.blanco,
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: redondeo, side: const BorderSide(color: ColoresCartec.doradoClaro)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: ColoresCartec.azulMarino,
        foregroundColor: ColoresCartec.crema,
        minimumSize: const Size(48, 48), // objetivo táctil mínimo (accesibilidad)
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ColoresCartec.azulMarino,
        minimumSize: const Size(48, 48),
        side: const BorderSide(color: ColoresCartec.dorado, width: 1.5),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: ColoresCartec.azulMarino,
        minimumSize: const Size(48, 44),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: ColoresCartec.blanco,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: ColoresCartec.doradoClaro),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: ColoresCartec.azulMarino, width: 2),
      ),
      floatingLabelStyle: const TextStyle(color: ColoresCartec.azulMarino, fontWeight: FontWeight.w600),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: ColoresCartec.dorado,
      linearTrackColor: ColoresCartec.cremaProfunda,
      circularTrackColor: ColoresCartec.cremaProfunda,
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: ColoresCartec.blanco,
      selectedColor: ColoresCartec.azulMarino,
      secondarySelectedColor: ColoresCartec.azulMarino,
      checkmarkColor: ColoresCartec.crema,
      side: const BorderSide(color: ColoresCartec.doradoClaro),
      // El color del texto depende de si el chip está marcado: sin esto, un
      // FilterChip marcado pintaba texto azul sobre fondo azul (invisible).
      labelStyle: TextStyle(color: _textoChip, fontWeight: FontWeight.w600),
      secondaryLabelStyle: TextStyle(color: _textoChip, fontWeight: FontWeight.w600),
      iconTheme: IconThemeData(color: _textoChip, size: 18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    navigationRailTheme: const NavigationRailThemeData(
      backgroundColor: ColoresCartec.azulMarino,
      indicatorColor: ColoresCartec.dorado,
      selectedIconTheme: IconThemeData(color: ColoresCartec.azulMarino),
      unselectedIconTheme: IconThemeData(color: ColoresCartec.doradoClaro),
      selectedLabelTextStyle: TextStyle(color: ColoresCartec.crema, fontWeight: FontWeight.w700),
      unselectedLabelTextStyle: TextStyle(color: ColoresCartec.doradoClaro),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: ColoresCartec.blanco,
      indicatorColor: ColoresCartec.doradoClaro,
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontSize: 12,
            color: ColoresCartec.azulMarino,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w500,
          )),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: ColoresCartec.blanco,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: ColoresCartec.azulMarino,
      contentTextStyle: TextStyle(color: ColoresCartec.crema),
      actionTextColor: ColoresCartec.doradoClaro,
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: ColoresCartec.azulMarino,
      unselectedLabelColor: ColoresCartec.gris,
      indicatorColor: ColoresCartec.dorado,
      labelStyle: TextStyle(fontWeight: FontWeight.w800),
    ),
    dividerTheme: const DividerThemeData(color: ColoresCartec.doradoClaro, thickness: 1, space: 1),
    listTileTheme: const ListTileThemeData(iconColor: ColoresCartec.azulMarino),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: ColoresCartec.azulProfundo, borderRadius: BorderRadius.circular(8)),
      textStyle: const TextStyle(color: ColoresCartec.crema),
    ),
    // Foco visible al navegar con teclado (accesibilidad).
    focusColor: ColoresCartec.doradoClaro.withValues(alpha: 0.6),
  );
}

final _textoChip = WidgetStateColor.resolveWith(
    (estados) => estados.contains(WidgetState.selected) ? ColoresCartec.crema : ColoresCartec.azulMarino);
