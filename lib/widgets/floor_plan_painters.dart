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

/// The automatic map from AR walk mode: a 1-meter grid, the floor area ARCore
/// detected, and the route you walked.
class ArPlanPainter extends CustomPainter {
  ArPlanPainter({
    required this.widthMeters,
    required this.depthMeters,
    required this.path,
    required this.floors,
  });

  final double widthMeters;
  final double depthMeters;

  /// Normalized x0, y0, x1, y1, ...
  final List<double> path;
  final List<List<double>> floors;

  Path _polyline(List<double> pts, Size size, {bool close = false}) {
    final p = Path();
    for (var i = 0; i + 1 < pts.length; i += 2) {
      final o = Offset(pts[i] * size.width, pts[i + 1] * size.height);
      if (i == 0) {
        p.moveTo(o.dx, o.dy);
      } else {
        p.lineTo(o.dx, o.dy);
      }
    }
    if (close) p.close();
    return p;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF0C141D));

    // 1-meter grid lines; every 5 m brighter.
    final minor = Paint()
      ..color = AppTheme.accent.withValues(alpha: 0.07)
      ..strokeWidth = 1;
    final major = Paint()
      ..color = AppTheme.accent.withValues(alpha: 0.2)
      ..strokeWidth = 1;
    for (var m = 1; m < widthMeters; m++) {
      final x = m / widthMeters * size.width;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), m % 5 == 0 ? major : minor);
    }
    for (var m = 1; m < depthMeters; m++) {
      final y = m / depthMeters * size.height;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), m % 5 == 0 ? major : minor);
    }

    // Detected floor.
    for (final floor in floors) {
      if (floor.length < 6) continue;
      final p = _polyline(floor, size, close: true);
      canvas.drawPath(p, Paint()..color = AppTheme.accent.withValues(alpha: 0.10));
      canvas.drawPath(
        p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = AppTheme.accent.withValues(alpha: 0.35),
      );
    }

    // Walked route + start marker.
    if (path.length >= 4) {
      canvas.drawPath(
        _polyline(path, size),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..color = Colors.white.withValues(alpha: 0.45),
      );
    }
    if (path.length >= 2) {
      final start = Offset(path[0] * size.width, path[1] * size.height);
      canvas.drawCircle(start, 7, Paint()..color = AppTheme.accent2);
      canvas.drawCircle(start, 3, Paint()..color = Colors.white);
    }

    // Scale bar: "1 m".
    final oneMeter = size.width / widthMeters;
    final y = size.height - 14;
    final barPaint = Paint()
      ..color = Colors.white70
      ..strokeWidth = 2;
    canvas.drawLine(Offset(12, y), Offset(12 + oneMeter, y), barPaint);
    canvas.drawLine(Offset(12, y - 4), Offset(12, y + 4), barPaint);
    canvas.drawLine(Offset(12 + oneMeter, y - 4), Offset(12 + oneMeter, y + 4), barPaint);
    final tp = TextPainter(
      text: const TextSpan(text: '1 m', style: TextStyle(color: Colors.white70, fontSize: 10)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(16 + oneMeter, y - tp.height / 2));
  }

  @override
  bool shouldRepaint(ArPlanPainter old) =>
      old.path != path || old.floors != floors || old.widthMeters != widthMeters;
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
