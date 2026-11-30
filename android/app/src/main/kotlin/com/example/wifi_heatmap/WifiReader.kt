package com.example.wifi_heatmap

import android.content.Context
import android.location.LocationManager
import android.net.wifi.WifiManager
import android.os.Build

/**
 * Reads the currently connected Wi-Fi network. Shared by MainActivity (live
 * readout in Flutter) and ArSurveyActivity (AR walk mode).
 *
 * Note: `connectionInfo` is marked deprecated on Android 12+, but it still
 * works and is by far the simplest API for a beginner project. The modern
 * replacement is ConnectivityManager.NetworkCallback.
 */
object WifiReader {

    // Android reports this RSSI when there is no connection.
    private const val INVALID_RSSI = -127

    @Suppress("DEPRECATION")
    fun read(context: Context): Map<String, Any?> {
        val app = context.applicationContext
        val wifiManager = app.getSystemService(Context.WIFI_SERVICE) as WifiManager
        val locationOn = isLocationEnabled(app)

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
    private fun isLocationEnabled(context: Context): Boolean {
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            lm.isLocationEnabled
        } else {
            @Suppress("DEPRECATION")
            lm.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
        }
    }
}
