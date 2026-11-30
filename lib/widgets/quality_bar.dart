import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A thin horizontal bar that smoothly animates to [fraction] (0..1).
class QualityBar extends StatelessWidget {
  const QualityBar({
    super.key,
    required this.fraction,
    required this.color,
    this.height = 6,
  });

  final double fraction;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(height / 2);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: fraction.clamp(0.0, 1.0).toDouble()),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) => LayoutBuilder(
        builder: (context, constraints) => Stack(
          children: [
            Container(
              height: height,
              decoration: BoxDecoration(color: AppTheme.gridline, borderRadius: radius),
            ),
            Container(
              width: constraints.maxWidth * value,
              height: height,
              decoration: BoxDecoration(color: color, borderRadius: radius),
            ),
          ],
        ),
      ),
    );
  }
}
