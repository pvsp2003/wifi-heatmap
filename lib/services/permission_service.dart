import 'package:permission_handler/permission_handler.dart';

/// The three situations the UI needs to handle.
enum WifiPermissionState {
  /// All good.
  granted,

  /// Not granted yet — we can ask.
  denied,

  /// User chose "Don't ask again" — only the Settings app can fix it.
  permanentlyDenied,
}

/// Wraps the permission_handler package.
///
/// Why location? Since Android 8.1, apps can't see the Wi-Fi network name
/// (and on some phones the signal) without location permission, because
/// nearby Wi-Fi networks can be used to work out where you are.
class PermissionService {
  PermissionService._();

  static WifiPermissionState _map(PermissionStatus s) {
    if (s.isGranted || s.isLimited) return WifiPermissionState.granted;
    if (s.isPermanentlyDenied || s.isRestricted) {
      return WifiPermissionState.permanentlyDenied;
    }
    return WifiPermissionState.denied;
  }

  /// Check without showing any popup.
  static Future<WifiPermissionState> check() async =>
      _map(await Permission.locationWhenInUse.status);

  /// Show Android's permission popup.
  static Future<WifiPermissionState> request() async =>
      _map(await Permission.locationWhenInUse.request());

  /// Open this app's page in Android Settings.
  static Future<bool> openSettings() => openAppSettings();
}
