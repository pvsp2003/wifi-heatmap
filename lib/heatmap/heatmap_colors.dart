import 'dart:ui';

/// The color scale for signal strength.
///
///   -90 dBm and below → deep red   (dead zone)
///   -80 dBm           → orange     (weak)
///   -70 dBm           → yellow     (medium)
///   -60 dBm           → green      (good)
///   -50 dBm and above → blue/cyan  (strong)
///
/// Values in between are blended smoothly.
class HeatmapColors {
  HeatmapColors._();

  static const List<double> dbmStops = [-90, -80, -70, -60, -50];

  static const List<Color> colors = [
    Color(0xFFD50000), // red
    Color(0xFFFF6D00), // orange
    Color(0xFFFFD600), // yellow
    Color(0xFF00E676), // green
    Color(0xFF00B0FF), // blue
  ];

  /// Positions of each color in a 0..1 gradient (for legends).
  static List<double> get legendStops {
    final lo = dbmStops.first, hi = dbmStops.last;
    return [for (final s in dbmStops) (s - lo) / (hi - lo)];
  }

  /// Gradient positions for the gauge, which spans -100..-50 dBm
  /// (i.e. 0..100 % quality).
  static List<double> get gaugeStops =>
      [0, for (final s in dbmStops) (s + 100) / 50];

  static List<Color> get gaugeColors => [colors.first, ...colors];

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
