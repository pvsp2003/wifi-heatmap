// =============================================================================
// WiFi Heatmap — entry point.
//
// Flutter starts here: main() runs the app widget, which sets up the theme
// and shows HomeScreen. Start reading the code in this order:
//   1. lib/screens/home_screen.dart    (live gauge)
//   2. lib/services/wifi_service.dart  (how the signal is read)
//   3. lib/screens/survey_screen.dart  (tap-to-record + heatmap)
//   4. lib/heatmap/                    (the IDW math & drawing)
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/home_screen.dart';
import 'services/wifi_service.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Make the status bar blend into our dark background.
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: AppTheme.background,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  runApp(const WifiHeatmapApp());
}

class WifiHeatmapApp extends StatefulWidget {
  const WifiHeatmapApp({super.key});

  @override
  State<WifiHeatmapApp> createState() => _WifiHeatmapAppState();
}

/// Starts the Wi-Fi poller, and pauses it while the app is in the background
/// to save battery.
class _WifiHeatmapAppState extends State<WifiHeatmapApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WifiService.instance.start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    WifiService.instance.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      WifiService.instance.start();
    } else if (state == AppLifecycleState.paused) {
      WifiService.instance.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'WiFi Heatmap',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      home: const HomeScreen(),
    );
  }
}
