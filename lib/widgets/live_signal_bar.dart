import 'package:flutter/material.dart';

import '../heatmap/heatmap_colors.dart';
import '../models/wifi_reading.dart';
import '../services/wifi_service.dart';
import '../theme/app_theme.dart';
import '../utils/signal_utils.dart';
import 'animations.dart';
import 'glass_card.dart';
import 'quality_bar.dart';

/// A compact live readout used on the survey screen while walking around.
class LiveSignalBar extends StatelessWidget {
  const LiveSignalBar({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<WifiReading>(
      stream: WifiService.instance.readings,
      initialData: WifiService.instance.latest,
      builder: (context, snapshot) {
        final r = snapshot.data;
        final rssi = (r != null && r.connected) ? r.rssi : null;
        final quality = rssi == null ? 0 : SignalUtils.rssiToQuality(rssi);
        final color =
            rssi == null ? AppTheme.textMuted : HeatmapColors.forRssi(rssi.toDouble());
        final channel = r?.channel;
        final subtitle = rssi == null
            ? 'Not connected to Wi-Fi'
            : '${r?.ssid ?? 'Hidden network'}${channel != null ? '  ·  ch $channel' : ''}';

        return GlassCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              PulsingDot(color: color, active: rssi != null, size: 9),
              const SizedBox(width: 8),
              SizedBox(
                width: 84,
                child: Text(
                  rssi == null ? '-- dBm' : '$rssi dBm',
                  style: TextStyle(
                      color: AppTheme.textPrimary, fontWeight: FontWeight.w600, fontSize: 17),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                    const SizedBox(height: 6),
                    QualityBar(fraction: quality / 100, color: color, height: 7),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text('$quality%', style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
          ),
        );
      },
    );
  }
}
