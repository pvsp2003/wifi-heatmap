import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../models/sample_point.dart';
import '../models/survey.dart';
import 'heatmap_colors.dart';
import 'idw_interpolator.dart';

/// The raw numbers behind a heatmap: one dBm value + one opacity per cell.
class HeatmapGrid {
  const HeatmapGrid(this.width, this.height, this.values, this.fades);
  final int width;
  final int height;
  final Float32List values; // dBm per cell
  final Float32List fades; // 0..1 per cell (0 = far from any measurement)
}

/// Builds the colored heatmap as a small image.
///
/// THE TRICK: instead of computing a color for every single screen pixel
/// (slow), we compute a coarse grid — about 120 cells across — and then let
/// the GPU stretch that tiny image over the floor plan with smooth
/// (bicubic) filtering. The result looks perfectly smooth.
///
/// The math runs on a BACKGROUND ISOLATE (a separate thread), so even a big
/// AR walk with hundreds of points never freezes the screen.
class HeatmapRenderer {
  HeatmapRenderer._();

  static Future<ui.Image?> render({
    required List<SamplePoint> points,
    required double aspectRatio,
    required HeatmapSettings settings,
    int resolution = 120,
  }) async {
    if (points.isEmpty) return null;

    // 1. Heavy part, off the main thread.
    final grid = await Isolate.run(
      () => computeGrid(points, aspectRatio, settings, resolution),
    );

    // 2. Light part on the main thread: paint the cells into an image.
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final paint = ui.Paint()..isAntiAlias = false;
    for (var j = 0; j < grid.height; j++) {
      for (var i = 0; i < grid.width; i++) {
        final k = j * grid.width + i;
        final fade = grid.fades[k];
        if (fade <= 0.01) continue; // fully transparent — skip
        paint.color = HeatmapColors.forRssi(grid.values[k])
            .withValues(alpha: settings.opacity * fade);
        canvas.drawRect(ui.Rect.fromLTWH(i.toDouble(), j.toDouble(), 1, 1), paint);
      }
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage(grid.width, grid.height);
    picture.dispose();
    return image;
  }

  /// Pure math (no Flutter) so it can run in a background isolate.
  static HeatmapGrid computeGrid(
    List<SamplePoint> points,
    double aspectRatio,
    HeatmapSettings settings,
    int resolution,
  ) {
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
    final values = Float32List(w * h);
    final fades = Float32List(w * h);

    for (var j = 0; j < h; j++) {
      final ny = (j + 0.5) / h; // center of the cell, 0..1
      for (var i = 0; i < w; i++) {
        final nx = (i + 0.5) / w;
        final result = interpolator.evaluate(nx, ny);
        values[j * w + i] = result.value;
        // Fade out far from any measurement (the "radial" falloff), unless
        // the user chose to fill the whole plan.
        fades[j * w + i] = fillAll
            ? 1.0
            : 1.0 - smoothstep(fadeStart, settings.spread, result.nearestDistance);
      }
    }
    return HeatmapGrid(w, h, values, fades);
  }

  /// Smooth 0→1 ramp between [edge0] and [edge1] (a classic graphics helper).
  static double smoothstep(double edge0, double edge1, double x) {
    if (edge1 <= edge0) return x < edge0 ? 0 : 1;
    final t = ((x - edge0) / (edge1 - edge0)).clamp(0.0, 1.0).toDouble();
    return t * t * (3 - 2 * t);
  }
}
