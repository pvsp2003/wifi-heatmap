import 'dart:math' as math;

/// Small helpers that turn raw Wi-Fi numbers into human-friendly values.
///
/// RSSI ("Received Signal Strength Indicator") is measured in dBm and is
/// always negative. Closer to 0 = stronger:
///   -30 dBm  amazing (right next to the router)
///   -50 dBm  excellent
///   -67 dBm  good (fine for video calls)
///   -75 dBm  fair
///   -85 dBm  weak
///   -90 dBm  basically a dead zone
class SignalUtils {
  SignalUtils._(); // no instances — just static helpers

  /// RSSI that we treat as "100 %".
  static const int bestRssi = -50;

  /// RSSI that we treat as "0 %".
  static const int worstRssi = -100;

  /// Converts dBm to a 0–100 % quality score (linear between worst & best).
  static int rssiToQuality(int rssi) {
    final percent = ((rssi - worstRssi) * 100 / (bestRssi - worstRssi)).round();
    return math.max(0, math.min(100, percent));
  }

  /// A one-word description of the signal.
  static String label(int? rssi) {
    if (rssi == null) return 'No signal';
    if (rssi >= -55) return 'Excellent';
    if (rssi >= -67) return 'Good';
    if (rssi >= -75) return 'Fair';
    if (rssi >= -85) return 'Weak';
    return 'Dead zone';
  }

  /// Converts a frequency in MHz to a Wi-Fi channel number.
  static int? frequencyToChannel(int? mhz) {
    if (mhz == null || mhz <= 0) return null;
    if (mhz == 2484) return 14; // special Japanese channel
    if (mhz >= 2412 && mhz < 2484) return (mhz - 2407) ~/ 5; // 2.4 GHz
    if (mhz >= 5160 && mhz <= 5885) return (mhz - 5000) ~/ 5; // 5 GHz
    if (mhz >= 5955 && mhz <= 7115) return (mhz - 5950) ~/ 5; // 6 GHz
    return null;
  }

  /// "2.4 GHz", "5 GHz" or "6 GHz".
  static String band(int? mhz) {
    if (mhz == null || mhz <= 0) return '--';
    if (mhz < 3000) return '2.4 GHz';
    if (mhz < 5925) return '5 GHz';
    return '6 GHz';
  }
}
