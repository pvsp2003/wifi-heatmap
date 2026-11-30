import 'package:flutter/material.dart';

/// A glowing horizontal bar that smoothly animates to [fraction] (0..1).
class QualityBar extends StatelessWidget {
  const QualityBar({
    super.key,
    required this.fraction,
    required this.color,
    this.height = 10,
  });

  final double fraction;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(height / 2);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: fraction.clamp(0.0, 1.0).toDouble()),
      duration: const Duration(milliseconds: 700),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) => LayoutBuilder(
        builder: (context, constraints) => Stack(
          children: [
            // Track
            Container(
              height: height,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.07),
                borderRadius: radius,
              ),
            ),
            // Filled part
            Container(
              width: constraints.maxWidth * value,
              height: height,
              decoration: BoxDecoration(
                borderRadius: radius,
                gradient: LinearGradient(
                  colors: [color.withValues(alpha: 0.55), color],
                ),
                boxShadow: [
                  BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 10),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
