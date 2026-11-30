import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../heatmap/heatmap_renderer.dart';
import '../models/sample_point.dart';
import '../analysis/router_locator.dart';
import '../models/survey.dart';
import '../services/export_service.dart';
import '../services/storage_service.dart';
import '../services/wifi_service.dart';
import '../theme/app_theme.dart';
import '../widgets/dialogs.dart';
import '../widgets/floor_plan_view.dart';
import '../widgets/heatmap_legend.dart';
import '../widgets/live_signal_bar.dart';
import 'report_screen.dart';
import 'survey_3d_screen.dart';

/// The main mapping screen.
///
/// HOW TO USE: walk to a spot, wait a couple of seconds for the reading to
/// settle, then tap where you are on the map. Repeat around the space.
class SurveyScreen extends StatefulWidget {
  const SurveyScreen({super.key, required this.survey, this.isNew = false});

  final Survey survey;

  /// true if just created (not yet saved to disk).
  final bool isNew;

  @override
  State<SurveyScreen> createState() => _SurveyScreenState();
}

class _SurveyScreenState extends State<SurveyScreen>
    with SingleTickerProviderStateMixin {
  /// Attached to the RepaintBoundary around the map — used for export.
  final _exportKey = GlobalKey();

  /// Drives the "ping" ring when a point is recorded.
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  File? _imageFile;
  ui.Image? _heatmap;
  int _renderGeneration = 0;
  bool _showHeatmap = true;
  bool _showPoints = true;
  bool _busy = false;
  late bool _everSaved = !widget.isNew;

  /// Where the router probably is (recomputed when points change).
  RouterEstimate? _router;

  Survey get _survey => widget.survey;

  @override
  void initState() {
    super.initState();
    _loadImage();
    _renderHeatmap();
    _updateRouter();
    // An AR walk arrives already full of points — save it straight away so
    // nothing is lost even if the app is closed right after.
    if (widget.isNew && _survey.points.isNotEmpty) _save();
  }

  int _routerGeneration = 0;

  /// Re-estimates the router position in the background.
  Future<void> _updateRouter() async {
    final generation = ++_routerGeneration;
    final estimate = await RouterLocator.locateAsync(_survey);
    if (!mounted || generation != _routerGeneration) return;
    setState(() => _router = estimate);
  }

  @override
  void dispose() {
    // A brand-new survey that was never saved: clean up its copied image.
    final image = _survey.imageFileName;
    if (!_everSaved && image != null) StorageService.deleteFloorPlan(image);
    _pulse.dispose();
    _heatmap?.dispose();
    super.dispose();
  }

  Future<void> _loadImage() async {
    final name = _survey.imageFileName;
    if (_survey.type != FloorPlanType.image || name == null) return;
    final file = await StorageService.floorPlanFile(name);
    if (await file.exists() && mounted) setState(() => _imageFile = file);
  }

  // ---------------------------------------------------------------------------
  // Heatmap + saving
  // ---------------------------------------------------------------------------

  /// Re-draws the heatmap image. If several renders overlap (e.g. while
  /// dragging a slider), only the newest result is kept.
  Future<void> _renderHeatmap() async {
    final generation = ++_renderGeneration;
    final image = await HeatmapRenderer.render(
      points: List.of(_survey.points),
      aspectRatio: _survey.aspectRatio,
      settings: _survey.settings,
    );
    if (!mounted || generation != _renderGeneration) {
      image?.dispose();
      return;
    }
    final old = _heatmap;
    setState(() => _heatmap = image);
    // Free the old image's memory after the next frame is drawn.
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  Future<void> _save({bool showMessage = false}) async {
    // Don't litter the saved list with empty brand-new surveys.
    if (!showMessage && !_everSaved && _survey.points.isEmpty) return;
    _survey.updatedAt = DateTime.now();
    try {
      await StorageService.saveSurvey(_survey);
      _everSaved = true;
      if (showMessage) _snack('Saved "${_survey.name}"');
    } catch (e) {
      _snack('Could not save: $e');
    }
  }

  /// Call after any change to the points: redraw + auto-save.
  void _changed() {
    _renderHeatmap();
    _updateRouter();
    _save();
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  void _recordAt(Offset position) {
    final reading = WifiService.instance.latest;
    final rssi = WifiService.instance.smoothedRssi;
    if (reading == null || !reading.connected || rssi == null) {
      _snack('Not connected to Wi-Fi — connect to a network first.');
      return;
    }

    // Warn if the phone hopped to a different network mid-survey.
    final firstSsid = _survey.points.isEmpty ? null : _survey.points.first.ssid;
    if (firstSsid != null && reading.ssid != null && firstSsid != reading.ssid) {
      _snack('Heads up: now on "${reading.ssid}", earlier points were "$firstSsid".');
    }

    HapticFeedback.lightImpact();
    setState(() {
      _survey.points.add(SamplePoint(
        x: position.dx,
        y: position.dy,
        rssi: rssi,
        ssid: reading.ssid,
        time: DateTime.now(),
      ));
    });
    _pulse.forward(from: 0);
    _changed();
  }

  void _undo() {
    if (_survey.points.isEmpty) return;
    setState(() => _survey.points.removeLast());
    _changed();
  }

  Future<void> _deletePoint(int index) async {
    final p = _survey.points[index];
    final ok = await showConfirmDialog(
      context,
      title: 'Delete this point?',
      message: 'Measured ${p.rssi} dBm. It will be removed from the heatmap.',
      confirmLabel: 'Delete',
      destructive: true,
      icon: Icons.delete_outline,
    );
    if (!ok || !mounted) return;
    setState(() => _survey.points.removeAt(index));
    _changed();
  }

  Future<void> _clearAll() async {
    final ok = await showConfirmDialog(
      context,
      title: 'Clear all points?',
      message: 'This removes all ${_survey.points.length} measurements.',
      confirmLabel: 'Clear',
      destructive: true,
      icon: Icons.layers_clear_outlined,
    );
    if (!ok || !mounted) return;
    setState(() => _survey.points.clear());
    _changed();
  }

  Future<void> _rename() async {
    final name = await showTextInputDialog(context,
        title: 'Rename survey', initialValue: _survey.name, hint: 'e.g. Upstairs');
    if (name == null || !mounted) return;
    setState(() => _survey.name = name);
    _save();
  }

  Future<void> _export() async {
    if (_survey.points.isEmpty) {
      _snack('Record some points first.');
      return;
    }
    setState(() => _busy = true);
    try {
      await ExportService.shareHeatmap(boundaryKey: _exportKey, survey: _survey);
    } catch (e) {
      _snack('Export failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openReport() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ReportScreen(survey: _survey)),
    );
  }

  void _open3D() {
    Navigator.of(context).push(
      MaterialPageRoute(
          builder: (_) => Survey3DScreen(survey: _survey, router: _router)),
    );
  }

  void _openSettings() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppTheme.surface,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final s = _survey.settings;
          void update(HeatmapSettings next) {
            setSheetState(() {});
            setState(() => _survey.settings = next);
            _renderHeatmap();
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Heatmap settings',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  _SliderRow(
                    label: 'Opacity',
                    valueText: '${(s.opacity * 100).round()}%',
                    value: s.opacity,
                    min: 0.2,
                    max: 0.9,
                    onChanged: (v) => update(s.copyWith(opacity: v)),
                  ),
                  _SliderRow(
                    label: 'Coverage radius',
                    valueText: s.spread >= HeatmapSettings.maxSpread
                        ? 'Fill plan'
                        : '${(s.spread * 100).round()}%',
                    value: s.spread,
                    min: 0.1,
                    max: HeatmapSettings.maxSpread,
                    onChanged: (v) => update(s.copyWith(spread: v)),
                  ),
                  _SliderRow(
                    label: 'Sharpness',
                    valueText: s.power.toStringAsFixed(1),
                    value: s.power,
                    min: 1,
                    max: 4,
                    onChanged: (v) => update(s.copyWith(power: v)),
                  ),
                  const Text(
                    'Coverage radius: how far color spreads from each measured point. '
                    'Sharpness: the IDW power — higher keeps each point\'s color local, '
                    'lower blends points together more smoothly.',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(_save);
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  /// The largest size with the plan's aspect ratio that fits in [box].
  Size _fit(Size box, double aspect) {
    if (box.width / box.height > aspect) {
      return Size(box.height * aspect, box.height);
    }
    return Size(box.width, box.width / aspect);
  }

  @override
  Widget build(BuildContext context) {
    final count = _survey.points.length;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        titleSpacing: 0,
        title: InkWell(
          onTap: _rename,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_survey.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                Text('$count sample${count == 1 ? '' : 's'} · tap name to rename',
                    style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
              ],
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Save',
            icon: const Icon(Icons.save_outlined),
            onPressed: () => _save(showMessage: true),
          ),
          IconButton(
            tooltip: 'Export image',
            icon: const Icon(Icons.ios_share),
            onPressed: count == 0 || _busy ? null : _export,
          ),
          PopupMenuButton<String>(
            color: AppTheme.surfaceHigh,
            onSelected: (v) {
              if (v == 'rename') _rename();
              if (v == 'clear') _clearAll();
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'rename', child: Text('Rename')),
              PopupMenuItem(
                  value: 'clear', enabled: count > 0, child: const Text('Clear all points')),
            ],
          ),
        ],
        bottom: _busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: LiveSignalBar(),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Stack(
                  children: [
                    LayoutBuilder(builder: (context, constraints) {
                      final size = _fit(constraints.biggest, _survey.aspectRatio);
                      // Pinch to zoom / drag to pan for big houses.
                      return InteractiveViewer(
                        minScale: 1,
                        maxScale: 5,
                        child: Center(
                          child: RepaintBoundary(
                            key: _exportKey,
                            child: FloorPlanView(
                              survey: _survey,
                              size: size,
                              imageFile: _imageFile,
                              heatmap: _heatmap,
                              showHeatmap: _showHeatmap,
                              showPoints: _showPoints,
                              router: _router,
                              showRouter: _showPoints,
                              pulse: _pulse,
                              onTapPosition: _recordAt,
                              onLongPressPoint: _deletePoint,
                            ),
                          ),
                        ),
                      );
                    }),
                    // Hint chip, shown until a few points exist.
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 8,
                      child: IgnorePointer(
                        child: AnimatedOpacity(
                          opacity: count < 3 ? 1 : 0,
                          duration: const Duration(milliseconds: 400),
                          child: Center(child: _HintChip(count: count)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                children: [
                  const HeatmapLegend(),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      for (final button in [
                      _ToolButton(
                        icon: Icons.blur_on,
                        label: 'Heatmap',
                        active: _showHeatmap,
                        onTap: () => setState(() => _showHeatmap = !_showHeatmap),
                      ),
                      _ToolButton(
                        icon: Icons.scatter_plot_outlined,
                        label: 'Points',
                        active: _showPoints,
                        onTap: () => setState(() => _showPoints = !_showPoints),
                      ),
                      _ToolButton(
                        icon: Icons.undo,
                        label: 'Undo',
                        onTap: count == 0 ? null : _undo,
                      ),
                      _ToolButton(
                        icon: Icons.tune,
                        label: 'Tune',
                        onTap: _openSettings,
                      ),
                      _ToolButton(
                        icon: Icons.view_in_ar,
                        label: '3D',
                        onTap: count == 0 ? null : _open3D,
                      ),
                      _ToolButton(
                        icon: Icons.assessment_outlined,
                        label: 'Report',
                        onTap: count == 0 ? null : _openReport,
                      ),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: button,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HintChip extends StatelessWidget {
  const _HintChip({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final text = count == 0
        ? 'Stand still ~3 s, then tap where you are'
        : 'Nice! Add ${3 - count} more to see the heatmap take shape';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surfaceHigh.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.accent.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.touch_app_outlined, size: 16, color: AppTheme.accent),
          const SizedBox(width: 6),
          Text(text, style: const TextStyle(fontSize: 12.5)),
        ],
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final color = active ? AppTheme.accent : Colors.white;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: enabled ? 1 : 0.35,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: active ? AppTheme.accent.withValues(alpha: 0.14) : Colors.transparent,
            border: Border.all(
              color: active
                  ? AppTheme.accent.withValues(alpha: 0.5)
                  : Colors.white.withValues(alpha: 0.08),
            ),
          ),
          child: Column(
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(height: 4),
              Text(label, style: TextStyle(fontSize: 11, color: color)),
            ],
          ),
        ),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            const Spacer(),
            Text(valueText, style: const TextStyle(color: AppTheme.accent)),
          ],
        ),
        Slider(
          value: value.clamp(min, max).toDouble(),
          min: min,
          max: max,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
