/// One measurement the user took by tapping the map.
///
/// [x] and [y] are *normalized* coordinates from 0.0 to 1.0
/// (0,0 = top-left of the floor plan, 1,1 = bottom-right). Storing them this
/// way means the points stay in the right place whatever the screen size.
class SamplePoint {
  const SamplePoint({
    required this.x,
    required this.y,
    required this.rssi,
    required this.time,
    this.ssid,
  });

  final double x;
  final double y;

  /// Signal strength at this spot, in dBm.
  final int rssi;

  /// Which network was measured (helps spot accidental network switches).
  final String? ssid;
  final DateTime time;

  Map<String, dynamic> toJson() => {
        'x': x,
        'y': y,
        'rssi': rssi,
        'ssid': ssid,
        'time': time.toIso8601String(),
      };

  factory SamplePoint.fromJson(Map<String, dynamic> json) => SamplePoint(
        x: (json['x'] as num).toDouble(),
        y: (json['y'] as num).toDouble(),
        rssi: (json['rssi'] as num).toInt(),
        ssid: json['ssid'] as String?,
        time: DateTime.tryParse(json['time'] as String? ?? '') ?? DateTime.now(),
      );
}
