import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Colours with a fixed meaning across both apps ("Calm light" design).
class MpPalette {
  static const brand = Color(0xFF0F766E); // teal 700
  static const brandSoft = Color(0xFFF0FDFA); // teal 50
  static const ink = Color(0xFF0F172A); // slate 900
  static const muted = Color(0xFF475569); // slate 600
  static const line = Color(0xFFE2E8F0); // slate 200
  static const faint = Color(0xFFF1F5F9); // slate 100
  static const tint = Color(0xFFF8FAFC); // slate 50

  static const success = Color(0xFF15803D);
  static const danger = Color(0xFFB91C1C);
  static const warning = Color(0xFFB45309);

  static const quiz = Color(0xFF0F766E);
  static const video = Color(0xFFBE123C);
  static const pdf = Color(0xFFC2410C);
  static const audio = Color(0xFF7C3AED);
  static const note = Color(0xFF1D4ED8);

  /// Kept for older callers: every course now uses the brand colour.
  static Color accentFor(String text) => brand;
}

/// The look shared by the student app and the admin panel: white surfaces, thin slate
/// borders, one teal accent, Inter (with Noto Sans Malayalam for Malayalam text).
ThemeData buildMpTheme([Brightness brightness = Brightness.light]) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: MpPalette.brand, brightness: brightness).copyWith(
    primary: dark ? const Color(0xFF2DD4BF) : MpPalette.brand,
    onPrimary: dark ? const Color(0xFF042F2E) : Colors.white,
    primaryContainer: dark ? const Color(0xFF134E4A) : MpPalette.brandSoft,
    onPrimaryContainer: dark ? const Color(0xFFCCFBF1) : const Color(0xFF134E4A),
    secondaryContainer: dark ? const Color(0xFF1E293B) : MpPalette.faint,
    onSecondaryContainer: dark ? const Color(0xFFE2E8F0) : MpPalette.ink,
    surface: dark ? const Color(0xFF0F172A) : Colors.white,
    onSurface: dark ? const Color(0xFFF1F5F9) : MpPalette.ink,
    onSurfaceVariant: dark ? const Color(0xFF94A3B8) : MpPalette.muted,
    surfaceContainerLowest: dark ? const Color(0xFF0B1220) : Colors.white,
    surfaceContainerLow: dark ? const Color(0xFF0F172A) : Colors.white,
    surfaceContainer: dark ? const Color(0xFF1E293B) : MpPalette.tint,
    surfaceContainerHigh: dark ? const Color(0xFF1E293B) : MpPalette.faint,
    surfaceContainerHighest: dark ? const Color(0xFF334155) : MpPalette.faint,
    outline: dark ? const Color(0xFF475569) : const Color(0xFF94A3B8),
    outlineVariant: dark ? const Color(0xFF1E293B) : MpPalette.line,
    error: MpPalette.danger,
  );

  final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: brightness);
  final malayalam = GoogleFonts.notoSansMalayalam().fontFamily;
  final text = GoogleFonts.interTextTheme(base.textTheme)
      .apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface, fontFamilyFallback: [?malayalam]);
  TextStyle? w(TextStyle? style, FontWeight weight, [double spacing = -0.2]) =>
      style?.copyWith(fontWeight: weight, letterSpacing: spacing);

  final radius12 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  const buttonSize = Size(0, 48);
  final buttonText = GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w600);

  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    textTheme: text.copyWith(
      displaySmall: w(text.displaySmall, FontWeight.w700, -1),
      headlineMedium: w(text.headlineMedium, FontWeight.w700, -0.5)?.copyWith(fontSize: 26),
      headlineSmall: w(text.headlineSmall, FontWeight.w700, -0.4),
      titleLarge: w(text.titleLarge, FontWeight.w700, -0.3),
      titleMedium: w(text.titleMedium, FontWeight.w600, -0.1),
      titleSmall: w(text.titleSmall, FontWeight.w600, 0),
      labelLarge: w(text.labelLarge, FontWeight.w600, 0),
      bodyLarge: text.bodyLarge?.copyWith(height: 1.5),
      bodyMedium: text.bodyMedium?.copyWith(height: 1.5),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w600, color: scheme.onSurface),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: buttonSize, shape: radius12, textStyle: buttonText, elevation: 0),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: buttonSize,
        shape: radius12,
        textStyle: buttonText,
        side: BorderSide(color: scheme.outlineVariant),
        foregroundColor: scheme.onSurface,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: radius12, textStyle: buttonText),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(shape: radius12, minimumSize: const Size(44, 44)),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        shape: radius12,
        side: BorderSide(color: scheme.outlineVariant),
        selectedBackgroundColor: scheme.primaryContainer,
        selectedForegroundColor: scheme.onPrimaryContainer,
        textStyle: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainer,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      hintStyle: TextStyle(color: scheme.onSurfaceVariant),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: scheme.outlineVariant)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: scheme.primary, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: scheme.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: scheme.error, width: 1.6),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 64,
      elevation: 0,
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Colors.transparent,
      overlayColor: WidgetStateProperty.all(Colors.transparent),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 24,
          color: states.contains(WidgetState.selected) ? scheme.primary : scheme.onSurfaceVariant,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => GoogleFonts.inter(
          fontSize: 12,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
          color: states.contains(WidgetState.selected) ? scheme.primary : scheme.onSurfaceVariant,
        ),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surface,
      indicatorColor: scheme.primaryContainer,
      selectedIconTheme: IconThemeData(color: scheme.primary),
    ),
    chipTheme: ChipThemeData(
      side: BorderSide(color: scheme.outlineVariant),
      backgroundColor: scheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      labelStyle: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: scheme.onSurface),
    ),
    listTileTheme: ListTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      titleTextStyle: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w600, color: scheme.onSurface),
      subtitleTextStyle: GoogleFonts.inter(fontSize: 13, color: scheme.onSurfaceVariant),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    dividerTheme: DividerThemeData(color: scheme.surfaceContainerHigh, thickness: 1, space: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: scheme.surfaceContainerHigh,
      circularTrackColor: scheme.surfaceContainerHigh,
    ),
    switchTheme: SwitchThemeData(
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
  );
}
