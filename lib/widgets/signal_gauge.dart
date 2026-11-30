import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../heatmap/heatmap_colors.dart';
import '../theme/app_theme.dart';
import '../utils/signal_utils.dart';

/// The big round gauge on the home screen — styled like a measuring
/// instrument: a thin track, tick marks with dBm labels, and one solid arc in
/// the color of the current signal.
class SignalGauge extends StatelessWidget {
  const SignalGauge({super.key, required this.rssi, this.size = 260});

  /// Current signal in dBm, or null when not connected.
  final int? rssi;
  final double size;

  @override
  Widget build(BuildContext context) {
    final r = rssi;
    final quality = r == null ? 0 : SignalUtils.rssiToQuality(r);
    final color = r == null ? AppTheme.textMuted : HeatmapColors.forRssi(r.toDouble());

    return SizedBox(
      width: size,
      height: size,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: quality / 100),
        duration: const Duration(milliseconds: 800),
        curve: Curves.easeOutCubic,
        builder: (context, fraction, _) => CustomPaint(
          painter: _GaugePainter(fraction: fraction, color: color),
          child: Center(child: _center(r, quality)),
        ),
      ),
    );
  }

  Widget _center(int? r, int quality) {
    final big = TextStyle(
      fontSize: size * 0.24,
      fontWeight: FontWeight.w300,
      color: AppTheme.textPrimary,
      height: 1,
      letterSpacing: -1,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (r == null)
          Text('—', style: big)
        else
          // Counts smoothly from the old value to the new one.
          TweenAnimationBuilder<double>(
            tween: Tween(begin: r.toDouble(), end: r.toDouble()),
            duration: const Duration(milliseconds: 600),
            builder: (context, v, _) => Text('${v.round()}', style: big),
          ),
        const SizedBox(height: 4),
        const Text('dBm', style: TextStyle(color: AppTheme.textMuted, fontSize: 14)),
        const SizedBox(height: 14),
        Text(
          r == null ? 'No signal' : '${SignalUtils.label(r)} · $quality%',
          style: const TextStyle(
            color: AppTheme.textPrimary,
            fontWeight: FontWeight.w500,
            fontSize: 14,
          ),
        ),
      ],
    );
  }
}

class _GaugePainter extends CustomPainter {
  _GaugePainter({required this.fraction, required this.color});

  final double fraction; // 0..1 how full the arc is
  final Color color;

  // The arc starts bottom-left (135°) and sweeps 270° clockwise.
  static const _start = math.pi * 0.75;
  static const _sweep = math.pi * 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final stroke = size.width * 0.035;
    final radius = size.width / 2 - size.width * 0.12;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // Track
    canvas.drawArc(
      rect, _start, _sweep, false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = AppTheme.gridline,
    );

    // Value arc
    if (fraction > 0.001) {
      canvas.drawArc(
        rect, _start, _sweep * fraction, false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = color,
      );
    }

    // Ticks every 10 dBm (-100 … -50) with labels, plus minor ticks.
    final tick = Paint()..color = AppTheme.textMuted;
    for (var i = 0; i <= 25; i++) {
      final major = i % 5 == 0;
      final a = _start + _sweep * i / 25;
      final dir = Offset(math.cos(a), math.sin(a));
      final inner = radius + stroke * 0.9;
      final outer = inner + (major ? size.width * 0.03 : size.width * 0.015);
      tick.strokeWidth = major ? 1.5 : 1;
      canvas.drawLine(center + dir * inner, center + dir * outer, tick);

      if (major) {
        final tp = TextPainter(
          text: TextSpan(
            text: '${-100 + i * 2}',
            style: const TextStyle(color: AppTheme.textMuted, fontSize: 10),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final labelPos = center + dir * (outer + size.width * 0.035);
        tp.paint(canvas, labelPos - Offset(tp.width / 2, tp.height / 2));
      }
    }

    // Needle-style end marker
    if (fraction > 0.001) {
      final end = _start + _sweep * fraction;
      final dir = Offset(math.cos(end), math.sin(end));
      canvas.drawLine(
        center + dir * (radius - stroke * 1.2),
        center + dir * (radius + stroke * 1.2),
        Paint()
          ..strokeWidth = 2
          ..color = AppTheme.textPrimary,
      );
    }
  }

  @override
  bool shouldRepaint(_GaugePainter old) => old.fraction != fraction || old.color != color;
}
