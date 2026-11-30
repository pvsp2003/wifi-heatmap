// Unit tests for the math parts of the app. Run with:  flutter test
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_heatmap/analysis/coverage_report.dart';
import 'package:wifi_heatmap/analysis/router_locator.dart';
import 'package:wifi_heatmap/models/sample_point.dart';
import 'package:wifi_heatmap/models/survey.dart';
import 'package:wifi_heatmap/services/ar_service.dart';
import 'package:wifi_heatmap/heatmap/heatmap_colors.dart';
import 'package:wifi_heatmap/heatmap/idw_interpolator.dart';
import 'package:wifi_heatmap/utils/signal_utils.dart';

void main() {
  group('IDW interpolation', () {
    final idw = IdwInterpolator(
      const [IdwSample(0, 0, -40), IdwSample(1, 0, -80)],
      aspectRatio: 1,
    );

    test('returns the exact value on a sample point', () {
      expect(idw.evaluate(0, 0).value, -40);
      expect(idw.evaluate(1, 0).value, -80);
    });

    test('halfway between two points is the average', () {
      expect(idw.evaluate(0.5, 0).value, closeTo(-60, 1e-9));
    });

    test('closer to a point means closer to its value', () {
      expect(idw.evaluate(0.2, 0).value, greaterThan(-60));
    });

    test('reports distance to the nearest sample', () {
      expect(idw.evaluate(0.25, 0).nearestDistance, closeTo(0.25, 1e-9));
    });
  });

  group('AR walk → survey', () {
    final survey = ArService.surveyFromArJson({
      'samples': [
        {'x': 0.0, 'z': 0.0, 'h': 1.1, 'rssi': -50, 'ssid': 'Home', 't': 0},
        {'x': 4.0, 'z': 0.0, 'h': 1.1, 'rssi': -70, 'ssid': 'Home', 't': 1},
        {'x': 4.0, 'z': 2.0, 'h': 1.2, 'rssi': -85, 'ssid': 'Home', 't': 2},
      ],
      'path': [0.0, 0.0, 4.0, 0.0, 4.0, 2.0],
      'floors': [],
      'walls': [
        [0.0, -0.5, 4.0, -0.5],
      ],
    }, name: 'test');

    test('walls are kept and expand the map', () {
      expect(survey.arWalls.length, 1);
      // Wall at z = -0.5 pushes the top edge out: depth = 2.5 m + 1.5 m margin.
      expect(survey.depthMeters, closeTo(4.0, 1e-9));
    });

    test('size in meters includes the margin', () {
      expect(survey.widthMeters, closeTo(5.5, 1e-9)); // 4 m + 2 × 0.75
      expect(survey.aspectRatio, closeTo(5.5 / 4.0, 1e-9));
    });

    test('positions are normalized to 0..1', () {
      final first = survey.points.first;
      expect(first.x, closeTo(0.75 / 5.5, 1e-9));
      expect(first.y, closeTo(1.25 / 4.0, 1e-9)); // 0.5 m wall offset + 0.75 m margin
      expect(first.height, 1.1);
      expect(survey.arPath.length, 6);
    });

    test('survives a save/load round trip', () {
      final copy = Survey.fromJson(
          Map<String, dynamic>.from(jsonDecode(jsonEncode(survey.toJson())) as Map));
      expect(copy.type, FloorPlanType.ar);
      expect(copy.widthMeters, survey.widthMeters);
      expect(copy.arPath, survey.arPath);
      expect(copy.points.last.height, 1.2);
    });
  });

  group('Router finder', () {
    // A fake 10 m × 6 m room with the router at (3 m, 2 m). Readings follow
    // the path-loss formula exactly: rssi = -30 - 10·3·log10(distance).
    Survey fakeSurvey({double noise = 0}) {
      final points = <SamplePoint>[];
      var k = 0;
      for (var i = 0; i <= 8; i++) {
        for (var j = 0; j <= 5; j++) {
          final x = 0.5 + i * 9 / 8, y = 0.5 + j * 5 / 5;
          final dist = math.max(0.5, math.sqrt(math.pow(x - 3, 2) + math.pow(y - 2, 2)));
          final wobble = noise * ((k++ % 3) - 1); // deterministic ±noise
          points.add(SamplePoint(
            x: x / 10,
            y: y / 6,
            rssi: (-30 - 30 * math.log(dist) / math.ln10 + wobble).round(),
            time: DateTime(2026),
          ));
        }
      }
      return Survey(
        id: 't',
        name: 't',
        type: FloorPlanType.ar,
        aspectRatio: 10 / 6,
        widthMeters: 10,
        depthMeters: 6,
        points: points,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
    }

    test('finds the router within 0.5 m on clean data', () {
      final r = RouterLocator.locate(fakeSurvey())!;
      expect((r.x * 10 - 3).abs(), lessThan(0.5));
      expect((r.y * 6 - 2).abs(), lessThan(0.5));
      expect(r.pathLossExponent, closeTo(3, 0.3));
      expect(r.confidence, EstimateConfidence.high);
    });

    test('still close with noisy readings', () {
      final r = RouterLocator.locate(fakeSurvey(noise: 3))!;
      expect((r.x * 10 - 3).abs(), lessThan(1.0));
      expect((r.y * 6 - 2).abs(), lessThan(1.0));
    });

    test('needs at least 5 points', () {
      final s = fakeSurvey();
      s.points.removeRange(4, s.points.length);
      expect(RouterLocator.locate(s), isNull);
    });

    test('coverage report shares add up to 100%', () {
      final report = CoverageReport.build(fakeSurvey())!;
      final total = report.share.values.reduce((a, b) => a + b);
      expect(total, closeTo(1, 1e-9));
      expect(report.areaSquareMeters, isNotNull);
      expect(report.tips, isNotEmpty);
    });

    test('region words', () {
      expect(CoverageReport.describeRegion(0.1, 0.1), 'top-left of the map');
      expect(CoverageReport.describeRegion(0.5, 0.9), 'bottom of the map');
      expect(CoverageReport.describeRegion(0.5, 0.5), 'middle of the map');
    });
  });

  group('Signal helpers', () {
    test('quality mapping', () {
      expect(SignalUtils.rssiToQuality(-50), 100);
      expect(SignalUtils.rssiToQuality(-100), 0);
      expect(SignalUtils.rssiToQuality(-75), 50);
      expect(SignalUtils.rssiToQuality(-20), 100); // clamped
    });

    test('channels', () {
      expect(SignalUtils.frequencyToChannel(2412), 1);
      expect(SignalUtils.frequencyToChannel(2437), 6);
      expect(SignalUtils.frequencyToChannel(5180), 36);
      expect(SignalUtils.frequencyToChannel(5955), 1);
    });

    test('colors at the ends of the scale', () {
      expect(HeatmapColors.forRssi(-100), HeatmapColors.colors.first);
      expect(HeatmapColors.forRssi(-30), HeatmapColors.colors.last);
    });
  });
}
