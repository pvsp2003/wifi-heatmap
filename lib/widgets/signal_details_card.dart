import 'package:flutter/material.dart';

import '../heatmap/heatmap_colors.dart';
import '../models/wifi_reading.dart';
import '../theme/app_theme.dart';
import '../utils/signal_utils.dart';
import 'animations.dart';
import 'glass_card.dart';
import 'quality_bar.dart';

/// Full live readout: network name, quality bar, channel, band, etc.
class SignalDetailsCard extends StatelessWidget {
  const SignalDetailsCard({super.key, required this.reading});

  final WifiReading? reading;

  /// What to show as the network name in every situation.
  String _networkText(WifiReading? r) {
    if (r == null) return 'Checking…';
    if (!r.available) return 'Wi-Fi info unavailable';
    if (!r.wifiEnabled) return 'Wi-Fi is off';
    if (!r.connected) return 'Not connected';
    return r.ssid ?? 'Hidden (allow location)';
  }

  @override
  Widget build(BuildContext context) {
    final r = reading;
    final rssi = (r != null && r.connected) ? r.rssi : null;
    final quality = rssi == null ? 0 : SignalUtils.rssiToQuality(rssi);
    final color =
        rssi == null ? AppTheme.textMuted : HeatmapColors.forRssi(rssi.toDouble());
    final network = _networkText(r);
    final freq = r?.frequency;
    final link = r?.linkSpeed;
    final connected = rssi != null;

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              PulsingDot(color: color, active: connected),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('NETWORK', style: AppTheme.labelStyle),
                    const SizedBox(height: 2),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      child: Text(
                        network,
                        key: ValueKey(network),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              const Text('SIGNAL QUALITY', style: AppTheme.labelStyle),
              const Spacer(),
              Text(
                connected ? '$quality%  ·  $rssi dBm' : '--',
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          QualityBar(fraction: quality / 100, color: color),
          const SizedBox(height: 18),
          Row(
            children: [
              _InfoTile('CHANNEL', connected ? (r?.channel?.toString() ?? '--') : '--'),
              _InfoTile('BAND', connected ? (r?.band ?? '--') : '--'),
              _InfoTile('FREQ', connected && freq != null ? '$freq MHz' : '--'),
              _InfoTile('LINK', connected && link != null ? '$link Mbps' : '--'),
            ],
          ),
        ],
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTheme.labelStyle),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 14,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
