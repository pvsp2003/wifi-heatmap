import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';

import '../models/sample_point.dart';
import '../models/survey.dart';

/// Thrown when AR walk mode can't run (no ARCore, camera denied, ...).
class ArSurveyException implements Exception {
  const ArSurveyException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Opens the native AR camera screen (android/.../ArSurveyActivity.kt) and
/// converts what it recorded into a normal [Survey].
///
/// ARCore gives positions in meters around wherever you started. We find the
/// bounding box of everything recorded, add a little margin, and convert all
/// positions to 0..1 coordinates — the same format image/grid surveys use, so
/// the existing heatmap code works unchanged.
class ArService {
  ArService._();

  static const _channel = MethodChannel('wifi_heatmap/wifi');

  /// Extra space around the walked area (meters).
  static const double _marginMeters = 0.75;

  /// The map is never smaller than this on either side (meters).
  static const double _minSizeMeters = 2.0;

  /// Opens AR mode. Returns null if the user cancelled.
  static Future<Survey?> startSurvey({required String name}) async {
    Map<dynamic, dynamic>? reply;
    try {
      reply = await _channel.invokeMethod<Map<dynamic, dynamic>>('startArSurvey');
    } on MissingPluginException {
      throw const ArSurveyException('AR walk mode only works on Android phones.');
    } on PlatformException catch (e) {
      throw ArSurveyException(e.message ?? 'Could not start AR mode.');
    }
    if (reply == null) return null;

    final error = reply['error'] as String?;
    if (error != null) throw ArSurveyException(error);

    final json = reply['json'] as String?;
    if (reply['ok'] != true || json == null) return null; // cancelled

    return surveyFromArJson(
      Map<String, dynamic>.from(jsonDecode(json) as Map),
      name: name,
    );
  }

  /// Converts the JSON from ArSurveyActivity into a Survey.
  static Survey surveyFromArJson(Map<String, dynamic> data, {required String name}) {
    List<double> doubles(Object? list) =>
        [for (final n in (list as List?) ?? const []) (n as num).toDouble()];

    final samples = [
      for (final s in (data['samples'] as List?) ?? const [])
        Map<String, dynamic>.from(s as Map)
    ];
    final path = doubles(data['path']);
    final floors = [for (final f in (data['floors'] as List?) ?? const []) doubles(f)];
    final walls = [
      for (final w in (data['walls'] as List?) ?? const [])
        if ((w as List).length == 4) doubles(w)
    ];

    // 1. Bounding box of everything (x = left/right, z = forward/back).
    var minX = double.infinity, maxX = -double.infinity;
    var minZ = double.infinity, maxZ = -double.infinity;
    void include(double x, double z) {
      minX = math.min(minX, x);
      maxX = math.max(maxX, x);
      minZ = math.min(minZ, z);
      maxZ = math.max(maxZ, z);
    }

    for (final s in samples) {
      include((s['x'] as num).toDouble(), (s['z'] as num).toDouble());
    }
    for (var i = 0; i + 1 < path.length; i += 2) {
      include(path[i], path[i + 1]);
    }
    for (final poly in [...floors, ...walls]) {
      for (var i = 0; i + 1 < poly.length; i += 2) {
        include(poly[i], poly[i + 1]);
      }
    }
    if (minX == double.infinity) {
      throw const ArSurveyException('No positions were recorded.');
    }

    // 2. Add a margin and enforce a minimum size.
    minX -= _marginMeters;
    maxX += _marginMeters;
    minZ -= _marginMeters;
    maxZ += _marginMeters;
    var width = maxX - minX;
    var depth = maxZ - minZ;
    if (width < _minSizeMeters) {
      minX -= (_minSizeMeters - width) / 2;
      width = _minSizeMeters;
    }
    if (depth < _minSizeMeters) {
      minZ -= (_minSizeMeters - depth) / 2;
      depth = _minSizeMeters;
    }

    // 3. Convert meters → 0..1.
    double nx(double x) => (x - minX) / width;
    double nz(double z) => (z - minZ) / depth;
    List<double> normalizePairs(List<double> pairs) => [
          for (var i = 0; i + 1 < pairs.length; i += 2) ...[
            nx(pairs[i]),
            nz(pairs[i + 1]),
          ]
        ];

    final points = [
      for (final s in samples)
        SamplePoint(
          x: nx((s['x'] as num).toDouble()),
          y: nz((s['z'] as num).toDouble()),
          rssi: (s['rssi'] as num).toInt(),
          ssid: s['ssid'] as String?,
          height: (s['h'] as num?)?.toDouble(),
          time: DateTime.fromMillisecondsSinceEpoch((s['t'] as num).toInt()),
        )
    ];

    final now = DateTime.now();
    return Survey(
      id: now.millisecondsSinceEpoch.toString(),
      name: name,
      type: FloorPlanType.ar,
      aspectRatio: width / depth,
      widthMeters: width,
      depthMeters: depth,
      arPath: normalizePairs(path),
      arFloors: [for (final f in floors) normalizePairs(f)],
      arWalls: [for (final w in walls) normalizePairs(w)],
      points: points,
      // Samples are dense (every 0.5 m), so a tighter spread looks best.
      settings: const HeatmapSettings(spread: 0.3),
      createdAt: now,
      updatedAt: now,
    );
  }
}
