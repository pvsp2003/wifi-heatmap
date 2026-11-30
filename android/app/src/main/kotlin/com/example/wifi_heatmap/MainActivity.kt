package com.example.wifi_heatmap

import android.content.Context
import android.location.LocationManager
import android.net.wifi.WifiManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * The single Android "screen" that hosts the Flutter app.
 *
 * Flutter (Dart) can't talk to Android's WifiManager directly, so we open a
 * "MethodChannel" — a named pipe between Dart and Kotlin. When Dart calls
 * `getWifiInfo`, the code below reads the Wi-Fi state and sends back a map.
 * See lib/services/wifi_service.dart for the Dart side.
 */
class MainActivity : FlutterActivity() {

    companion object {
        // Must match the channel name used in wifi_service.dart.
        private const val CHANNEL = "wifi_heatmap/wifi"

        // Android reports this RSSI when there is no connection.
        private const val INVALID_RSSI = -127
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getWifiInfo" -> {
                        try {
                            result.success(readWifiInfo())
                        } catch (e: Exception) {
                            result.error("WIFI_ERROR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Reads the currently connected Wi-Fi network.
     *
     * Note: `connectionInfo` is marked deprecated on Android 12+, but it still
     * works and is by far the simplest API for a beginner project. The modern
     * replacement is ConnectivityManager.NetworkCallback.
     */
    @Suppress("DEPRECATION")
    private fun readWifiInfo(): Map<String, Any?> {
        val wifiManager =
            applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        val locationOn = isLocationEnabled()

        if (!wifiManager.isWifiEnabled) {
            return mapOf(
                "wifiEnabled" to false,
                "connected" to false,
                "locationEnabled" to locationOn
            )
        }

        val info = wifiManager.connectionInfo
        val connected = info != null && info.rssi > INVALID_RSSI && info.frequency > 0
        if (info == null || !connected) {
            return mapOf(
                "wifiEnabled" to true,
                "connected" to false,
                "locationEnabled" to locationOn
            )
        }

        // Android wraps the SSID in quotes ("MyWifi") — strip them.
        // Without location permission it returns "<unknown ssid>" instead.
        var ssid: String? = info.ssid?.removeSurrounding("\"")
        if (ssid == null || ssid == "<unknown ssid>" || ssid.isBlank()) ssid = null

        // A fake BSSID is returned when the location permission is missing.
        var bssid: String? = info.bssid
        if (bssid == "02:00:00:00:00:00") bssid = null

        return mapOf(
            "wifiEnabled" to true,
            "connected" to true,
            "rssi" to info.rssi,              // signal strength in dBm (e.g. -55)
            "ssid" to ssid,                   // network name
            "bssid" to bssid,                 // router's MAC address
            "frequency" to info.frequency,    // MHz, e.g. 2437 or 5180
            "linkSpeed" to info.linkSpeed,    // Mbps
            "locationEnabled" to locationOn
        )
    }

    /** Is the phone's Location (GPS) switch turned on? Needed to see the SSID. */
    private fun isLocationEnabled(): Boolean {
        val lm = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            lm.isLocationEnabled
        } else {
            @Suppress("DEPRECATION")
            lm.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
        }
    }
}
