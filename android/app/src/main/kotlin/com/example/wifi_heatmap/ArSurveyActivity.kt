package com.example.wifi_heatmap

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.opengl.GLES20
import android.opengl.GLSurfaceView
import android.opengl.Matrix
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import com.google.ar.core.ArCoreApk
import com.google.ar.core.Camera
import com.google.ar.core.Config
import com.google.ar.core.Plane
import com.google.ar.core.Session
import com.google.ar.core.TrackingFailureReason
import com.google.ar.core.TrackingState
import com.google.ar.core.exceptions.CameraNotAvailableException
import com.google.ar.core.exceptions.UnavailableDeviceNotCompatibleException
import com.google.ar.core.exceptions.UnavailableUserDeclinedInstallationException
import org.json.JSONArray
import org.json.JSONObject
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.opengles.GL10
import kotlin.math.hypot

/**
 * AR WALK MODE
 *
 * Shows the camera full-screen. Google ARCore watches the camera picture to
 * work out exactly where the phone is (to within a few centimeters) as you
 * walk. Every half meter we read the Wi-Fi signal and drop a colored dot
 * at that spot. ARCore also detects the floor, which gives us a rough outline
 * of the area you walked.
 *
 * When the user taps "Finish", everything is sent back to Flutter as JSON:
 *   {
 *     "samples": [{"x":..,"z":..,"h":..,"rssi":..,"ssid":..,"t":..}, ...],
 *     "path":    [x0, z0, x1, z1, ...],          // the route walked
 *     "floors":  [[x0, z0, x1, z1, ...], ...],   // floor outlines
 *     "floorDetected": true/false
 *   }
 * All positions are in meters. x/z are the floor directions, h is the
 * height of the phone above the floor.
 */
class ArSurveyActivity : Activity(), GLSurfaceView.Renderer {

    companion object {
        const val EXTRA_JSON = "json"
        const val EXTRA_ERROR = "error"
        private const val TAG = "ArSurvey"
        private const val REQ_CAMERA = 41

        /** Record a new sample every time you've moved this far (meters). */
        private const val SAMPLE_SPACING_M = 0.5f

        /** Record the walking route in steps of this size (meters). */
        private const val PATH_SPACING_M = 0.2f

        /** Assumed phone height when ARCore hasn't found the floor yet. */
        private const val FALLBACK_PHONE_HEIGHT_M = 1.2f
    }

    /** One Wi-Fi measurement at a 3D position (y = phone height in world). */
    private class Sample(
        val x: Float, val y: Float, val z: Float,
        val rssi: Int, val ssid: String?, val time: Long
    )

    // --- Views ---
    private lateinit var surfaceView: GLSurfaceView
    private lateinit var signalText: TextView
    private lateinit var statusText: TextView
    private lateinit var countText: TextView

    // --- AR ---
    private var session: Session? = null
    private var installRequested = false
    private val background = CameraBackgroundRenderer()
    private val dots = SampleDotRenderer()
    private var displayChanged = false
    private var viewWidth = 0
    private var viewHeight = 0
    private var frameCount = 0L
    private val viewMatrix = FloatArray(16)
    private val projMatrix = FloatArray(16)
    private val vpMatrix = FloatArray(16)

    // --- Recorded data (touched by the GL thread AND the UI thread → lock) ---
    private val lock = Any()
    private val samples = mutableListOf<Sample>()
    private val path = mutableListOf<Float>() // x0, z0, x1, z1, ...
    @Volatile private var floorY: Float? = null
    @Volatile private var floorPolygons: List<FloatArray> = emptyList()
    /** Detected walls as floor-level line segments: x0, z0, x1, z1. */
    @Volatile private var walls: List<FloatArray> = emptyList()
    private var lastSampleX = Float.NaN
    private var lastSampleZ = Float.NaN
    private var lastPathX = Float.NaN
    private var lastPathZ = Float.NaN

    // --- Wi-Fi polling (main thread, once per second) ---
    private val handler = Handler(Looper.getMainLooper())
    private val recentRssi = ArrayDeque<Int>()
    @Volatile private var smoothedRssi: Int? = null
    @Volatile private var currentSsid: String? = null
    private val wifiPoller = object : Runnable {
        override fun run() {
            pollWifi()
            handler.postDelayed(this, 1000)
        }
    }

    // =========================================================================
    // Lifecycle
    // =========================================================================

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        buildUi()
    }

    override fun onResume() {
        super.onResume()

        if (session == null) {
            // 1. Camera permission.
            if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
                requestPermissions(arrayOf(Manifest.permission.CAMERA), REQ_CAMERA)
                return
            }
            // 2. Make sure "Google Play Services for AR" is installed.
            try {
                when (ArCoreApk.getInstance().requestInstall(this, !installRequested)) {
                    ArCoreApk.InstallStatus.INSTALL_REQUESTED -> {
                        installRequested = true
                        return // we'll come back to onResume after the install
                    }
                    else -> Unit
                }
                // 3. Start an AR session that also looks for the floor.
                val newSession = Session(this)
                val config = Config(newSession).apply {
                    // Floors (horizontal) AND walls (vertical).
                    planeFindingMode = Config.PlaneFindingMode.HORIZONTAL_AND_VERTICAL
                    updateMode = Config.UpdateMode.LATEST_CAMERA_IMAGE
                    focusMode = Config.FocusMode.AUTO
                }
                newSession.configure(config)
                session = newSession
            } catch (e: UnavailableUserDeclinedInstallationException) {
                fail("Google Play Services for AR is needed for walk mode.")
                return
            } catch (e: UnavailableDeviceNotCompatibleException) {
                fail("Sorry, this phone doesn't support ARCore.")
                return
            } catch (e: Exception) {
                fail("Could not start AR: ${e.message}")
                return
            }
        }

        try {
            session?.resume()
        } catch (e: CameraNotAvailableException) {
            fail("The camera is busy or unavailable.")
            return
        }
        surfaceView.onResume()
        handler.post(wifiPoller)
    }

    override fun onPause() {
        super.onPause()
        handler.removeCallbacks(wifiPoller)
        if (session != null) {
            surfaceView.onPause()
            session?.pause()
        }
    }

    override fun onDestroy() {
        session?.close()
        session = null
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_CAMERA &&
            (grantResults.isEmpty() || grantResults[0] != PackageManager.PERMISSION_GRANTED)
        ) {
            fail("Camera permission is needed to track your position. " +
                "The camera picture is never saved.")
        }
        // If granted, onResume() runs again and starts the session.
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        // Back = cancel.
        setResult(RESULT_CANCELED)
        @Suppress("DEPRECATION")
        super.onBackPressed()
    }

    private fun fail(message: String) {
        setResult(RESULT_CANCELED, Intent().putExtra(EXTRA_ERROR, message))
        finish()
    }

    // =========================================================================
    // Wi-Fi
    // =========================================================================

    private fun pollWifi() {
        val info = try { WifiReader.read(this) } catch (e: Exception) { emptyMap() }
        val rssi = info["rssi"] as? Int
        if (info["connected"] == true && rssi != null) {
            recentRssi.addLast(rssi)
            while (recentRssi.size > 3) recentRssi.removeFirst() // average last 3
            smoothedRssi = recentRssi.sum() / recentRssi.size
            currentSsid = info["ssid"] as? String
        } else {
            recentRssi.clear()
            smoothedRssi = null
        }
        val r = smoothedRssi
        signalText.text = if (r == null) "Not connected to Wi-Fi" else "$r dBm  ·  ${currentSsid ?: "Wi-Fi"}"
        signalText.setTextColor(if (r == null) Color.LTGRAY else colorForRssi(r))
    }

    // =========================================================================
    // OpenGL renderer (runs on its own thread, ~30 times per second)
    // =========================================================================

    override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
        GLES20.glClearColor(0f, 0f, 0f, 1f)
        background.createOnGlThread()
        dots.createOnGlThread()
    }

    override fun onSurfaceChanged(gl: GL10?, width: Int, height: Int) {
        GLES20.glViewport(0, 0, width, height)
        viewWidth = width
        viewHeight = height
        displayChanged = true
    }

    override fun onDrawFrame(gl: GL10?) {
        GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT or GLES20.GL_DEPTH_BUFFER_BIT)
        val s = session ?: return

        if (displayChanged) {
            @Suppress("DEPRECATION")
            val rotation = windowManager.defaultDisplay.rotation
            s.setDisplayGeometry(rotation, viewWidth, viewHeight)
            displayChanged = false
        }

        try {
            s.setCameraTextureName(background.textureId)
            val frame = s.update()
            background.draw(frame)

            val camera = frame.camera
            if (camera.trackingState == TrackingState.TRACKING) {
                val pose = camera.pose
                onPhoneMoved(pose.tx(), pose.ty(), pose.tz())

                if (frameCount % 30 == 0L) updateFloor(s)

                camera.getProjectionMatrix(projMatrix, 0, 0.05f, 100f)
                camera.getViewMatrix(viewMatrix, 0)
                Matrix.multiplyMM(vpMatrix, 0, projMatrix, 0, viewMatrix, 0)
                drawDots()
            }

            if (frameCount % 10 == 0L) postStatus(camera)
            frameCount++
        } catch (t: Throwable) {
            Log.e(TAG, "Frame error", t)
        }
    }

    /** Called every frame with the phone's position. Records path + samples. */
    private fun onPhoneMoved(x: Float, y: Float, z: Float) {
        synchronized(lock) {
            if (lastPathX.isNaN() || hypot(x - lastPathX, z - lastPathZ) >= PATH_SPACING_M) {
                path.add(x); path.add(z)
                lastPathX = x; lastPathZ = z
            }
            val rssi = smoothedRssi ?: return
            if (lastSampleX.isNaN() || hypot(x - lastSampleX, z - lastSampleZ) >= SAMPLE_SPACING_M) {
                samples.add(Sample(x, y, z, rssi, currentSsid, System.currentTimeMillis()))
                lastSampleX = x; lastSampleZ = z
            }
        }
    }

    /** Finds the floor (lowest horizontal plane) and the walls. */
    private fun updateFloor(s: Session) {
        val all = s.getAllTrackables(Plane::class.java).filter {
            it.trackingState == TrackingState.TRACKING && it.subsumedBy == null
        }
        updateWalls(all.filter { it.type == Plane.Type.VERTICAL })

        val planes = all.filter { it.type == Plane.Type.HORIZONTAL_UPWARD_FACING }
        if (planes.isEmpty()) return

        val lowest = planes.minOf { it.centerPose.ty() }
        floorY = lowest

        // Keep only planes near floor level (ignore tables, beds, ...).
        floorPolygons = planes.filter { it.centerPose.ty() < lowest + 0.25f }.map { plane ->
            val local = plane.polygon // x,z pairs relative to the plane's center
            local.rewind()
            val out = FloatArray(local.remaining())
            var i = 0
            while (local.remaining() >= 2) {
                val world = plane.centerPose.transformPoint(floatArrayOf(local.get(), 0f, local.get()))
                out[i++] = world[0]
                out[i++] = world[2]
            }
            out
        }
    }

    /**
     * Turns each vertical plane into a wall segment seen from above.
     * The wall runs along the horizontal direction perpendicular to the
     * plane's normal; its ends are the furthest polygon points along it.
     */
    private fun updateWalls(verticals: List<Plane>) {
        walls = verticals.mapNotNull { plane ->
            val pose = plane.centerPose
            val normal = pose.yAxis // a plane's Y axis points out of its surface
            // Horizontal direction along the wall = normal × up.
            var dx = -normal[2]
            var dz = normal[0]
            val len = hypot(dx, dz)
            if (len < 1e-3f) return@mapNotNull null
            dx /= len; dz /= len

            val cx = pose.tx()
            val cz = pose.tz()
            var minT = Float.MAX_VALUE
            var maxT = -Float.MAX_VALUE
            val local = plane.polygon
            local.rewind()
            while (local.remaining() >= 2) {
                val w = pose.transformPoint(floatArrayOf(local.get(), 0f, local.get()))
                val t = (w[0] - cx) * dx + (w[2] - cz) * dz
                if (t < minT) minT = t
                if (t > maxT) maxT = t
            }
            if (maxT - minT < 0.4f) return@mapNotNull null // too small to be a wall
            floatArrayOf(cx + dx * minT, cz + dz * minT, cx + dx * maxT, cz + dz * maxT)
        }
    }

    /** Draws a colored dot on the floor for every sample. */
    private fun drawDots() {
        val data: FloatArray
        val count: Int
        synchronized(lock) {
            count = samples.size
            data = FloatArray(count * 6)
            val fy = floorY
            samples.forEachIndexed { i, s ->
                val c = colorForRssi(s.rssi)
                data[i * 6] = s.x
                data[i * 6 + 1] = (fy ?: (s.y - FALLBACK_PHONE_HEIGHT_M)) + 0.02f
                data[i * 6 + 2] = s.z
                data[i * 6 + 3] = Color.red(c) / 255f
                data[i * 6 + 4] = Color.green(c) / 255f
                data[i * 6 + 5] = Color.blue(c) / 255f
            }
        }
        dots.draw(vpMatrix, data, count)
    }

    /** Updates the on-screen hints (must hop to the UI thread). */
    private fun postStatus(camera: Camera) {
        val status = when (camera.trackingState) {
            TrackingState.TRACKING -> when {
                smoothedRssi == null -> "Connect to Wi-Fi to start recording"
                floorY == null -> "Tracking ✓  Tilt the camera down a bit so I can find the floor"
                walls.isEmpty() -> "Tracking ✓  Walk slowly · point at walls now and then to map them"
                else -> "Tracking ✓  Walk slowly · ${walls.size} wall${if (walls.size == 1) "" else "s"} found"
            }
            TrackingState.PAUSED -> when (camera.trackingFailureReason) {
                TrackingFailureReason.INSUFFICIENT_LIGHT -> "Too dark — turn on some lights"
                TrackingFailureReason.EXCESSIVE_MOTION -> "Moving too fast — slow down"
                TrackingFailureReason.INSUFFICIENT_FEATURES -> "Point at something with more detail (not a blank wall)"
                TrackingFailureReason.CAMERA_UNAVAILABLE -> "Camera unavailable"
                else -> "Move the phone slowly from side to side to start…"
            }
            else -> "Tracking stopped"
        }
        val count = synchronized(lock) { samples.size }
        runOnUiThread {
            statusText.text = status
            countText.text = "$count points"
        }
    }

    // =========================================================================
    // Finish → send results back to Flutter
    // =========================================================================

    private fun finishSurvey() {
        val json: String
        synchronized(lock) {
            if (samples.size < 3) {
                Toast.makeText(this, "Walk around a bit more — need at least 3 points.", Toast.LENGTH_SHORT).show()
                return
            }
            val fy = floorY
            val root = JSONObject()
            val sampleArray = JSONArray()
            for (s in samples) {
                sampleArray.put(JSONObject().apply {
                    put("x", s.x.toDouble())
                    put("z", s.z.toDouble())
                    // Height of the phone above the floor.
                    put("h", (if (fy != null) s.y - fy else FALLBACK_PHONE_HEIGHT_M).toDouble())
                    put("rssi", s.rssi)
                    put("ssid", s.ssid ?: JSONObject.NULL)
                    put("t", s.time)
                })
            }
            root.put("samples", sampleArray)
            root.put("path", JSONArray().apply { path.forEach { put(it.toDouble()) } })
            root.put("floors", JSONArray().apply {
                for (poly in floorPolygons) put(JSONArray().apply { poly.forEach { put(it.toDouble()) } })
            })
            root.put("walls", JSONArray().apply {
                for (wall in walls) put(JSONArray().apply { wall.forEach { put(it.toDouble()) } })
            })
            root.put("floorDetected", fy != null)
            json = root.toString()
        }
        setResult(RESULT_OK, Intent().putExtra(EXTRA_JSON, json))
        finish()
    }

    // =========================================================================
    // UI (built in code so there are no extra layout files)
    // =========================================================================

    private fun dp(v: Int): Int =
        TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v.toFloat(), resources.displayMetrics).toInt()

    private fun panel(color: Int, radius: Int = 18) = GradientDrawable().apply {
        setColor(color)
        cornerRadius = dp(radius).toFloat()
    }

    private fun buildUi() {
        val root = FrameLayout(this)

        surfaceView = GLSurfaceView(this).apply {
            preserveEGLContextOnPause = true
            setEGLContextClientVersion(2)
            setEGLConfigChooser(8, 8, 8, 8, 16, 0)
            setRenderer(this@ArSurveyActivity)
            renderMode = GLSurfaceView.RENDERMODE_CONTINUOUSLY
        }
        root.addView(surfaceView, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))

        // Top card: live signal + tracking hint.
        val top = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(12), dp(16), dp(12))
            background = panel(Color.argb(220, 25, 25, 25), 12)
        }
        signalText = TextView(this).apply {
            textSize = 20f
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(Color.WHITE)
            text = "Reading Wi-Fi…"
        }
        statusText = TextView(this).apply {
            textSize = 14f
            setTextColor(Color.rgb(0x9C, 0x9C, 0x9C))
            text = "Starting camera…"
        }
        top.addView(signalText)
        top.addView(statusText)
        root.addView(top, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.TOP
        ).apply { setMargins(dp(16), dp(44), dp(16), 0) })

        // Bottom bar: Cancel · count · Finish.
        val bottom = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(10), dp(12), dp(10))
            background = panel(Color.argb(220, 25, 25, 25), 12)
        }
        val cancel = Button(this).apply {
            text = "Cancel"
            setTextColor(Color.WHITE)
            background = panel(Color.argb(40, 255, 255, 255), 10)
            setOnClickListener { setResult(RESULT_CANCELED); finish() }
        }
        countText = TextView(this).apply {
            textSize = 16f
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            text = "0 points"
        }
        val finishButton = Button(this).apply {
            text = "Finish"
            setTextColor(Color.BLACK)
            setTypeface(typeface, Typeface.BOLD)
            background = panel(Color.rgb(0xEF, 0xEF, 0xEF), 10)
            setOnClickListener { finishSurvey() }
        }
        bottom.addView(cancel, LinearLayout.LayoutParams(dp(100), dp(48)))
        bottom.addView(countText, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        bottom.addView(finishButton, LinearLayout.LayoutParams(dp(100), dp(48)))
        root.addView(bottom, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM
        ).apply { setMargins(dp(16), 0, dp(16), dp(36)) })

        setContentView(root)
    }

    /** Same color scale as the Flutter app (lib/heatmap/heatmap_colors.dart). */
    private fun colorForRssi(rssi: Int): Int {
        val stops = intArrayOf(-90, -80, -70, -60, -50)
        // Red (dead) → gray (fair) → blue (strong).
        val colors = intArrayOf(
            Color.rgb(0xF0, 0x6B, 0x66), Color.rgb(0xB8, 0x43, 0x3F), Color.rgb(0x5E, 0x5E, 0x5E),
            Color.rgb(0x23, 0x70, 0xCD), Color.rgb(0x6A, 0xAB, 0xF1)
        )
        if (rssi <= stops.first()) return colors.first()
        if (rssi >= stops.last()) return colors.last()
        for (i in 0 until stops.size - 1) {
            if (rssi <= stops[i + 1]) {
                val t = (rssi - stops[i]).toFloat() / (stops[i + 1] - stops[i])
                val a = colors[i]
                val b = colors[i + 1]
                return Color.rgb(
                    (Color.red(a) + (Color.red(b) - Color.red(a)) * t).toInt(),
                    (Color.green(a) + (Color.green(b) - Color.green(a)) * t).toInt(),
                    (Color.blue(a) + (Color.blue(b) - Color.blue(a)) * t).toInt()
                )
            }
        }
        return colors.last()
    }
}
