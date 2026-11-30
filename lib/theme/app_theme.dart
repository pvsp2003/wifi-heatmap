import 'package:flutter/material.dart';

/// All app colors and the theme live here, so the look can be changed in one
/// place.
///
/// The style is deliberately plain: neutral grays, hairline borders, no glows
/// or gradients. Color is saved for the data (the signal scale), so it means
/// something when you see it.
class AppTheme {
  AppTheme._();

  // Surfaces
  static const background = Color(0xFF0B0B0B); // page
  static const surface = Color(0xFF191919); // cards, sheets
  static const surfaceHigh = Color(0xFF222222); // dialogs, raised bits

  // Ink
  static const textPrimary = Color(0xFFEFEFEF);
  static const textMuted = Color(0xFF9C9C9C);

  // Lines
  static const hairline = Color(0x1AFFFFFF); // 10% white
  static const gridline = Color(0xFF303030);

  /// Interactive accent (buttons, active toggles) — off-white, not a color.
  static const accent = textPrimary;

  /// Used for a few markers that must stand apart from the signal scale
  /// (walk start point, router estimate).
  static const accent2 = Color(0xFFE76624);

  static const danger = Color(0xFFDC3C3D);

  static ThemeData get dark {
    const scheme = ColorScheme.dark(
      primary: textPrimary,
      onPrimary: Color(0xFF0B0B0B),
      secondary: textMuted,
      onSecondary: Color(0xFF0B0B0B),
      surface: surface,
      onSurface: textPrimary,
      error: danger,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      splashFactory: InkRipple.splashFactory,
      dividerColor: hairline,
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: ZoomPageTransitionsBuilder(),
      }),
    );
  }

  /// Plain page background (kept as a decoration so screens can swap it).
  static const backgroundDecoration = BoxDecoration(color: background);

  /// Small uppercase label style ("NETWORK", "CHANNEL", ...).
  static const labelStyle = TextStyle(
    color: textMuted,
    fontSize: 11,
    letterSpacing: 0.8,
    fontWeight: FontWeight.w500,
  );
}
