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

/// How a chorus or bridge block is highlighted on the chord sheet.
class SectionStyle {
  const SectionStyle({this.color, required this.fill, required this.border});

  /// Highlight color for fill and border; null follows the current theme.
  final Color? color;

  /// Fill opacity, 0 (none) to 1.
  final double fill;

  /// Border width in sheet points; 0 draws no border.
  final double border;

  static const chorusDefault = SectionStyle(fill: .10, border: 1.4);
  static const bridgeDefault = SectionStyle(fill: .09, border: 0);

  Color resolve(Color themeColor) => color ?? themeColor;

  SectionStyle copyWith({
    Color? color,
    bool themeColor = false,
    double? fill,
    double? border,
  }) => SectionStyle(
    color: themeColor ? null : color ?? this.color,
    fill: fill ?? this.fill,
    border: border ?? this.border,
  );

  Map<String, Object?> toJson() => {
    'color': color?.toARGB32(),
    'fill': fill,
    'border': border,
  };

  static SectionStyle fromJson(Object? json, SectionStyle fallback) {
    if (json is! Map) return fallback;
    final color = json['color'];
    final fill = json['fill'];
    final border = json['border'];
    return SectionStyle(
      color: color is int ? Color(color) : null,
      fill: fill is num ? fill.toDouble().clamp(0, 1) : fallback.fill,
      border: border is num ? border.toDouble().clamp(0, 6) : fallback.border,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SectionStyle &&
      other.color == color &&
      other.fill == fill &&
      other.border == border;

  @override
  int get hashCode => Object.hash(color, fill, border);
}

/// Chorus and bridge highlight settings.
class SectionStyles {
  const SectionStyles({
    this.chorus = SectionStyle.chorusDefault,
    this.bridge = SectionStyle.bridgeDefault,
  });

  final SectionStyle chorus;
  final SectionStyle bridge;

  SectionStyles copyWith({SectionStyle? chorus, SectionStyle? bridge}) =>
      SectionStyles(
        chorus: chorus ?? this.chorus,
        bridge: bridge ?? this.bridge,
      );

  Map<String, Object?> toJson() => {
    'chorus': chorus.toJson(),
    'bridge': bridge.toJson(),
  };

  static SectionStyles fromJson(Object? json) => json is Map
      ? SectionStyles(
          chorus: SectionStyle.fromJson(
            json['chorus'],
            SectionStyle.chorusDefault,
          ),
          bridge: SectionStyle.fromJson(
            json['bridge'],
            SectionStyle.bridgeDefault,
          ),
        )
      : const SectionStyles();

  @override
  bool operator ==(Object other) =>
      other is SectionStyles &&
      other.chorus == chorus &&
      other.bridge == bridge;

  @override
  int get hashCode => Object.hash(chorus, bridge);
}

class SectionStylesScope extends InheritedWidget {
  const SectionStylesScope({
    super.key,
    required this.styles,
    required super.child,
  });

  final SectionStyles styles;

  static SectionStyles of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<SectionStylesScope>()
          ?.styles ??
      const SectionStyles();

  @override
  bool updateShouldNotify(SectionStylesScope oldWidget) =>
      oldWidget.styles != styles;
}
