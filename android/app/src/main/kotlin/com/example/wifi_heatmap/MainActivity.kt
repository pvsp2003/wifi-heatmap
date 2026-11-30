package com.example.wifi_heatmap

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * The single Android "screen" that hosts the Flutter app.
 *
 * Flutter (Dart) can't talk to Android's WifiManager or ARCore directly, so we
 * open a "MethodChannel" — a named pipe between Dart and Kotlin:
 *
 *   getWifiInfo    → returns the current Wi-Fi reading (see WifiReader.kt)
 *   startArSurvey  → opens the AR camera screen (ArSurveyActivity.kt) and,
 *                    when the user finishes, returns the recorded walk as JSON
 *
 * See lib/services/wifi_service.dart and lib/services/ar_service.dart for the
 * Dart side.
 */
class MainActivity : FlutterActivity() {

    companion object {
        // Must match the channel name used in the Dart services.
        private const val CHANNEL = "wifi_heatmap/wifi"
        private const val REQ_AR_SURVEY = 7001
    }

    /** Waiting reply for Flutter while the AR screen is open. */
    private var pendingArResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getWifiInfo" -> {
                        try {
                            result.success(WifiReader.read(this))
                        } catch (e: Exception) {
                            result.error("WIFI_ERROR", e.message, null)
                        }
                    }
                    "startArSurvey" -> {
                        if (pendingArResult != null) {
                            result.error("BUSY", "AR survey already open", null)
                        } else {
                            pendingArResult = result
                            @Suppress("DEPRECATION")
                            startActivityForResult(
                                Intent(this, ArSurveyActivity::class.java),
                                REQ_AR_SURVEY
                            )
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_AR_SURVEY) return

        val reply = pendingArResult ?: return
        pendingArResult = null
        reply.success(
            mapOf(
                "ok" to (resultCode == RESULT_OK),
                "json" to data?.getStringExtra(ArSurveyActivity.EXTRA_JSON),
                "error" to data?.getStringExtra(ArSurveyActivity.EXTRA_ERROR)
            )
        )
    }
}
