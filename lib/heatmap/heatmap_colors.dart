import 'dart:ui';

/// The color scale for signal strength.
///
/// It's a *diverging* scale: two colors pulling away from a neutral middle.
///
///   -90 dBm and below → red        (dead zone)
///   -80 dBm           → light red  (weak)
///   -70 dBm           → gray       (fair — the neutral midpoint)
///   -60 dBm           → mid blue   (good)
///   -50 dBm and above → light blue (strong)
///
/// Why not a rainbow (red→yellow→green→blue)? Rainbows have no natural order,
/// make bands that aren't in the data, and red/green is hard for colorblind
/// people to tell apart. Red vs blue reads clearly for almost everyone.
/// The ends are the brightest steps because the app has a dark background.
class HeatmapColors {
  HeatmapColors._();

  static const List<double> dbmStops = [-90, -80, -70, -60, -50];

  static const List<Color> colors = [
    Color(0xFFF06B66), // red        — dead zone
    Color(0xFFB8433F), // deep red   — weak
    Color(0xFF5E5E5E), // gray       — fair (neutral)
    Color(0xFF2370CD), // blue       — good
    Color(0xFF6AABF1), // light blue — strong
  ];

  /// Positions of each color in a 0..1 gradient (for legends).
  static List<double> get legendStops {
    final lo = dbmStops.first, hi = dbmStops.last;
    return [for (final s in dbmStops) (s - lo) / (hi - lo)];
  }

  /// The color for a given signal strength.
  static Color forRssi(double rssi) {
    if (rssi.isNaN || rssi <= dbmStops.first) return colors.first;
    if (rssi >= dbmStops.last) return colors.last;
    for (var i = 0; i < dbmStops.length - 1; i++) {
      if (rssi <= dbmStops[i + 1]) {
        final t = (rssi - dbmStops[i]) / (dbmStops[i + 1] - dbmStops[i]);
        return Color.lerp(colors[i], colors[i + 1], t)!;
      }
    }
    return colors.last;
  }
}
