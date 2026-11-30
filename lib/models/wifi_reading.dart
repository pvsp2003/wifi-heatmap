import '../utils/signal_utils.dart';

/// One snapshot of the phone's Wi-Fi connection, taken at [time].
///
/// This is filled from the map that MainActivity.kt sends over the
/// MethodChannel. Most fields are nullable because Android hides them when
/// Wi-Fi is off, disconnected, or the location permission is missing.
class WifiReading {
  const WifiReading({
    required this.available,
    required this.wifiEnabled,
    required this.connected,
    required this.locationEnabled,
    required this.time,
    this.rssi,
    this.ssid,
    this.bssid,
    this.frequency,
    this.linkSpeed,
  });

  /// false when running somewhere without our Android code (e.g. desktop).
  final bool available;
  final bool wifiEnabled;
  final bool connected;
  final bool locationEnabled;
  final DateTime time;

  /// Signal strength in dBm, e.g. -58.
  final int? rssi;

  /// Network name. null if hidden by Android (permission / location off).
  final String? ssid;
  final String? bssid;

  /// Frequency in MHz, e.g. 2437.
  final int? frequency;

  /// Link speed in Mbps.
  final int? linkSpeed;

  /// Used when the platform code isn't there (e.g. running on Windows).
  factory WifiReading.unavailable() => WifiReading(
        available: false,
        wifiEnabled: false,
        connected: false,
        locationEnabled: false,
        time: DateTime.now(),
      );

  /// Builds a reading from the Kotlin map.
  factory WifiReading.fromMap(Map<dynamic, dynamic> map) {
    int? asInt(Object? v) => v is num ? v.toInt() : null;
    return WifiReading(
      available: true,
      wifiEnabled: map['wifiEnabled'] == true,
      connected: map['connected'] == true,
      locationEnabled: map['locationEnabled'] != false,
      rssi: asInt(map['rssi']),
      ssid: map['ssid'] as String?,
      bssid: map['bssid'] as String?,
      frequency: asInt(map['frequency']),
      linkSpeed: asInt(map['linkSpeed']),
      time: DateTime.now(),
    );
  }

  int? get channel => SignalUtils.frequencyToChannel(frequency);
  String get band => SignalUtils.band(frequency);

  /// 0–100 % quality, or 0 when not connected.
  int get quality {
    final r = rssi;
    return (connected && r != null) ? SignalUtils.rssiToQuality(r) : 0;
  }
}
