import 'dart:isolate';
import 'dart:math' as math;

import '../heatmap/idw_interpolator.dart';
import '../models/survey.dart';
import 'router_locator.dart';

/// The five signal bands used everywhere in the app.
enum SignalTier {
  excellent('Excellent', '≥ -55 dBm', -50),
  good('Good', '-56 to -67', -61),
  fair('Fair', '-68 to -75', -71),
  weak('Weak', '-76 to -85', -80),
  dead('Dead zone', '< -85 dBm', -90);

  const SignalTier(this.label, this.range, this.representativeDbm);
  final String label;
  final String range;

  /// A typical value inside the band (used to pick its color).
  final double representativeDbm;

  static SignalTier of(double rssi) {
    if (rssi >= -55) return excellent;
    if (rssi >= -67) return good;
    if (rssi >= -75) return fair;
    if (rssi >= -85) return weak;
    return dead;
  }
}

/// A plain-English tip with an icon hint.
class CoverageTip {
  const CoverageTip(this.kind, this.text);
  final TipKind kind;
  final String text;
}

enum TipKind { good, info, fix }

/// Summary of a survey: how much of the area falls in each signal band,
/// headline numbers, router estimate, and suggestions.
class CoverageReport {
  CoverageReport._({
    required this.share,
    required this.averageRssi,
    required this.bestRssi,
    required this.worstRssi,
    required this.sampleCount,
    required this.areaSquareMeters,
    required this.router,
    required this.tips,
  });

  /// Fraction (0..1) of the measured area in each band. Sums to 1.
  final Map<SignalTier, double> share;
  final double averageRssi;
  final int bestRssi;
  final int worstRssi;
  final int sampleCount;

  /// Only for AR surveys (real meters).
  final double? areaSquareMeters;
  final RouterEstimate? router;
  final List<CoverageTip> tips;

  /// Share of the area that's "good or better" — the headline number.
  double get usableShare => (share[SignalTier.excellent] ?? 0) + (share[SignalTier.good] ?? 0);

  /// Same as [build], but on a background isolate so the UI never freezes.
  static Future<CoverageReport?> buildAsync(Survey survey) =>
      Isolate.run(() => build(survey));

  static CoverageReport? build(Survey survey) {
    final points = survey.points;
    if (points.isEmpty) return null;

    // 1. Sample the interpolated map on a grid, but only cells close enough to
    //    a real measurement count as "measured area".
    final idw = IdwInterpolator(
      [for (final p in points) IdwSample(p.x, p.y, p.rssi.toDouble())],
      aspectRatio: survey.aspectRatio,
      power: survey.settings.power,
    );
    const n = 60;
    final cols = survey.aspectRatio >= 1 ? n : math.max(1, (n * survey.aspectRatio).round());
    final rows = survey.aspectRatio >= 1 ? math.max(1, (n / survey.aspectRatio).round()) : n;
    final fillAll = survey.settings.spread >= HeatmapSettings.maxSpread;
    final radius = survey.settings.spread * 0.8;

    final counts = {for (final t in SignalTier.values) t: 0};
    // Where the weak/dead cells are, to describe their location.
    var weakSumX = 0.0, weakSumY = 0.0, weakCount = 0;
    var deadSumX = 0.0, deadSumY = 0.0, deadCount = 0;
    var covered = 0;

    for (var j = 0; j < rows; j++) {
      for (var i = 0; i < cols; i++) {
        final nx = (i + 0.5) / cols, ny = (j + 0.5) / rows;
        final r = idw.evaluate(nx, ny);
        if (!fillAll && r.nearestDistance > radius) continue;
        covered++;
        final tier = SignalTier.of(r.value);
        counts[tier] = counts[tier]! + 1;
        if (tier == SignalTier.dead) {
          deadSumX += nx;
          deadSumY += ny;
          deadCount++;
        } else if (tier == SignalTier.weak) {
          weakSumX += nx;
          weakSumY += ny;
          weakCount++;
        }
      }
    }
    final total = math.max(1, covered);
    final share = {for (final t in SignalTier.values) t: counts[t]! / total};

    // 2. Headline numbers.
    final values = [for (final p in points) p.rssi];
    final avg = values.reduce((a, b) => a + b) / values.length;
    final w = survey.widthMeters, d = survey.depthMeters;
    final area = (w != null && d != null) ? w * d * covered / (cols * rows) : null;

    // 3. Router estimate + tips.
    final router = RouterLocator.locate(survey);
    final tips = <CoverageTip>[];
    final weakShare = share[SignalTier.weak]! + share[SignalTier.dead]!;

    if (points.length < 8) {
      tips.add(CoverageTip(TipKind.info,
          'Only ${points.length} points so far. Measure more of the space for a reliable picture.'));
    }

    if (weakShare < 0.05 && (share[SignalTier.excellent]! + share[SignalTier.good]!) > 0.8) {
      tips.add(const CoverageTip(TipKind.good,
          'Coverage is solid everywhere you measured. No changes needed.'));
    }

    if (deadCount > 0 && share[SignalTier.dead]! >= 0.05) {
      final where = describeRegion(deadSumX / deadCount, deadSumY / deadCount);
      tips.add(CoverageTip(TipKind.fix,
          'Dead zone toward the $where (${_pct(share[SignalTier.dead]!)} of the area). '
          'A mesh node or extender placed halfway between the router and that area would cover it.'));
    } else if (weakCount > 0 && share[SignalTier.weak]! >= 0.15) {
      final where = describeRegion(weakSumX / weakCount, weakSumY / weakCount);
      tips.add(CoverageTip(TipKind.fix,
          'Signal is weak toward the $where (${_pct(share[SignalTier.weak]!)} of the area). '
          'Fine for browsing, but video calls may stutter there.'));
    }

    if (router != null && router.confidence != EstimateConfidence.low && weakShare >= 0.1) {
      final offCenter = math.sqrt(math.pow(router.x - 0.5, 2) + math.pow(router.y - 0.5, 2));
      if (offCenter > 0.3) {
        tips.add(CoverageTip(TipKind.fix,
            'The router seems to sit toward the ${describeRegion(router.x, router.y)}. '
            'Moving it toward the middle of the space usually evens out coverage.'));
      }
    }

    final drop = values.reduce(math.max) - values.reduce(math.min);
    if (drop >= 30) {
      tips.add(CoverageTip(TipKind.info,
          'Signal drops $drop dB across the space. Thick walls, floors, mirrors or metal between '
          'the router and the weak spots are the usual cause. Placing the router up high and in '
          'the open helps.'));
    }

    if (tips.isEmpty) {
      tips.add(const CoverageTip(TipKind.info,
          'Coverage is mixed but usable. Check the map for the weakest rooms.'));
    }

    return CoverageReport._(
      share: share,
      averageRssi: avg,
      bestRssi: values.reduce(math.max),
      worstRssi: values.reduce(math.min),
      sampleCount: points.length,
      areaSquareMeters: area,
      router: router,
      tips: tips,
    );
  }

  static String _pct(double f) => '${(f * 100).round()}%';

  /// Turns a normalized map position into words, e.g. "top-left of the map".
  static String describeRegion(double x, double y) {
    final h = x < 0.36 ? 'left' : (x > 0.64 ? 'right' : '');
    final v = y < 0.36 ? 'top' : (y > 0.64 ? 'bottom' : '');
    if (h.isEmpty && v.isEmpty) return 'middle of the map';
    if (h.isEmpty) return '$v of the map';
    if (v.isEmpty) return '$h side of the map';
    return '$v-$h of the map';
  }
}
