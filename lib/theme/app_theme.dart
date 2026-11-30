import 'package:flutter/material.dart';

/// All app colors and the dark "tech" theme live here, so the look can be
/// changed in one place.
class AppTheme {
  AppTheme._();

  static const background = Color(0xFF070B11); // near-black navy
  static const surface = Color(0xFF111821); // cards
  static const surfaceHigh = Color(0xFF18222E); // dialogs, raised bits
  static const accent = Color(0xFF00E5FF); // neon cyan
  static const accent2 = Color(0xFF7C4DFF); // electric violet
  static const textMuted = Color(0xFF8A9BB0);
  static const danger = Color(0xFFFF5252);

  static ThemeData get dark {
    const scheme = ColorScheme.dark(
      primary: accent,
      onPrimary: Colors.black,
      secondary: accent2,
      onSecondary: Colors.white,
      surface: surface,
      onSurface: Colors.white,
      error: danger,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      // Smooth zoom transition when moving between screens.
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: ZoomPageTransitionsBuilder(),
      }),
    );
  }

  /// Subtle glowing gradient used behind the home screen.
  static const backgroundDecoration = BoxDecoration(
    gradient: RadialGradient(
      center: Alignment(0, -0.6),
      radius: 1.2,
      colors: [Color(0xFF0E2233), background],
    ),
  );

  /// Small uppercase label style ("NETWORK", "CHANNEL", ...).
  static const labelStyle = TextStyle(
    color: textMuted,
    fontSize: 11,
    letterSpacing: 1.4,
    fontWeight: FontWeight.w600,
  );
}
