import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../heatmap/heatmap_colors.dart';
import '../models/sample_point.dart';
import '../theme/app_theme.dart';

/// Draws a blank "blueprint" grid for users without a floor-plan image.
class GridPainter extends CustomPainter {
  GridPainter({required this.columns, required this.rows});

  final int columns;
  final int rows;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF0C141D));

    final cellW = size.width / columns;
    final cellH = size.height / rows;
    final minor = Paint()
      ..color = AppTheme.accent.withValues(alpha: 0.08)
      ..strokeWidth = 1;
    final major = Paint()
      ..color = AppTheme.accent.withValues(alpha: 0.22)
      ..strokeWidth = 1;

    // Every 5th line is brighter, like graph paper.
    for (var c = 1; c < columns; c++) {
      final x = c * cellW;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), c % 5 == 0 ? major : minor);
    }
    for (var r = 1; r < rows; r++) {
      final y = r * cellH;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), r % 5 == 0 ? major : minor);
    }

    // Outer border
    canvas.drawRect(
      (Offset.zero & size).deflate(1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = AppTheme.accent.withValues(alpha: 0.45),
    );
  }

  @override
  bool shouldRepaint(GridPainter old) =>
      old.columns != columns || old.rows != rows;
}

/// Stretches the small heatmap image over the whole floor plan.
/// FilterQuality.high makes the GPU blend the cells into smooth gradients.
class HeatmapImagePainter extends CustomPainter {
  HeatmapImagePainter(this.image);

  final ui.Image image;

  @override
  void paint(Canvas canvas, Size size) {
    final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    canvas.drawImageRect(
      image,
      src,
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.high,
    );
  }

  @override
  bool shouldRepaint(HeatmapImagePainter old) => old.image != image;
}

/// Draws a colored dot + dBm label for each measured point, and an
/// expanding "ping" ring on the newest one right after it's recorded.
class SamplePointsPainter extends CustomPainter {
  SamplePointsPainter({
    required this.points,
    this.pulse,
    this.pulseIndex,
  }) : super(repaint: pulse);

  final List<SamplePoint> points;
  final Animation<double>? pulse;
  final int? pulseIndex;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final center = Offset(p.x * size.width, p.y * size.height);
      final color = HeatmapColors.forRssi(p.rssi.toDouble());

      // Ping ring for the newest point.
      final t = pulse?.value ?? 1;
      if (i == pulseIndex && t > 0 && t < 1) {
        canvas.drawCircle(
          center,
          7 + 34 * t,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5 * (1 - t) + 0.5
            ..color = color.withValues(alpha: 1 - t),
        );
      }

      // Glow, dot, white outline.
      canvas.drawCircle(
        center,
        10,
        Paint()
          ..color = color.withValues(alpha: 0.4)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
      canvas.drawCircle(center, 6, Paint()..color = color);
      canvas.drawCircle(
        center,
        6,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Colors.white,
      );

      // dBm label under the dot.
      final tp = TextPainter(
        text: TextSpan(
          text: '${p.rssi}',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10,
            fontWeight: FontWeight.w700,
            shadows: [Shadow(color: Colors.black, blurRadius: 3)],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, center + Offset(-tp.width / 2, 9));
    }
  }

  // The points list is changed in place, so always repaint (cheap).
  @override
  bool shouldRepaint(SamplePointsPainter old) => true;
}
