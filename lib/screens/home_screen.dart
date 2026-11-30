import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/survey.dart';
import '../models/wifi_reading.dart';
import '../services/ar_service.dart';
import '../services/permission_service.dart';
import '../services/storage_service.dart';
import '../services/wifi_service.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/animations.dart';
import '../widgets/dialogs.dart';
import '../widgets/signal_details_card.dart';
import '../widgets/signal_gauge.dart';
import '../widgets/status_banner.dart';
import 'saved_surveys_screen.dart';
import 'survey_screen.dart';

/// Where the floor plan for a new survey comes from.
enum _FloorPlanSource { ar, gallery, camera, grid }

/// The first screen: big live gauge + network details + start buttons.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

// WidgetsBindingObserver lets us notice when the user comes back from the
// Settings app, so we can re-check the permission.
class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  WifiPermissionState? _permission;
  bool _askedThisSession = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkPermission(autoPrompt: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkPermission();
  }

  // ---------------------------------------------------------------------------
  // Permissions
  // ---------------------------------------------------------------------------

  Future<void> _checkPermission({bool autoPrompt = false}) async {
    final status = await PermissionService.check();
    if (!mounted) return;
    setState(() => _permission = status);

    // On first launch, explain *why* before showing Android's popup.
    if (autoPrompt && status == WifiPermissionState.denied && !_askedThisSession) {
      _askedThisSession = true;
      final ok = await showConfirmDialog(
        context,
        icon: Icons.location_on_outlined,
        title: 'Allow location access',
        message: 'Android treats Wi-Fi details (network name, signal strength) as '
            'location information, so it requires location permission to read them.\n\n'
            'WiFi Heatmap never records or sends your GPS position.',
        confirmLabel: 'Continue',
        cancelLabel: 'Not now',
      );
      if (ok) await _requestPermission();
    }
  }

  Future<void> _requestPermission() async {
    final status = await PermissionService.request();
    if (mounted) setState(() => _permission = status);
  }

  // ---------------------------------------------------------------------------
  // Navigation
  // ---------------------------------------------------------------------------

  void _openSaved() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const SavedSurveysScreen()),
    );
  }

  Future<void> _startNewSurvey() async {
    final source = await showModalBottomSheet<_FloorPlanSource>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppTheme.surface,
      builder: (_) => const _NewSurveySheet(),
    );
    if (source == null || !mounted) return;

    final name = defaultSurveyName(DateTime.now());
    Survey? survey;
    try {
      switch (source) {
        case _FloorPlanSource.ar:
          // Opens the camera screen; returns when the user taps Finish.
          survey = await ArService.startSurvey(name: name);
          if (survey == null) return; // cancelled
        case _FloorPlanSource.gallery:
        case _FloorPlanSource.camera:
          final picked = await ImagePicker().pickImage(
            source: source == _FloorPlanSource.gallery
                ? ImageSource.gallery
                : ImageSource.camera,
            // Shrink huge photos — saves memory and storage.
            maxWidth: 2048,
            maxHeight: 2048,
            imageQuality: 90,
          );
          if (picked == null) return; // user cancelled
          survey = await StorageService.createImageSurvey(
              sourcePath: picked.path, name: name);
        case _FloorPlanSource.grid:
          final size = await showGridSizeDialog(context);
          if (size == null) return;
          survey = Survey.grid(name: name, columns: size.columns, rows: size.rows);
      }
    } on ArSurveyException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
      return;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not load the floor plan: $e')),
        );
      }
      return;
    }

    final created = survey;
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => SurveyScreen(survey: created, isNew: true)),
    );
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: DecoratedBox(
        decoration: AppTheme.backgroundDecoration,
        child: SafeArea(
          // Rebuilds every time a new Wi-Fi reading arrives (~1 per second).
          child: StreamBuilder<WifiReading>(
            stream: WifiService.instance.readings,
            initialData: WifiService.instance.latest,
            builder: (context, snapshot) {
              final reading = snapshot.data;
              final rssi =
                  (reading != null && reading.connected) ? reading.rssi : null;

              return ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                children: [
                  FadeSlideIn(child: _Header(onOpenSaved: _openSaved)),
                  const SizedBox(height: 16),
                  StatusBanner(
                    permission: _permission,
                    reading: reading,
                    onGrant: _requestPermission,
                    onOpenSettings: PermissionService.openSettings,
                  ),
                  FadeSlideIn(
                    delay: const Duration(milliseconds: 100),
                    child: Center(child: SignalGauge(rssi: rssi, size: 270)),
                  ),
                  const SizedBox(height: 16),
                  FadeSlideIn(
                    delay: const Duration(milliseconds: 200),
                    child: SignalDetailsCard(reading: reading),
                  ),
                  const SizedBox(height: 24),
                  FadeSlideIn(
                    delay: const Duration(milliseconds: 300),
                    child: FilledButton.icon(
                      onPressed: _startNewSurvey,
                      icon: const Icon(Icons.add_location_alt_outlined),
                      label: const Text('New heatmap survey'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                        textStyle: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FadeSlideIn(
                    delay: const Duration(milliseconds: 380),
                    child: OutlinedButton.icon(
                      onPressed: _openSaved,
                      icon: const Icon(Icons.folder_open_outlined),
                      label: const Text('Saved heatmaps'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                        side: BorderSide(
                            color: AppTheme.accent.withValues(alpha: 0.4)),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16)),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onOpenSaved});

  final VoidCallback onOpenSaved;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: const LinearGradient(
              colors: [AppTheme.accent, AppTheme.accent2],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [
              BoxShadow(color: AppTheme.accent.withValues(alpha: 0.4), blurRadius: 16),
            ],
          ),
          child: const Icon(Icons.wifi_tethering, color: Colors.black),
        ),
        const SizedBox(width: 12),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('WiFi Heatmap',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              Text('Live signal & coverage mapper',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5)),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Saved heatmaps',
          onPressed: onOpenSaved,
          icon: const Icon(Icons.history),
        ),
      ],
    );
  }
}

/// Bottom sheet: pick how to create the floor plan.
class _NewSurveySheet extends StatelessWidget {
  const _NewSurveySheet();

  @override
  Widget build(BuildContext context) {
    Widget option(_FloorPlanSource value, IconData icon, String title, String subtitle,
        {bool recommended = false}) {
      return ListTile(
        trailing: recommended
            ? Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.accent.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text('NEW',
                    style: TextStyle(
                        color: AppTheme.accent, fontSize: 11, fontWeight: FontWeight.w700)),
              )
            : null,
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: AppTheme.accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: AppTheme.accent),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle, style: const TextStyle(color: AppTheme.textMuted)),
        onTap: () => Navigator.pop(context, value),
      );
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Choose a floor plan',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ),
            option(_FloorPlanSource.ar, Icons.view_in_ar,
                'Walk with camera (AR)', 'No map needed: it tracks you and maps as you walk',
                recommended: true),
            option(_FloorPlanSource.gallery, Icons.photo_library_outlined,
                'Upload floor plan image', 'Pick a picture or sketch of your space'),
            option(_FloorPlanSource.camera, Icons.photo_camera_outlined,
                'Photograph a floor plan', 'Snap a paper plan or a drawing'),
            option(_FloorPlanSource.grid, Icons.grid_4x4,
                'Blank grid', 'No plan? Walk around a simple grid'),
          ],
        ),
      ),
    );
  }
}
