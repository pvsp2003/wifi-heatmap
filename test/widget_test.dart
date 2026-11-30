// Unit tests for the math parts of the app. Run with:  flutter test
import 'package:flutter_test/flutter_test.dart';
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
