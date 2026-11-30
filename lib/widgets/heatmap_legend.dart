import 'package:flutter/material.dart';

import '../heatmap/heatmap_colors.dart';
import '../theme/app_theme.dart';

/// The "Weak ▬▬▬▬ Strong" color key shown under the map.
class HeatmapLegend extends StatelessWidget {
  const HeatmapLegend({super.key});

  @override
  Widget build(BuildContext context) {
    const small = TextStyle(color: AppTheme.textMuted, fontSize: 10);
    return Column(
      children: [
        Row(
          children: [
            Text('Weak',
                style: small.copyWith(color: HeatmapColors.colors.first)),
            const SizedBox(width: 8),
            Expanded(
              child: Container(
                height: 8,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  gradient: LinearGradient(
                    colors: HeatmapColors.colors,
                    stops: HeatmapColors.legendStops,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text('Strong',
                style: small.copyWith(color: HeatmapColors.colors.last)),
          ],
        ),
        const SizedBox(height: 3),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 36),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final s in HeatmapColors.dbmStops)
                Text('${s.round()}', style: small),
            ],
          ),
        ),
      ],
    );
  }
}
