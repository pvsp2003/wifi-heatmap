import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../heatmap/heatmap_colors.dart';
import '../heatmap/idw_interpolator.dart';
import '../models/survey.dart';
import '../theme/app_theme.dart';
import '../utils/signal_utils.dart';
import '../widgets/heatmap_legend.dart';

/// A rotatable 3D view of a survey:
///   • the floor is colored with the interpolated heatmap
///   • every measurement is a glowing pillar — taller = stronger signal
///   • AR surveys also show the detected floor outline and walked route
///
/// Drag to rotate, pinch to zoom. It slowly spins on its own until touched.
///
/// No 3D engine is used: each 3D point is projected onto the screen with a
/// little perspective math (see [_Camera3D.project]) and drawn with Canvas.
class Survey3DScreen extends StatefulWidget {
  const Survey3DScreen({super.key, required this.survey});

  final Survey survey;

  @override
  State<Survey3DScreen> createState() => _Survey3DScreenState();
}

class _Survey3DScreenState extends State<Survey3DScreen>
    with SingleTickerProviderStateMixin {
  double _yaw = -0.7; // rotation around the vertical axis (radians)
  double _pitch = 0.8; // how far we look down (radians)
  double _zoom = 1.0;
  double _zoomAtGestureStart = 1.0;
  bool _autoSpin = true;
  late final Ticker _ticker;
  late final List<_FloorCell> _cells = _buildFloorCells(widget.survey);

  @override
  void initState() {
    super.initState();
    // Called every frame; used for the gentle auto-spin.
    _ticker = createTicker((_) {
      if (_autoSpin) setState(() => _yaw += 0.004);
    })
      ..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.survey;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        title: Text('3D · ${s.name}', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: _autoSpin ? 'Stop spinning' : 'Auto-spin',
            icon: Icon(_autoSpin ? Icons.pause_circle_outline : Icons.threesixty),
            onPressed: () => setState(() => _autoSpin = !_autoSpin),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: GestureDetector(
              onScaleStart: (_) {
                _autoSpin = false;
                _zoomAtGestureStart = _zoom;
              },
              onScaleUpdate: (d) => setState(() {
                _yaw += d.focalPointDelta.dx * 0.01;
                _pitch = (_pitch + d.focalPointDelta.dy * 0.008).clamp(0.15, 1.45).toDouble();
                _zoom = (_zoomAtGestureStart * d.scale).clamp(0.5, 3.0).toDouble();
              }),
              child: CustomPaint(
                size: Size.infinite,
                painter: _ScenePainter(
                  survey: s,
                  cells: _cells,
                  yaw: _yaw,
                  pitch: _pitch,
                  zoom: _zoom,
                ),
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: HeatmapLegend(),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Text(
              'Drag to rotate · pinch to zoom · taller pillar = stronger signal',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Scene data
// -----------------------------------------------------------------------------

/// Size of the scene in meters (or "virtual meters" for image/grid plans).
({double w, double d}) _worldSize(Survey s) {
  final w = s.widthMeters;
  final d = s.depthMeters;
  if (w != null && d != null) return (w: w, d: d);
  const base = 10.0;
  return s.aspectRatio >= 1
      ? (w: base, d: base / s.aspectRatio)
      : (w: base * s.aspectRatio, d: base);
}

/// One colored square of the heatmap on the floor.
class _FloorCell {
  const _FloorCell(this.x0, this.y0, this.x1, this.y1, this.color);
  final double x0, y0, x1, y1; // normalized 0..1 corners
  final Color color;
}

/// Pre-computes the floor heatmap (a coarse grid) once — not every frame.
List<_FloorCell> _buildFloorCells(Survey s) {
  if (s.points.isEmpty) return const [];
  final idw = IdwInterpolator(
    [for (final p in s.points) IdwSample(p.x, p.y, p.rssi.toDouble())],
    aspectRatio: s.aspectRatio,
    power: s.settings.power,
  );
  const n = 26; // cells along the longer side
  final cols = s.aspectRatio >= 1 ? n : math.max(1, (n * s.aspectRatio).round());
  final rows = s.aspectRatio >= 1 ? math.max(1, (n / s.aspectRatio).round()) : n;
  final spread = s.settings.spread;
  final cells = <_FloorCell>[];
  for (var j = 0; j < rows; j++) {
    for (var i = 0; i < cols; i++) {
      final r = idw.evaluate((i + 0.5) / cols, (j + 0.5) / rows);
      // Same fade-out-far-from-data rule as the 2D heatmap.
      final t = ((r.nearestDistance - spread * 0.55) / (spread * 0.45))
          .clamp(0.0, 1.0)
          .toDouble();
      final fade = spread >= HeatmapSettings.maxSpread ? 1.0 : 1.0 - t * t * (3 - 2 * t);
      if (fade < 0.02) continue;
      cells.add(_FloorCell(
        i / cols,
        j / rows,
        (i + 1) / cols,
        (j + 1) / rows,
        HeatmapColors.forRssi(r.value).withValues(alpha: 0.75 * fade),
      ));
    }
  }
  return cells;
}

// -----------------------------------------------------------------------------
// Camera + painter
// -----------------------------------------------------------------------------

/// A projected point: where it lands on screen and how far away it is.
class _Projected {
  const _Projected(this.offset, this.depth);
  final Offset offset;
  final double depth;
}

/// Turns 3D world points (x = right, y = up, z = forward) into screen points.
class _Camera3D {
  _Camera3D({
    required Size size,
    required this.yaw,
    required this.pitch,
    required double sceneSize,
    required double zoom,
  })  : center = Offset(size.width / 2, size.height * 0.55),
        focal = size.shortestSide * 1.15,
        distance = sceneSize * 1.5 / zoom;

  final Offset center;
  final double focal;
  final double distance;
  final double yaw;
  final double pitch;

  _Projected project(double x, double y, double z) {
    // 1. Spin around the vertical axis.
    final cy = math.cos(yaw), sy = math.sin(yaw);
    final x1 = x * cy - z * sy;
    final z1 = x * sy + z * cy;
    // 2. Tilt so we look down at the floor.
    final cp = math.cos(pitch), sp = math.sin(pitch);
    final y2 = y * cp + z1 * sp;
    final z2 = -y * sp + z1 * cp;
    // 3. Perspective: things further away get smaller.
    final depth = math.max(0.1, z2 + distance);
    return _Projected(
      center + Offset(x1 * focal / depth, -y2 * focal / depth),
      depth,
    );
  }
}

class _ScenePainter extends CustomPainter {
  _ScenePainter({
    required this.survey,
    required this.cells,
    required this.yaw,
    required this.pitch,
    required this.zoom,
  });

  final Survey survey;
  final List<_FloorCell> cells;
  final double yaw, pitch, zoom;

  @override
  void paint(Canvas canvas, Size size) {
    final world = _worldSize(survey);
    final w = world.w, d = world.d;
    final cam = _Camera3D(
      size: size,
      yaw: yaw,
      pitch: pitch,
      sceneSize: math.max(w, d),
      zoom: zoom,
    );

    // Normalized (0..1) floor position → projected screen point.
    _Projected floor(double nx, double ny, [double height = 0]) =>
        cam.project(nx * w - w / 2, height, ny * d - d / 2);

    Path polygon(List<_Projected> pts) {
      final p = Path()..moveTo(pts.first.offset.dx, pts.first.offset.dy);
      for (final q in pts.skip(1)) {
        p.lineTo(q.offset.dx, q.offset.dy);
      }
      return p..close();
    }

    // 1. Floor base + outline.
    final corners = [floor(0, 0), floor(1, 0), floor(1, 1), floor(0, 1)];
    canvas.drawPath(polygon(corners), Paint()..color = const Color(0xFF0E1822));
    canvas.drawPath(
      polygon(corners),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = AppTheme.accent.withValues(alpha: 0.4),
    );

    // 2. Heatmap on the floor.
    final cellPaint = Paint()..isAntiAlias = false;
    for (final c in cells) {
      cellPaint.color = c.color;
      canvas.drawPath(
        polygon([
          floor(c.x0, c.y0),
          floor(c.x1, c.y0),
          floor(c.x1, c.y1),
          floor(c.x0, c.y1),
        ]),
        cellPaint,
      );
    }

    // 3. AR extras: detected floor outline + walked route.
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.white.withValues(alpha: 0.25);
    for (final f in survey.arFloors) {
      if (f.length < 6) continue;
      canvas.drawPath(
        polygon([for (var i = 0; i + 1 < f.length; i += 2) floor(f[i], f[i + 1])]),
        outline,
      );
    }
    final route = survey.arPath;
    if (route.length >= 4) {
      final p = Path();
      for (var i = 0; i + 1 < route.length; i += 2) {
        final o = floor(route[i], route[i + 1], 0.01).offset;
        if (i == 0) {
          p.moveTo(o.dx, o.dy);
        } else {
          p.lineTo(o.dx, o.dy);
        }
      }
      canvas.drawPath(
        p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Colors.white.withValues(alpha: 0.5),
      );
    }

    // 4. Signal pillars, drawn far → near so near ones overlap correctly.
    final maxBar = 0.3 * math.max(w, d);
    final pillars = [
      for (final p in survey.points)
        (
          base: floor(p.x, p.y),
          top: floor(p.x, p.y, 0.05 + maxBar * SignalUtils.rssiToQuality(p.rssi) / 100),
          color: HeatmapColors.forRssi(p.rssi.toDouble()),
          rssi: p.rssi,
        )
    ]..sort((a, b) => b.base.depth.compareTo(a.base.depth));

    final showLabels = pillars.length <= 40;
    for (final p in pillars) {
      final thickness = (0.12 * cam.focal / p.base.depth).clamp(2.0, 14.0).toDouble();
      // Glow
      canvas.drawLine(
        p.base.offset,
        p.top.offset,
        Paint()
          ..strokeWidth = thickness * 2.2
          ..strokeCap = StrokeCap.round
          ..color = p.color.withValues(alpha: 0.18)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, thickness),
      );
      // Pillar with a fade from dark (bottom) to bright (top).
      canvas.drawLine(
        p.base.offset,
        p.top.offset,
        Paint()
          ..strokeWidth = thickness
          ..strokeCap = StrokeCap.round
          ..shader = LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [p.color.withValues(alpha: 0.35), p.color],
          ).createShader(Rect.fromPoints(p.base.offset, p.top.offset)),
      );
      canvas.drawCircle(p.top.offset, thickness * 0.7, Paint()..color = Colors.white);
      canvas.drawCircle(p.top.offset, thickness * 0.45, Paint()..color = p.color);

      if (showLabels) {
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
        tp.paint(canvas, p.top.offset - Offset(tp.width / 2, thickness + tp.height + 2));
      }
    }
  }

  @override
  bool shouldRepaint(_ScenePainter old) =>
      old.yaw != yaw || old.pitch != pitch || old.zoom != zoom || old.survey != survey;
}
