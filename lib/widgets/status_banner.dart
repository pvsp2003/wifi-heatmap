import 'package:flutter/material.dart';

import '../models/wifi_reading.dart';
import '../services/permission_service.dart';
import '../theme/app_theme.dart';

/// Shows the single most important problem (if any) with a fix button:
/// missing permission, Wi-Fi off, Location off, not connected...
class StatusBanner extends StatelessWidget {
  const StatusBanner({
    super.key,
    required this.permission,
    required this.reading,
    required this.onGrant,
    required this.onOpenSettings,
  });

  final WifiPermissionState? permission;
  final WifiReading? reading;
  final VoidCallback onGrant;
  final VoidCallback onOpenSettings;

  _BannerInfo? _pick() {
    final r = reading;
    if (permission == WifiPermissionState.denied) {
      return _BannerInfo(
        icon: Icons.location_off_outlined,
        title: 'Location permission needed',
        message: 'Android only shares Wi-Fi details with apps that have location access. '
            'Your GPS position is never recorded.',
        actionLabel: 'Allow',
        onAction: onGrant,
        color: AppTheme.accent,
      );
    }
    if (permission == WifiPermissionState.permanentlyDenied) {
      return _BannerInfo(
        icon: Icons.block,
        title: 'Location permission blocked',
        message: 'Open Settings → Permissions → Location and choose "Allow while using the app".',
        actionLabel: 'Settings',
        onAction: onOpenSettings,
        color: AppTheme.danger,
      );
    }
    if (r == null) return null;
    if (!r.available) {
      return const _BannerInfo(
        icon: Icons.phone_android,
        title: 'Run this on an Android phone',
        message: 'Wi-Fi signal reading only works on a real Android device or emulator.',
        color: AppTheme.textMuted,
      );
    }
    if (!r.wifiEnabled) {
      return const _BannerInfo(
        icon: Icons.wifi_off,
        title: 'Wi-Fi is turned off',
        message: 'Turn on Wi-Fi and connect to the network you want to map.',
        color: Color(0xFFFFB300),
      );
    }
    if (!r.connected) {
      return const _BannerInfo(
        icon: Icons.wifi_find,
        title: 'Not connected',
        message: 'Connect to the Wi-Fi network you want to map.',
        color: Color(0xFFFFB300),
      );
    }
    if (!r.locationEnabled && r.ssid == null) {
      return const _BannerInfo(
        icon: Icons.location_disabled,
        title: 'Location is switched off',
        message: 'Turn on Location in quick settings so Android shows the network name.',
        color: Color(0xFFFFB300),
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final info = _pick();
    return AnimatedSize(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: info == null
            ? const SizedBox(width: double.infinity)
            : _Banner(key: ValueKey(info.title), info: info),
      ),
    );
  }
}

class _BannerInfo {
  const _BannerInfo({
    required this.icon,
    required this.title,
    required this.message,
    required this.color,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final Color color;
  final String? actionLabel;
  final VoidCallback? onAction;
}

class _Banner extends StatelessWidget {
  const _Banner({super.key, required this.info});

  final _BannerInfo info;

  @override
  Widget build(BuildContext context) {
    final label = info.actionLabel;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: info.color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: info.color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(info.icon, color: info.color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(info.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(info.message,
                    style: const TextStyle(color: AppTheme.textMuted, fontSize: 12.5)),
              ],
            ),
          ),
          if (label != null) ...[
            const SizedBox(width: 8),
            FilledButton(onPressed: info.onAction, child: Text(label)),
          ],
        ],
      ),
    );
  }
}
