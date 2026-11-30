import 'dart:isolate';
import 'dart:math' as math;

import '../models/survey.dart';

/// How sure we are about the router position.
enum EstimateConfidence { high, medium, low }

/// Where the router probably is.
class RouterEstimate {
  const RouterEstimate({
    required this.x,
    required this.y,
    required this.rmsErrorDb,
    required this.pathLossExponent,
    required this.confidence,
  });

  /// Normalized position (0..1), same as sample points.
  final double x;
  final double y;

  /// Average mismatch between the model and the real readings, in dB.
  final double rmsErrorDb;

  /// How quickly the signal fades with distance (2 = open space, 3–4 =
  /// typical home with walls).
  final double pathLossExponent;
  final EstimateConfidence confidence;
}

/// Estimates where the Wi-Fi router is from the measured points.
///
/// THE IDEA: radio signals fade in a predictable way with distance — the
/// "log-distance path loss model":
///
///     rssi = P0 - 10 · n · log10(distance)
///
/// P0 is the signal 1 m from the router, n is how fast it fades. If we guess
/// a router position, we can check how well that formula fits all our
/// readings. So we try lots of positions on a grid, fit P0 and n for each one
/// (a simple straight-line fit), and keep the position that fits best.
/// Then we search more finely around that spot.
///
/// Walls make real signals messier than the formula, so this is an estimate —
/// usually within a couple of meters if you measured all around the space.
class RouterLocator {
  RouterLocator._();

  /// Need at least this many points to try.
  static const int minPoints = 5;

  static final double _invLn10 = 1 / math.ln10;

  /// Same as [locate], but on a background isolate so the UI never freezes.
  static Future<RouterEstimate?> locateAsync(Survey survey) {
    if (survey.points.length < minPoints) return Future.value(null);
    return Isolate.run(() => locate(survey));
  }

  /// More points than this are evenly thinned out — the fit is just as good
  /// and it stays fast even for a long AR walk.
  static const int _maxPointsForFit = 150;

  static RouterEstimate? locate(Survey survey) {
    final all = survey.points;
    if (all.length < minPoints) return null;
    final step = (all.length / _maxPointsForFit).ceil();
    final points = step <= 1 ? all : [for (var i = 0; i < all.length; i += step) all[i]];

    // Work in meters (or "virtual meters" for image/grid plans).
    final w = survey.widthMeters ?? (survey.aspectRatio >= 1 ? 10.0 : 10.0 * survey.aspectRatio);
    final d = survey.depthMeters ?? w / survey.aspectRatio;
    final xs = [for (final p in points) p.x * w];
    final ys = [for (final p in points) p.y * d];
    final rssi = [for (final p in points) p.rssi.toDouble()];

    // Pass 1: coarse grid, allowing the router slightly outside the plan.
    var best = _search(xs, ys, rssi, -0.1 * w, 1.1 * w, -0.1 * d, 1.1 * d, 40);
    if (best == null) return _fallback(survey);

    // Pass 2: fine grid around the best coarse cell.
    final cellX = 1.2 * w / 40, cellY = 1.2 * d / 40;
    best = _search(xs, ys, rssi, best.x - cellX, best.x + cellX, best.y - cellY,
            best.y + cellY, 20) ??
        best;

    final rms = math.sqrt(math.max(0.0, best.sse) / points.length);
    final range = rssi.reduce(math.max) - rssi.reduce(math.min);
    final confidence = (rms < 4 && range >= 12 && points.length >= 10)
        ? EstimateConfidence.high
        : (rms < 7 && range >= 6)
            ? EstimateConfidence.medium
            : EstimateConfidence.low;

    return RouterEstimate(
      x: (best.x / w).clamp(0.0, 1.0).toDouble(),
      y: (best.y / d).clamp(0.0, 1.0).toDouble(),
      rmsErrorDb: rms,
      pathLossExponent: best.n,
      confidence: confidence,
    );
  }

  /// Tries every position on a [steps]×[steps] grid; returns the best fit.
  static _Fit? _search(List<double> xs, List<double> ys, List<double> rssi,
      double x0, double x1, double y0, double y1, int steps) {
    _Fit? best;
    final count = xs.length;
    var syy = 0.0; // Σ rssi² — the same for every candidate
    for (final v in rssi) {
      syy += v * v;
    }
    for (var i = 0; i <= steps; i++) {
      final cx = x0 + (x1 - x0) * i / steps;
      for (var j = 0; j <= steps; j++) {
        final cy = y0 + (y1 - y0) * j / steps;

        // Straight-line fit:  rssi = a + b · log10(distance)
        var sx = 0.0, sy = 0.0, sxx = 0.0, sxy = 0.0;
        for (var k = 0; k < count; k++) {
          final dx = xs[k] - cx, dy = ys[k] - cy;
          // log10(distance) = 0.5 · log10(distance²) — avoids a square root.
          final d2 = math.max(0.25, dx * dx + dy * dy); // min distance 0.5 m
          final l = 0.5 * math.log(d2) * _invLn10;
          sx += l;
          sy += rssi[k];
          sxx += l * l;
          sxy += l * rssi[k];
        }
        final denom = count * sxx - sx * sx;
        if (denom.abs() < 1e-9) continue;
        final b = (count * sxy - sx * sy) / denom;
        final a = (sy - b * sx) / count;
        final n = -b / 10; // path-loss exponent
        if (n < 1.0 || n > 6.0) continue; // not physically sensible

        // Sum of squared errors, expanded so no second pass over the points
        // is needed:  Σ(y - a - b·l)² = Σy² - 2aΣy - 2bΣly + n·a² + 2abΣl + b²Σl²
        final sse = syy - 2 * a * sy - 2 * b * sxy + count * a * a + 2 * a * b * sx + b * b * sxx;
        if (best == null || sse < best.sse) best = _Fit(cx, cy, sse, n);
      }
    }
    return best;
  }

  /// If no fit makes sense, guess the strongest reading's position.
  static RouterEstimate _fallback(Survey survey) {
    final strongest = survey.points.reduce((a, b) => a.rssi >= b.rssi ? a : b);
    return RouterEstimate(
      x: strongest.x,
      y: strongest.y,
      rmsErrorDb: double.nan,
      pathLossExponent: double.nan,
      confidence: EstimateConfidence.low,
    );
  }
}

class _Fit {
  const _Fit(this.x, this.y, this.sse, this.n);
  final double x, y, sse, n;
}
