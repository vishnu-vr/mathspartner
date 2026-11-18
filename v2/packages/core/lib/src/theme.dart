import 'package:flutter/material.dart';

/// Colours with a fixed meaning across both apps.
class MpPalette {
  static const brand = Color(0xFF4F46E5);
  static const success = Color(0xFF16A34A);
  static const danger = Color(0xFFDC2626);
  static const warning = Color(0xFFD97706);

  static const quiz = Color(0xFF4F46E5);
  static const video = Color(0xFFE11D48);
  static const pdf = Color(0xFFEA580C);
  static const audio = Color(0xFF0D9488);
  static const note = Color(0xFF0284C7);

  /// Accent colours handed out to courses, picked by [accentFor].
  static const accents = [
    Color(0xFF4F46E5),
    Color(0xFF0D9488),
    Color(0xFFEA580C),
    Color(0xFFDB2777),
    Color(0xFF0284C7),
    Color(0xFF7C3AED),
    Color(0xFF65A30D),
  ];

  /// The same text always gets the same accent.
  static Color accentFor(String text) {
    var hash = 0;
    for (final unit in text.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return accents[hash % accents.length];
  }
}

/// The look shared by the student app and the admin panel: soft surfaces, rounded shapes,
/// no drop shadows, strong type hierarchy.
ThemeData buildMpTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: MpPalette.brand, brightness: brightness).copyWith(
    surface: dark ? const Color(0xFF0F1117) : const Color(0xFFF5F6FA),
    surfaceContainerLowest: dark ? const Color(0xFF0B0D12) : Colors.white,
    surfaceContainerLow: dark ? const Color(0xFF171A22) : Colors.white,
    surfaceContainer: dark ? const Color(0xFF1B1F29) : const Color(0xFFEEF0F6),
    surfaceContainerHigh: dark ? const Color(0xFF222733) : const Color(0xFFE8EAF2),
    surfaceContainerHighest: dark ? const Color(0xFF2A303D) : const Color(0xFFE2E5EE),
    outlineVariant: dark ? const Color(0xFF2A303D) : const Color(0xFFE3E6EF),
  );

  final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: brightness);
  final text = base.textTheme;
  TextStyle? tighten(TextStyle? style, FontWeight weight, [double spacing = -0.3]) =>
      style?.copyWith(fontWeight: weight, letterSpacing: spacing);

  final shape14 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  const buttonSize = Size(0, 52);
  const buttonText = TextStyle(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: 0);

  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    splashFactory: InkSparkle.splashFactory,
    textTheme: text.copyWith(
      displaySmall: tighten(text.displaySmall, FontWeight.w700, -1),
      headlineMedium: tighten(text.headlineMedium, FontWeight.w700, -0.6),
      headlineSmall: tighten(text.headlineSmall, FontWeight.w700, -0.4),
      titleLarge: tighten(text.titleLarge, FontWeight.w700),
      titleMedium: tighten(text.titleMedium, FontWeight.w600, -0.1),
      titleSmall: tighten(text.titleSmall, FontWeight.w600, 0),
      labelLarge: tighten(text.labelLarge, FontWeight.w600, 0),
      bodyLarge: text.bodyLarge?.copyWith(height: 1.45),
      bodyMedium: text.bodyMedium?.copyWith(height: 1.45),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: tighten(text.titleLarge, FontWeight.w700)?.copyWith(color: scheme.onSurface, fontSize: 20),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: buttonSize, shape: shape14, textStyle: buttonText),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: buttonSize,
        shape: shape14,
        textStyle: buttonText,
        side: BorderSide(color: scheme.outlineVariant),
        foregroundColor: scheme.onSurface,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: shape14, textStyle: buttonText),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainer,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: scheme.primary, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: scheme.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: scheme.error, width: 1.6),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 68,
      elevation: 0,
      backgroundColor: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.primaryContainer,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 12,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          color: states.contains(WidgetState.selected) ? scheme.onSurface : scheme.onSurfaceVariant,
        ),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      indicatorColor: scheme.primaryContainer,
    ),
    chipTheme: ChipThemeData(
      side: BorderSide.none,
      backgroundColor: scheme.surfaceContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      labelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: scheme.onSurface),
    ),
    listTileTheme: ListTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titleTextStyle: tighten(text.titleMedium, FontWeight.w600, -0.1)?.copyWith(color: scheme.onSurface, fontSize: 15.5),
      subtitleTextStyle: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontSize: 13),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, thickness: 1, space: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: scheme.surfaceContainerHighest,
      circularTrackColor: scheme.surfaceContainerHighest,
    ),
  );
}
