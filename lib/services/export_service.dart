import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../heatmap/heatmap_colors.dart';
import '../models/survey.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';

/// Turns the on-screen heatmap into a PNG (with a title and color legend)
/// and opens Android's share sheet (WhatsApp, Drive, Gmail, "Save to files"...).
class ExportService {
  ExportService._();

  /// [boundaryKey] must be attached to a RepaintBoundary that wraps the map.
  static Future<void> shareHeatmap({
    required GlobalKey boundaryKey,
    required Survey survey,
  }) async {
    const pixelRatio = 2.5; // render sharper than the screen
    final boundary =
        boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) throw StateError('Map is not on screen');

    // 1. "Screenshot" just the map widget.
    final mapImage = await boundary.toImage(pixelRatio: pixelRatio);

    // 2. Draw it onto a bigger canvas with a header and legend.
    final pngBytes = await _compose(mapImage, survey, pixelRatio);
    mapImage.dispose();

    // 3. Save to a temp file and share it.
    final dir = await getTemporaryDirectory();
    final safeName = survey.name.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
    final file = File('${dir.path}/wifi_heatmap_$safeName.png');
    await file.writeAsBytes(pngBytes);

    await SharePlus.instance.share(ShareParams(
      files: [XFile(file.path, mimeType: 'image/png')],
      text: 'Wi-Fi heatmap: ${survey.name}',
    ));
  }

  static Future<List<int>> _compose(
      ui.Image map, Survey survey, double pr) async {
    final pad = 20 * pr;
    final header = 64 * pr;
    final footer = 72 * pr;
    final width = map.width + pad * 2;
    final height = header + map.height + footer;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    // Background
    canvas.drawRect(Rect.fromLTWH(0, 0, width, height),
        Paint()..color = AppTheme.background);

    // Title + subtitle
    _text(canvas, survey.name, Offset(pad, pad * 0.9), 20 * pr, Colors.white,
        weight: FontWeight.w700, maxWidth: width - pad * 2);
    _text(
        canvas,
        '${survey.points.length} samples · ${formatDate(survey.updatedAt)}',
        Offset(pad, pad * 0.9 + 27 * pr),
        12 * pr,
        AppTheme.textMuted);

    // The map itself
    canvas.drawImage(map, Offset(pad, header), Paint());

    // Legend: gradient bar + dBm labels
    final barTop = header + map.height + 18 * pr;
    final barRect = Rect.fromLTWH(pad, barTop, width - pad * 2, 10 * pr);
    canvas.drawRRect(
      RRect.fromRectAndRadius(barRect, Radius.circular(5 * pr)),
      Paint()
        ..shader = LinearGradient(
          colors: HeatmapColors.colors,
          stops: HeatmapColors.legendStops,
        ).createShader(barRect),
    );
    for (var i = 0; i < HeatmapColors.dbmStops.length; i++) {
      final x = barRect.left + barRect.width * HeatmapColors.legendStops[i];
      _text(canvas, '${HeatmapColors.dbmStops[i].round()}',
          Offset(x, barRect.bottom + 6 * pr), 10 * pr, AppTheme.textMuted,
          center: true);
    }
    _text(canvas, 'Weak', Offset(pad, barRect.bottom + 22 * pr), 10 * pr,
        HeatmapColors.colors.first);
    _text(canvas, 'Strong (dBm)', Offset(width - pad - 70 * pr, barRect.bottom + 22 * pr),
        10 * pr, HeatmapColors.colors.last);

    final picture = recorder.endRecording();
    final image = await picture.toImage(width.ceil(), height.ceil());
    picture.dispose();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return bytes!.buffer.asUint8List();
  }

  static void _text(Canvas canvas, String text, Offset at, double size, Color color,
      {FontWeight weight = FontWeight.w400, double? maxWidth, bool center = false}) {
    final tp = TextPainter(
      text: TextSpan(
          text: text,
          style: TextStyle(fontSize: size, color: color, fontWeight: weight)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth ?? double.infinity);
    tp.paint(canvas, center ? at - Offset(tp.width / 2, 0) : at);
  }
}
