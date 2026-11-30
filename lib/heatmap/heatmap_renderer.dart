import 'dart:math' as math;
import 'dart:ui' as ui;

import '../models/sample_point.dart';
import '../models/survey.dart';
import 'heatmap_colors.dart';
import 'idw_interpolator.dart';

/// Builds the colored heatmap as a small image.
///
/// THE TRICK: instead of computing a color for every single screen pixel
/// (slow), we compute a coarse grid — about 120 cells across — and then let
/// the GPU stretch that tiny image over the floor plan with smooth
/// (bicubic) filtering. The result looks perfectly smooth and renders in
/// a few milliseconds.
class HeatmapRenderer {
  HeatmapRenderer._();

  static Future<ui.Image?> render({
    required List<SamplePoint> points,
    required double aspectRatio,
    required HeatmapSettings settings,
    int resolution = 120,
  }) async {
    if (points.isEmpty) return null;

    final interpolator = IdwInterpolator(
      [for (final p in points) IdwSample(p.x, p.y, p.rssi.toDouble())],
      aspectRatio: aspectRatio,
      power: settings.power,
    );

    // Grid size: `resolution` cells along the longer side.
    final int w, h;
    if (aspectRatio >= 1) {
      w = resolution;
      h = math.max(1, (resolution / aspectRatio).round());
    } else {
      h = resolution;
      w = math.max(1, (resolution * aspectRatio).round());
    }

    final fillAll = settings.spread >= HeatmapSettings.maxSpread;
    final fadeStart = settings.spread * 0.55;

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final paint = ui.Paint()..isAntiAlias = false;

    for (var j = 0; j < h; j++) {
      final ny = (j + 0.5) / h; // center of the cell, 0..1
      for (var i = 0; i < w; i++) {
        final nx = (i + 0.5) / w;
        final result = interpolator.evaluate(nx, ny);

        // Fade out far from any measurement (the "radial" falloff), unless
        // the user chose to fill the whole plan.
        final fade = fillAll
            ? 1.0
            : 1.0 - _smoothstep(fadeStart, settings.spread, result.nearestDistance);
        if (fade <= 0.01) continue; // fully transparent — skip

        paint.color = HeatmapColors.forRssi(result.value)
            .withValues(alpha: settings.opacity * fade);
        canvas.drawRect(
            ui.Rect.fromLTWH(i.toDouble(), j.toDouble(), 1, 1), paint);
      }
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(w, h);
    picture.dispose();
    return image;
  }

  /// Smooth 0→1 ramp between [edge0] and [edge1] (a classic graphics helper).
  static double _smoothstep(double edge0, double edge1, double x) {
    if (edge1 <= edge0) return x < edge0 ? 0 : 1;
    final t = ((x - edge0) / (edge1 - edge0)).clamp(0.0, 1.0).toDouble();
    return t * t * (3 - 2 * t);
  }
}
