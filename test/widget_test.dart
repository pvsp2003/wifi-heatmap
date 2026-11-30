// Unit tests for the math parts of the app. Run with:  flutter test
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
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
    }, name: 'test');

    test('size in meters includes the margin', () {
      expect(survey.widthMeters, closeTo(5.5, 1e-9)); // 4 m + 2 × 0.75
      expect(survey.depthMeters, closeTo(3.5, 1e-9)); // 2 m + 2 × 0.75
      expect(survey.aspectRatio, closeTo(5.5 / 3.5, 1e-9));
    });

    test('positions are normalized to 0..1', () {
      final first = survey.points.first;
      expect(first.x, closeTo(0.75 / 5.5, 1e-9));
      expect(first.y, closeTo(0.75 / 3.5, 1e-9));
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
