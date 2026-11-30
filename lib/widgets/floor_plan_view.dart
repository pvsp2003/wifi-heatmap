import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../analysis/router_locator.dart';
import '../models/survey.dart';
import 'floor_plan_painters.dart';

/// The map: floor plan (image or grid) + heatmap overlay + measured points,
/// stacked on top of each other. Also turns taps into normalized positions.
class FloorPlanView extends StatelessWidget {
  const FloorPlanView({
    super.key,
    required this.survey,
    required this.size,
    this.imageFile,
    this.heatmap,
    this.showHeatmap = true,
    this.showPoints = true,
    this.onTapPosition,
    this.onLongPressPoint,
    this.pulse,
    this.router,
    this.showRouter = true,
  });

  /// Estimated router position (null = not enough data).
  final RouterEstimate? router;
  final bool showRouter;

  final Survey survey;

  /// The exact on-screen size (already matching the plan's aspect ratio).
  final Size size;
  final File? imageFile;
  final ui.Image? heatmap;
  final bool showHeatmap;
  final bool showPoints;

  /// Called with a position from (0,0) top-left to (1,1) bottom-right.
  final ValueChanged<Offset>? onTapPosition;

  /// Called with the index of a point the user long-pressed.
  final ValueChanged<int>? onLongPressPoint;

  /// Drives the "ping" animation on the newest point.
  final Animation<double>? pulse;

  /// Finds the point closest to [pos] (in pixels), within 28 px.
  int? _pointAt(Offset pos) {
    int? best;
    var bestDist = 28.0;
    for (var i = 0; i < survey.points.length; i++) {
      final p = survey.points[i];
      final d = (Offset(p.x * size.width, p.y * size.height) - pos).distance;
      if (d < bestDist) {
        bestDist = d;
        best = i;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final image = imageFile;
    final heat = heatmap;
    final tap = onTapPosition;
    final longPress = onLongPressPoint;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: tap == null
          ? null
          : (details) => tap(Offset(
                (details.localPosition.dx / size.width).clamp(0.0, 1.0).toDouble(),
                (details.localPosition.dy / size.height).clamp(0.0, 1.0).toDouble(),
              )),
      onLongPressStart: longPress == null
          ? null
          : (details) {
              final index = _pointAt(details.localPosition);
              if (index != null) longPress(index);
            },
      child: SizedBox.fromSize(
        size: size,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 1. Background: the floor plan.
              if (survey.type == FloorPlanType.image && image != null)
                Image.file(image, fit: BoxFit.fill, gaplessPlayback: true)
              else if (survey.type == FloorPlanType.image)
                const ColoredBox(color: Color(0xFF141414))
              else if (survey.type == FloorPlanType.ar)
                CustomPaint(
                  painter: ArPlanPainter(
                    widthMeters: survey.widthMeters ?? 10,
                    depthMeters: survey.depthMeters ?? 10,
                    path: survey.arPath,
                    floors: survey.arFloors,
                    walls: survey.arWalls,
                  ),
                )
              else
                CustomPaint(
                  painter: GridPainter(
                      columns: survey.gridColumns, rows: survey.gridRows),
                ),

              // 2. The semi-transparent heatmap (fades in/out when toggled).
              if (heat != null)
                AnimatedOpacity(
                  opacity: showHeatmap ? 1 : 0,
                  duration: const Duration(milliseconds: 400),
                  curve: Curves.easeOut,
                  child: CustomPaint(painter: HeatmapImagePainter(heat)),
                ),

              // 3. The measured points.
              AnimatedOpacity(
                opacity: showPoints ? 1 : 0,
                duration: const Duration(milliseconds: 300),
                child: CustomPaint(
                  painter: SamplePointsPainter(
                    points: survey.points,
                    pulse: pulse,
                    pulseIndex:
                        survey.points.isEmpty ? null : survey.points.length - 1,
                  ),
                ),
              ),

              // 4. Estimated router position.
              if (router != null)
                IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: showRouter ? 1 : 0,
                    duration: const Duration(milliseconds: 300),
                    child: CustomPaint(
                      painter: RouterMarkerPainter(
                        x: router!.x,
                        y: router!.y,
                        lowConfidence: router!.confidence == EstimateConfidence.low,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
