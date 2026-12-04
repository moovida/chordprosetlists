import 'package:flutter/material.dart';

const ink = Color(0xFF11141B);
const panel = Color(0xFF191E28);
const raised = Color(0xFF222937);
const line = Color(0xFF303949);
const text = Color(0xFFF3F5FA);
const muted = Color(0xFFACB6C7);
const lime = Color(0xFFC9F584);
const sky = Color(0xFFA8CFFF);

ThemeData chordProSetlistsTheme() {
  final colors =
      ColorScheme.fromSeed(
        seedColor: lime,
        brightness: Brightness.dark,
      ).copyWith(
        primary: lime,
        onPrimary: ink,
        secondary: sky,
        surface: panel,
        onSurface: text,
        outline: line,
      );
  final base = ThemeData(
    colorScheme: colors,
    scaffoldBackgroundColor: ink,
    useMaterial3: true,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: text, displayColor: text),
    dividerColor: line,
    appBarTheme: const AppBarTheme(
      backgroundColor: ink,
      foregroundColor: text,
      centerTitle: false,
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: muted),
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
        side: const BorderSide(color: line),
        foregroundColor: text,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: panel,
      hintStyle: const TextStyle(color: muted),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: line),
      ),
    ),
  );
}
