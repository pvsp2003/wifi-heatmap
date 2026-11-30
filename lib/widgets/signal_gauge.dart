import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../heatmap/heatmap_colors.dart';
import '../theme/app_theme.dart';
import '../utils/signal_utils.dart';

/// The big round speedometer-style gauge on the home screen.
///
/// - The arc fills from red (weak) to blue (strong) as quality rises.
/// - The number in the middle "counts" smoothly to the new dBm value.
/// - A soft glow "breathes" while connected.
class SignalGauge extends StatefulWidget {
  const SignalGauge({super.key, required this.rssi, this.size = 260});

  /// Current signal in dBm, or null when not connected.
  final int? rssi;
  final double size;

  @override
  State<SignalGauge> createState() => _SignalGaugeState();
}

class _SignalGaugeState extends State<SignalGauge>
    with SingleTickerProviderStateMixin {
  // Drives the breathing glow (loops forever).
  late final AnimationController _glow = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _glow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rssi = widget.rssi;
    final quality = rssi == null ? 0 : SignalUtils.rssiToQuality(rssi);
    final color =
        rssi == null ? AppTheme.textMuted : HeatmapColors.forRssi(rssi.toDouble());

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: quality / 100),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (context, fraction, _) => AnimatedBuilder(
          animation: _glow,
          builder: (context, _) => CustomPaint(
            painter: _GaugePainter(
              fraction: fraction,
              glow: rssi == null ? 0 : _glow.value,
              color: color,
            ),
            child: Center(child: _buildCenter(context, rssi, quality, color)),
          ),
        ),
      ),
    );
  }

  Widget _buildCenter(BuildContext context, int? rssi, int quality, Color color) {
    final big = TextStyle(
      fontSize: widget.size * 0.22,
      fontWeight: FontWeight.w700,
      color: Colors.white,
      height: 1,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.wifi, color: AppTheme.textMuted, size: 22),
        const SizedBox(height: 6),
        if (rssi == null)
          Text('--', style: big)
        else
          // Counts smoothly from the old value to the new one.
          TweenAnimationBuilder<double>(
            tween: Tween(begin: rssi.toDouble(), end: rssi.toDouble()),
            duration: const Duration(milliseconds: 700),
            builder: (context, v, _) => Text('${v.round()}', style: big),
          ),
        const Text('dBm', style: TextStyle(color: AppTheme.textMuted, fontSize: 14)),
        const SizedBox(height: 10),
        AnimatedContainer(
          duration: const Duration(milliseconds: 400),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color.withValues(alpha: 0.5)),
          ),
          child: Text(
            rssi == null ? 'No signal' : '${SignalUtils.label(rssi)} · $quality%',
            style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 13),
          ),
        ),
      ],
    );
  }
}

class _GaugePainter extends CustomPainter {
  _GaugePainter({required this.fraction, required this.glow, required this.color});

  final double fraction; // 0..1 how full the arc is
  final double glow; // 0..1 breathing glow amount
  final Color color;

  // The arc starts bottom-left (135°) and sweeps 270° clockwise.
  static const _start = math.pi * 0.75;
  static const _sweep = math.pi * 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final stroke = size.width * 0.065;
    final radius = size.width / 2 - stroke * 1.2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // 1. Tick marks around the outside.
    final tickPaint = Paint()..strokeCap = StrokeCap.round;
    const ticks = 40;
    for (var i = 0; i <= ticks; i++) {
      final a = _start + _sweep * i / ticks;
      final major = i % 5 == 0;
      final lit = i / ticks <= fraction && fraction > 0;
      final outer = radius + stroke * 1.1;
      final inner = outer - (major ? stroke * 0.55 : stroke * 0.3);
      tickPaint
        ..strokeWidth = major ? 2 : 1
        ..color = lit
            ? color.withValues(alpha: major ? 0.9 : 0.55)
            : Colors.white.withValues(alpha: major ? 0.25 : 0.1);
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(center + dir * inner, center + dir * outer, tickPaint);
    }

    // 2. Background track.
    canvas.drawArc(
      rect, _start, _sweep, false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.06),
    );

    if (fraction <= 0.001) return;
    final sweep = _sweep * fraction;

    // 3. Soft glow under the value arc.
    canvas.drawArc(
      rect, _start, sweep, false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke * 1.6
        ..color = color.withValues(alpha: 0.15 + 0.2 * glow)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, stroke * 0.8),
    );

    // 4. The colorful value arc (red → yellow → green → blue).
    final gradient = SweepGradient(
      startAngle: 0,
      endAngle: _sweep,
      colors: HeatmapColors.gaugeColors,
      stops: HeatmapColors.gaugeStops,
      transform: const GradientRotation(_start),
    );
    canvas.drawArc(
      rect, _start, sweep, false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt
        ..shader = gradient.createShader(rect),
    );
    // Rounded start cap in the first color.
    final startPos = center + Offset(math.cos(_start), math.sin(_start)) * radius;
    canvas.drawCircle(startPos, stroke / 2, Paint()..color = HeatmapColors.colors.first);

    // 5. Glowing knob at the end of the arc.
    final endAngle = _start + sweep;
    final knob = center + Offset(math.cos(endAngle), math.sin(endAngle)) * radius;
    canvas.drawCircle(
      knob, stroke * 0.9,
      Paint()
        ..color = color.withValues(alpha: 0.35 + 0.25 * glow)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, stroke * 0.5),
    );
    canvas.drawCircle(knob, stroke * 0.55, Paint()..color = Colors.white);
    canvas.drawCircle(knob, stroke * 0.3, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.fraction != fraction || old.glow != glow || old.color != color;
}
