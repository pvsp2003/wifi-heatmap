import 'sample_point.dart';

/// What the map background is.
enum FloorPlanType {
  /// A picture the user picked (photo / drawing of their floor plan).
  image,

  /// A plain blank grid to walk around.
  grid,

  /// Built automatically by AR walk mode (camera tracking): the map is the
  /// floor ARCore detected plus the route you walked, in real meters.
  ar,
}

/// Tunable knobs for how the heatmap is drawn.
class HeatmapSettings {
  const HeatmapSettings({
    this.opacity = 0.6,
    this.spread = 0.45,
    this.power = 2.0,
  });

  /// How see-through the colors are (0 = invisible, 1 = solid).
  final double opacity;

  /// How far color spreads from measured points, as a fraction of the plan's
  /// longer side. At [maxSpread] the whole plan is filled.
  final double spread;

  /// IDW "power". Higher = each point influences only its close neighborhood
  /// (sharper blobs). Lower = smoother, more blended map.
  final double power;

  static const double maxSpread = 1.5;

  HeatmapSettings copyWith({double? opacity, double? spread, double? power}) =>
      HeatmapSettings(
        opacity: opacity ?? this.opacity,
        spread: spread ?? this.spread,
        power: power ?? this.power,
      );

  Map<String, dynamic> toJson() =>
      {'opacity': opacity, 'spread': spread, 'power': power};

  factory HeatmapSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const HeatmapSettings();
    return HeatmapSettings(
      opacity: (json['opacity'] as num?)?.toDouble() ?? 0.6,
      spread: (json['spread'] as num?)?.toDouble() ?? 0.45,
      power: (json['power'] as num?)?.toDouble() ?? 2.0,
    );
  }
}

/// A full heatmap project: the floor plan + all the measured points.
/// This is exactly what gets saved to disk as JSON.
class Survey {
  Survey({
    required this.id,
    required this.name,
    required this.type,
    required this.aspectRatio,
    required this.createdAt,
    required this.updatedAt,
    this.imageFileName,
    this.gridColumns = 10,
    this.gridRows = 10,
    List<SamplePoint>? points,
    this.settings = const HeatmapSettings(),
    this.widthMeters,
    this.depthMeters,
    this.arPath = const [],
    this.arFloors = const [],
    this.arWalls = const [],
  }) : points = points ?? [];

  /// Creates a new survey that uses a blank grid.
  factory Survey.grid({
    required String name,
    required int columns,
    required int rows,
  }) {
    final now = DateTime.now();
    return Survey(
      id: now.millisecondsSinceEpoch.toString(),
      name: name,
      type: FloorPlanType.grid,
      gridColumns: columns,
      gridRows: rows,
      aspectRatio: columns / rows,
      createdAt: now,
      updatedAt: now,
    );
  }

  final String id;
  String name;
  final FloorPlanType type;

  /// File name (inside the app's floorplans folder) of the picture, if any.
  final String? imageFileName;
  final int gridColumns;
  final int gridRows;

  /// Width ÷ height of the floor plan. Keeps points in the right place.
  final double aspectRatio;
  final List<SamplePoint> points;
  HeatmapSettings settings;
  final DateTime createdAt;
  DateTime updatedAt;

  // ---- AR walk mode only ----

  /// Real size of the mapped area in meters (null for image/grid plans).
  final double? widthMeters;
  final double? depthMeters;

  /// The route walked, as normalized x0, y0, x1, y1, ... (0..1).
  final List<double> arPath;

  /// Floor outlines ARCore detected, each as normalized x0, y0, x1, y1, ...
  final List<List<double>> arFloors;

  /// Walls ARCore detected, each a normalized segment [x0, y0, x1, y1].
  final List<List<double>> arWalls;

  /// Height used to draw walls in 3D (meters).
  static const double wallHeightMeters = 2.5;

  /// Average signal over all points, or null if there are none.
  double? get averageRssi => points.isEmpty
      ? null
      : points.map((p) => p.rssi).reduce((a, b) => a + b) / points.length;

  Map<String, dynamic> toJson() => {
        'version': 1,
        'id': id,
        'name': name,
        'type': type.name,
        'imageFileName': imageFileName,
        'gridColumns': gridColumns,
        'gridRows': gridRows,
        'aspectRatio': aspectRatio,
        'points': points.map((p) => p.toJson()).toList(),
        'settings': settings.toJson(),
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        if (widthMeters != null) 'widthMeters': widthMeters,
        if (depthMeters != null) 'depthMeters': depthMeters,
        if (arPath.isNotEmpty) 'arPath': arPath,
        if (arFloors.isNotEmpty) 'arFloors': arFloors,
        if (arWalls.isNotEmpty) 'arWalls': arWalls,
      };

  static List<double> _doubles(Object? list) =>
      [for (final n in (list as List?) ?? const []) (n as num).toDouble()];

  factory Survey.fromJson(Map<String, dynamic> json) => Survey(
        widthMeters: (json['widthMeters'] as num?)?.toDouble(),
        depthMeters: (json['depthMeters'] as num?)?.toDouble(),
        arPath: _doubles(json['arPath']),
        arFloors: [
          for (final f in (json['arFloors'] as List?) ?? const []) _doubles(f)
        ],
        arWalls: [
          for (final w in (json['arWalls'] as List?) ?? const []) _doubles(w)
        ],
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Untitled',
        type: FloorPlanType.values.byName(json['type'] as String? ?? 'grid'),
        imageFileName: json['imageFileName'] as String?,
        gridColumns: (json['gridColumns'] as num?)?.toInt() ?? 10,
        gridRows: (json['gridRows'] as num?)?.toInt() ?? 10,
        aspectRatio: (json['aspectRatio'] as num?)?.toDouble() ?? 1.0,
        points: ((json['points'] as List?) ?? [])
            .map((e) => SamplePoint.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        settings: HeatmapSettings.fromJson(
            (json['settings'] as Map?)?.cast<String, dynamic>()),
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
            DateTime.now(),
        updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
            DateTime.now(),
      );
}
