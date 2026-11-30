import 'dart:async';

import 'package:flutter/services.dart';

import '../models/wifi_reading.dart';

/// Polls the Android side once per second for the current Wi-Fi signal and
/// broadcasts each reading on [readings].
///
/// There is one shared instance: `WifiService.instance`. Any widget can
/// listen with a StreamBuilder to get live updates.
class WifiService {
  WifiService._();
  static final WifiService instance = WifiService._();

  /// Must match CHANNEL in MainActivity.kt.
  static const _channel = MethodChannel('wifi_heatmap/wifi');

  /// How often to ask Android for a fresh reading.
  static const pollInterval = Duration(seconds: 1);

  /// How many recent readings to average when recording a sample.
  /// Wi-Fi signal jumps around a bit, so averaging makes points more stable.
  static const _smoothingWindow = 3;

  final _controller = StreamController<WifiReading>.broadcast();
  final List<int> _recentRssi = [];
  Timer? _timer;

  /// The most recent reading (null until the first poll finishes).
  WifiReading? latest;

  /// Live stream of readings.
  Stream<WifiReading> get readings => _controller.stream;

  /// Average of the last few RSSI values, or null if not connected.
  int? get smoothedRssi {
    if (_recentRssi.isEmpty) return null;
    final sum = _recentRssi.reduce((a, b) => a + b);
    return (sum / _recentRssi.length).round();
  }

  /// Start polling (safe to call more than once).
  void start() {
    if (_timer != null) return;
    _poll();
    _timer = Timer.periodic(pollInterval, (_) => _poll());
  }

  /// Pause polling, e.g. when the app goes to the background (saves battery).
  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// Ask Android for a single reading right now.
  Future<WifiReading> readOnce() async {
    try {
      final map = await _channel.invokeMethod<Map<dynamic, dynamic>>('getWifiInfo');
      return WifiReading.fromMap(map ?? const {});
    } on MissingPluginException {
      // Happens if the app runs on a platform without our Kotlin code.
      return WifiReading.unavailable();
    } on PlatformException {
      return WifiReading.unavailable();
    }
  }

  Future<void> _poll() async {
    final reading = await readOnce();
    latest = reading;

    final rssi = reading.rssi;
    if (reading.connected && rssi != null) {
      _recentRssi.add(rssi);
      if (_recentRssi.length > _smoothingWindow) _recentRssi.removeAt(0);
    } else {
      _recentRssi.clear();
    }

    if (!_controller.isClosed) _controller.add(reading);
  }
}
