import 'dart:math' as math;

/// A measured value at a position (normalized 0..1 coordinates).
class IdwSample {
  const IdwSample(this.x, this.y, this.value);
  final double x;
  final double y;
  final double value;
}

/// The result of evaluating the interpolator at one spot.
class IdwResult {
  const IdwResult(this.value, this.nearestDistance);

  /// The estimated value (here: dBm).
  final double value;

  /// Distance to the closest real measurement. Used to fade the heatmap out
  /// in areas where we have no data, so we don't "invent" signal far away.
  final double nearestDistance;
}

/// Inverse Distance Weighting (IDW) interpolation.
///
/// HOW IT WORKS (plain English):
/// To guess the signal at a spot you didn't measure, take a weighted average
/// of all the spots you *did* measure. Close points get a big weight, far
/// points a small weight:
///
///     weight = 1 / distance^power
///     estimate = Σ(weight × value) / Σ(weight)
///
/// With power = 2 the influence drops off quickly with distance, which gives
/// a natural-looking map. If you stand exactly on a measured point, you get
/// that point's value.
class IdwInterpolator {
  IdwInterpolator(
    List<IdwSample> samples, {
    required double aspectRatio,
    this.power = 2.0,
  }) {
    // Our coordinates are 0..1 on BOTH axes, but a floor plan is usually not
    // square. Rescale so the longer side = 1 and distances are "real".
    if (aspectRatio >= 1) {
      _sx = 1;
      _sy = 1 / aspectRatio;
    } else {
      _sx = aspectRatio;
      _sy = 1;
    }
    _xs = [for (final s in samples) s.x * _sx];
    _ys = [for (final s in samples) s.y * _sy];
    _values = [for (final s in samples) s.value];
  }

  final double power;
  late final double _sx;
  late final double _sy;
  late final List<double> _xs;
  late final List<double> _ys;
  late final List<double> _values;

  bool get isEmpty => _values.isEmpty;

  /// Estimate the value at normalized position ([nx], [ny]).
  IdwResult evaluate(double nx, double ny) {
    final px = nx * _sx;
    final py = ny * _sy;

    var weightSum = 0.0;
    var valueSum = 0.0;
    var nearest = double.infinity;

    for (var i = 0; i < _values.length; i++) {
      final dx = px - _xs[i];
      final dy = py - _ys[i];
      final d2 = dx * dx + dy * dy;
      final d = math.sqrt(d2);
      if (d < nearest) nearest = d;

      // Exactly on a sample → just return its value (avoids dividing by 0).
      if (d < 1e-9) return IdwResult(_values[i], 0);

      // power == 2 is the common case; 1/d² is faster than pow().
      final w = power == 2 ? 1 / d2 : 1 / math.pow(d, power);
      weightSum += w;
      valueSum += w * _values[i];
    }

    if (weightSum == 0) return IdwResult(double.nan, nearest);
    return IdwResult(valueSum / weightSum, nearest);
  }
}
