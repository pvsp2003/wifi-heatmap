import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../analysis/router_locator.dart';
import '../heatmap/heatmap_colors.dart';
import '../heatmap/idw_interpolator.dart';
import '../models/survey.dart';
import '../theme/app_theme.dart';
import '../utils/signal_utils.dart';
import '../widgets/heatmap_legend.dart';

/// A rotatable 3D view of a survey:
///   • the floor is colored with the interpolated heatmap
///   • walls detected in AR mode stand up around it (a 3D room model)
///   • every measurement is a pillar — taller = stronger signal
///   • the estimated router position is an orange pole
///
/// Drag to rotate, pinch to zoom. It slowly spins on its own until touched.
///
/// No 3D engine is used: each 3D point is projected onto the screen with a
/// little perspective math (see [_Camera3D.project]) and drawn with Canvas,
/// far things first so near things cover them ("painter's algorithm").
class Survey3DScreen extends StatefulWidget {
  const Survey3DScreen({super.key, required this.survey, this.router});

  final Survey survey;
  final RouterEstimate? router;

  @override
  State<Survey3DScreen> createState() => _Survey3DScreenState();
}

class _Survey3DScreenState extends State<Survey3DScreen>
    with SingleTickerProviderStateMixin {
  double _yaw = -0.7; // rotation around the vertical axis (radians)
  double _pitch = 0.75; // how far we look down (radians)
  double _zoom = 1.0;
  double _zoomAtGestureStart = 1.0;
  bool _autoSpin = true;
  bool _showWalls = true;
  late final Ticker _ticker;

  /// Floor heatmap squares — computed in the background, empty until ready.
  List<_FloorCell> _cells = const [];

  @override
  void initState() {
    super.initState();
    final survey = widget.survey;
    Isolate.run(() => _buildFloorCells(survey)).then((cells) {
      if (mounted) setState(() => _cells = cells);
    });
    // Called every frame; used for the gentle auto-spin.
    _ticker = createTicker((_) {
      if (_autoSpin) setState(() => _yaw += 0.003);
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
    final hasWalls = s.arWalls.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        title: Text('3D · ${s.name}', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (hasWalls)
            IconButton(
              tooltip: _showWalls ? 'Hide walls' : 'Show walls',
              icon: Icon(_showWalls ? Icons.fence : Icons.fence_outlined),
              onPressed: () => setState(() => _showWalls = !_showWalls),
            ),
          IconButton(
            tooltip: _autoSpin ? 'Stop spinning' : 'Auto-spin',
            icon: Icon(_autoSpin ? Icons.pause : Icons.threesixty),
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
                  router: widget.router,
                  showWalls: _showWalls,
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
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Text(
              'Drag to rotate · pinch to zoom · taller pillar = stronger signal'
              '${widget.router != null ? ' · orange pole = estimated router' : ''}',
              style: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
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
        HeatmapColors.forRssi(r.value).withValues(alpha: 0.8 * fade),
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
  })  : center = Offset(size.width / 2, size.height * 0.58),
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

/// Something upright to draw (wall, pillar, router), with its distance so we
/// can sort far → near.
class _Drawable {
  const _Drawable(this.depth, this.draw);
  final double depth;
  final void Function(Canvas canvas) draw;
}

class _ScenePainter extends CustomPainter {
  _ScenePainter({
    required this.survey,
    required this.cells,
    required this.router,
    required this.showWalls,
    required this.yaw,
    required this.pitch,
    required this.zoom,
  });

  final Survey survey;
  final List<_FloorCell> cells;
  final RouterEstimate? router;
  final bool showWalls;
  final double yaw, pitch, zoom;

  Path _polygon(List<_Projected> pts) {
    final p = Path()..moveTo(pts.first.offset.dx, pts.first.offset.dy);
    for (final q in pts.skip(1)) {
      p.lineTo(q.offset.dx, q.offset.dy);
    }
    return p..close();
  }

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
    _Projected at(double nx, double ny, [double height = 0]) =>
        cam.project(nx * w - w / 2, height, ny * d - d / 2);

    // ---- Flat things on the floor (drawn first) ----

    final corners = [at(0, 0), at(1, 0), at(1, 1), at(0, 1)];
    canvas.drawPath(_polygon(corners), Paint()..color = const Color(0xFF141414));
    canvas.drawPath(
      _polygon(corners),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = AppTheme.gridline,
    );

    final cellPaint = Paint()..isAntiAlias = false;
    for (final c in cells) {
      cellPaint.color = c.color;
      canvas.drawPath(
        _polygon([at(c.x0, c.y0), at(c.x1, c.y0), at(c.x1, c.y1), at(c.x0, c.y1)]),
        cellPaint,
      );
    }

    final route = survey.arPath;
    if (route.length >= 4) {
      final p = Path();
      for (var i = 0; i + 1 < route.length; i += 2) {
        final o = at(route[i], route[i + 1], 0.01).offset;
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
          ..strokeWidth = 1.2
          ..color = Colors.white.withValues(alpha: 0.4),
      );
    }

    // ---- Upright things, sorted far → near ----

    final items = <_Drawable>[];
    final hasWalls = showWalls && survey.arWalls.isNotEmpty;
    final wallH = Survey.wallHeightMeters;
    // Keep pillars shorter than walls so the room reads correctly.
    final maxBar = hasWalls ? wallH * 0.8 : 0.3 * math.max(w, d);

    // Walls: translucent panels with a solid top edge.
    if (hasWalls) {
      for (final wall in survey.arWalls) {
        if (wall.length != 4) continue;
        final b0 = at(wall[0], wall[1]), b1 = at(wall[2], wall[3]);
        final t0 = at(wall[0], wall[1], wallH), t1 = at(wall[2], wall[3], wallH);
        final depth = (b0.depth + b1.depth + t0.depth + t1.depth) / 4;
        items.add(_Drawable(depth, (canvas) {
          final panel = _polygon([b0, b1, t1, t0]);
          canvas.drawPath(panel, Paint()..color = const Color(0xFFD9D9D9).withValues(alpha: 0.16));
          canvas.drawPath(
            panel,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1
              ..color = const Color(0xFFD9D9D9).withValues(alpha: 0.5),
          );
          canvas.drawLine(
            t0.offset,
            t1.offset,
            Paint()
              ..strokeWidth = 2
              ..color = const Color(0xFFEFEFEF),
          );
        }));
      }
    }

    // Signal pillars.
    final showLabels = survey.points.length <= 40;
    for (final p in survey.points) {
      final base = at(p.x, p.y);
      final top = at(p.x, p.y, 0.05 + maxBar * SignalUtils.rssiToQuality(p.rssi) / 100);
      final color = HeatmapColors.forRssi(p.rssi.toDouble());
      final rssi = p.rssi;
      items.add(_Drawable(base.depth, (canvas) {
        final thickness = (0.1 * cam.focal / base.depth).clamp(2.0, 12.0).toDouble();
        canvas.drawLine(
          base.offset,
          top.offset,
          Paint()
            ..strokeWidth = thickness
            ..color = color,
        );
        if (showLabels) {
          final tp = TextPainter(
            text: TextSpan(
              text: '$rssi',
              style: const TextStyle(
                color: AppTheme.textPrimary,
                fontSize: 10,
                shadows: [Shadow(color: Colors.black, blurRadius: 2)],
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(canvas, top.offset - Offset(tp.width / 2, tp.height + 3));
        }
      }));
    }

    // Router pole.
    final r = router;
    if (r != null) {
      final base = at(r.x, r.y);
      final top = at(r.x, r.y, hasWalls ? wallH * 0.9 : maxBar * 1.1);
      items.add(_Drawable(base.depth, (canvas) {
        final paint = Paint()
          ..strokeWidth = 2
          ..color = AppTheme.accent2;
        canvas.drawLine(base.offset, top.offset, paint);
        canvas.drawCircle(base.offset, 4, paint);
        canvas.drawCircle(top.offset, 9, Paint()..color = const Color(0xFF0B0B0B));
        canvas.drawCircle(top.offset, 7, Paint()..color = AppTheme.accent2);
      }));
    }

    items.sort((a, b) => b.depth.compareTo(a.depth));
    for (final item in items) {
      item.draw(canvas);
    }
  }

  @override
  bool shouldRepaint(_ScenePainter old) =>
      old.yaw != yaw ||
      old.pitch != pitch ||
      old.zoom != zoom ||
      old.showWalls != showWalls ||
      old.cells != cells ||
      old.survey != survey;
}
