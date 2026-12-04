import 'package:flutter/material.dart';

class AppPalette {
  const AppPalette({
    required this.background,
    required this.surface,
    required this.raised,
    required this.border,
    required this.foreground,
    required this.muted,
    required this.accent,
    required this.onAccent,
    required this.info,
    required this.selection,
    required this.directive,
    required this.comment,
    required this.chorusFrame,
  });

  final Color background;
  final Color surface;
  final Color raised;
  final Color border;
  final Color foreground;
  final Color muted;
  final Color accent;
  final Color onAccent;
  final Color info;
  final Color selection;
  final Color directive;
  final Color comment;
  final Color chorusFrame;

  static const dark = AppPalette(
    background: Color(0xFF11141B),
    surface: Color(0xFF191E28),
    raised: Color(0xFF222937),
    border: Color(0xFF303949),
    foreground: Color(0xFFF3F5FA),
    muted: Color(0xFFACB6C7),
    accent: Color(0xFFC9F584),
    onAccent: Color(0xFF11141B),
    info: Color(0xFFA8CFFF),
    selection: Color(0xFF2C3B32),
    directive: Color(0xFFDAB6FF),
    comment: Color(0xFF92B2B4),
    chorusFrame: Color(0xFF78AFC0),
  );

  static const light = AppPalette(
    background: Color(0xFFF4F7F2),
    surface: Color(0xFFFFFFFF),
    raised: Color(0xFFE8EFE8),
    border: Color(0xFFCBD8CC),
    foreground: Color(0xFF17251F),
    muted: Color(0xFF4E6258),
    accent: Color(0xFF356122),
    onAccent: Color(0xFFFFFFFF),
    info: Color(0xFF245B91),
    selection: Color(0xFFDCEBD4),
    directive: Color(0xFF713582),
    comment: Color(0xFF446760),
    chorusFrame: Color(0xFF588592),
  );

  static AppPalette forBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;
}

extension PaletteContext on BuildContext {
  AppPalette get palette => AppPalette.forBrightness(Theme.of(this).brightness);
}

extension LayoutContext on BuildContext {
  bool get compactScreen => MediaQuery.sizeOf(this).shortestSide < 500;
}

ThemeData chordProSetlistsTheme(Brightness brightness) {
  final palette = AppPalette.forBrightness(brightness);
  final colors =
      ColorScheme.fromSeed(
        seedColor: palette.accent,
        brightness: brightness,
      ).copyWith(
        primary: palette.accent,
        onPrimary: palette.onAccent,
        secondary: palette.info,
        secondaryContainer: palette.selection,
        onSecondaryContainer: palette.foreground,
        surface: palette.surface,
        onSurface: palette.foreground,
        onSurfaceVariant: palette.muted,
        outline: palette.border,
      );
  final base = ThemeData(
    colorScheme: colors,
    scaffoldBackgroundColor: palette.background,
    useMaterial3: true,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: palette.foreground,
      displayColor: palette.foreground,
    ),
    dividerColor: palette.border,
    appBarTheme: AppBarTheme(
      backgroundColor: palette.background,
      foregroundColor: palette.foreground,
      centerTitle: false,
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: palette.muted),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(44, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(44, 44),
        side: BorderSide(color: palette.border),
        foregroundColor: palette.foreground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: palette.surface,
      hintStyle: TextStyle(color: palette.muted),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: palette.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: palette.border),
      ),
    ),
  );
}
