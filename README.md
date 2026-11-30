# WiFi Heatmap 📶

An Android app that maps Wi-Fi signal strength around your home or office.
Walk around, tap where you're standing, and the app builds a smooth color
heatmap over your floor plan:

- **Blue**: strong signal
- **Gray**: fair signal
- **Red**: weak signal or a dead zone

The map uses a red ↔ gray ↔ blue scale rather than a rainbow, because it's easier to read, including for colorblind people.

## Features

- A live signal gauge that updates every second: dBm, a 0–100 % quality bar, network name (SSID), channel, band, frequency and link speed
- **AR walk mode (no map needed):** ARCore tracks the phone through the camera. As you walk, it records the signal every 0.5 m, detects the floor, and builds the map in real meters.
- **3D room model:** in AR mode, ARCore also detects **walls**. The 3D view shows them standing around a heatmap floor, with a pillar for every reading (taller pillars mean a stronger signal).
- **Router finder:** estimates where your router is from how the signal fades with distance (the log-distance path-loss model), and shows it as an orange marker.
- **Coverage report:** the percentage of the area in each signal band, average/best/worst readings, the area in m² (AR only), and plain-English suggestions for fixing dead zones.
- Floor plans from an **uploaded image**, a **camera photo**, or a **blank grid**
- Tap to record a sample. Each sample averages the last 3 readings so values are steadier.
- A smooth heatmap made with **IDW (Inverse Distance Weighting)** interpolation, drawn semi-transparent so the floor plan stays visible
- Adjustable opacity, coverage radius and sharpness
- Pinch to zoom on large floor plans, and long-press a point to delete it
- Surveys **save automatically** and can be reopened from "Saved heatmaps"
- **Export** a PNG with a title and color legend, and share it through Android's share sheet
- Dark "tech" theme with animations

---

## 1. Project structure

```
wifi_heatmap/
├── pubspec.yaml                 ← app name + list of packages it uses
├── setup.bat                    ← one-click setup for Windows
├── android/app/src/main/
│   ├── AndroidManifest.xml      ← permissions (Wi-Fi, location, camera)
│   └── kotlin/.../
│       ├── MainActivity.kt      ← bridge between Flutter and Android
│       ├── WifiReader.kt        ← reads the signal from WifiManager
│       ├── ArSurveyActivity.kt  ← AR walk mode: camera tracking + auto-recording
│       └── ArRenderers.kt       ← OpenGL: camera background + 3D dots
├── lib/                         ← ALL the Dart/Flutter code
│   ├── main.dart                ← entry point, starts the app
│   ├── theme/app_theme.dart     ← colors and dark theme
│   ├── models/                  ← plain data classes
│   │   ├── wifi_reading.dart    ← one live Wi-Fi snapshot
│   │   ├── sample_point.dart    ← one tapped measurement (x, y, dBm)
│   │   └── survey.dart          ← a whole project + heatmap settings
│   ├── services/                ← code that talks to the phone
│   │   ├── wifi_service.dart    ← polls Kotlin every second for the signal
│   │   ├── permission_service.dart ← asks for location permission
│   │   ├── ar_service.dart      ← opens AR mode, turns the walk into a map
│   │   ├── storage_service.dart ← saves/loads surveys as JSON files
│   │   └── export_service.dart  ← makes the PNG and opens the share sheet
│   ├── analysis/
│   │   ├── router_locator.dart  ← estimates the router position
│   │   └── coverage_report.dart ← band percentages + suggestions
│   ├── heatmap/                 ← the math and drawing
│   │   ├── idw_interpolator.dart← IDW: estimates signal between points
│   │   ├── heatmap_colors.dart  ← dBm → color scale
│   │   └── heatmap_renderer.dart← builds the heatmap image
│   ├── screens/                 ← full pages
│   │   ├── home_screen.dart     ← gauge + live details + start buttons
│   │   ├── survey_screen.dart   ← the map you tap on
│   │   ├── survey_3d_screen.dart← rotatable 3D view
│   │   └── saved_surveys_screen.dart
│   ├── widgets/                 ← reusable UI pieces (gauge, cards, map...)
│   └── utils/                   ← small helpers (dBm→%, channel numbers, dates)
└── test/widget_test.dart        ← unit tests for the math
```

### How the pieces connect

1. **MainActivity.kt** reads `WifiManager.connectionInfo`, which holds the RSSI, SSID and frequency.
2. **wifi_service.dart** calls it through a *MethodChannel* (a bridge between Dart and Kotlin) once per second and broadcasts the results.
3. The screens listen to those results with `StreamBuilder`, so the UI updates live.
4. When you tap the map, **survey_screen.dart** stores a `SamplePoint` at that position.
5. **heatmap_renderer.dart** uses **idw_interpolator.dart** to estimate the signal over a grid of about 120 cells. It colors each cell, and the GPU stretches the result smoothly over the floor plan.

### How IDW works

To estimate the signal at a spot you didn't measure, the app takes a weighted average of the spots you did measure. Nearer points count much more:

```
weight   = 1 / distance²
estimate = Σ(weight × dBm) / Σ(weight)
```

The colors fade out far from any measurement, so the app doesn't invent data
for rooms you never visited. Set the **Coverage radius** slider to "Fill plan" to
color the whole plan.

---

## 2. How to run it (step by step, first-timer friendly)

### Step 1: Install the tools (one time, about 30–60 minutes)

1. **Install Android Studio** from https://developer.android.com/studio.
   Run it once and click through the setup wizard ("Standard" install).
   This installs the Android SDK.
2. **Install Flutter**. Follow https://docs.flutter.dev/get-started/install/windows/mobile.
   In short: download the Flutter SDK zip, extract it to a folder such as `C:\src\flutter`,
   and add `C:\src\flutter\bin` to your **PATH**. To do that, search Windows for "Edit environment variables",
   open **Path**, choose **New** and paste the folder.
3. Open a **new** terminal (PowerShell) and run:
   ```
   flutter doctor
   ```
   Fix anything marked with a red ✗. You'll usually need:
   ```
   flutter doctor --android-licenses
   ```
   (Press `y` to accept each license.)
4. *(Optional)* In VS Code, install the **Flutter** extension.

### Step 2: Prepare your phone

The phone needs to be real or emulated. A real phone is much better, because the emulator only has one fake Wi-Fi network with a fixed signal.

1. On your Android phone, open **Settings → About phone** and tap **Build number** 7 times. This turns on Developer options.
2. Go to **Settings → System → Developer options** and turn on **USB debugging**.
3. Connect the phone to your PC with a USB cable. When the phone asks "Allow USB debugging?", tap **Allow**.
4. Check that your PC sees the phone:
   ```
   flutter devices
   ```

### Step 3: Set up the project (one time)

Double-click **`setup.bat`** in the `wifi_heatmap` folder, or run these commands in a terminal:

```
cd "C:\Users\ASUS\Documents\voice changer\wifi_heatmap"
flutter create --org com.example --project-name wifi_heatmap --platforms android .
flutter pub get
```

`flutter create .` adds the standard Android build files: Gradle scripts, icons and styles.
It **does not overwrite** files that already exist, so the app code, the manifest
with the permissions, and `MainActivity.kt` stay as they are.

### Step 4: Run it

```
flutter run
```

The first build takes a few minutes while Gradle downloads its dependencies. Later builds are much faster.
While the app is running, press `r` in the terminal to hot-reload after editing code, or `q` to quit.

### Step 5 (optional): Build an installable APK

```
flutter build apk --release
```

The APK is saved at `build/app/outputs/flutter-apk/app-release.apk`. Copy it to any
Android phone to install it. You may need to allow "Install unknown apps".

---

## 3. Using the app

1. When the app asks, **allow location**. Also make sure the phone's **Location** switch is on. Android only shows Wi-Fi details when both are on, and the app never records your GPS position.
2. Connect to the Wi-Fi network you want to map.
3. Tap **New heatmap survey** and choose a floor plan image or a blank grid.
4. Walk to a spot and **stand still for 2–3 seconds** so the reading settles. Then **tap where you are** on the map.
5. Repeat around the space. Corners, the far side of walls and the rooms you care about matter most. 10–30 points usually give a good map.
6. Use **Tune** to adjust the heatmap, **Export** to share it as an image, and **Undo** or long-press to remove a mistake.

### AR walk mode (recommended)

1. Tap **New heatmap survey → Walk with camera (AR)**. The first time, Android may ask to install **Google Play Services for AR**. Allow it.
2. Allow the **camera**. It's used only to track where the phone is, and no photos or video are saved.
3. Hold the phone upright with the camera pointing ahead and slightly down. Move it gently side to side until the screen shows **"Tracking ✓"**.
4. Walk **slowly** through every room. A colored dot drops on the floor every half meter. The color shows the signal at that spot.
5. Tap **Finish**. The app builds the map automatically: a 1 m grid, the detected floor area, your walking route (it starts at the purple dot), and the heatmap.
6. Tap **3D** to see your room in 3D, with walls, the heatmap floor and the router pole. Tap **Report** for the coverage summary and tips.

To map walls, point the camera at each wall for a second or two as you pass it. The top card counts the walls found.

AR needs light and some visual detail. Blank white walls or dark rooms make tracking pause, and the hint at the top tells you why.

**Tips**

- Hold the phone the same way at every spot. Your body blocks signal too.
- Android updates the RSSI only every few seconds, which is why the app asks you to pause.
- If the phone switches networks mid-survey (for example, to a mesh node or a different band), the app warns you.

---

## 4. Troubleshooting

| Problem | Fix |
|---|---|
| Network name shows "Hidden (allow location)" | Grant the location permission **and** turn on the phone's Location switch. |
| `flutter` isn't recognized | Flutter's `bin` folder isn't on PATH. Add it and open a new terminal. |
| `pub get` reports version conflicts | Run `flutter pub upgrade --major-versions`. |
| Build error about the Android SDK or licenses | Run `flutter doctor` and `flutter doctor --android-licenses`. |
| Signal never changes on the emulator | That's expected. Use a real phone. |
| The phone isn't listed in `flutter devices` | Re-plug the cable, accept the USB debugging prompt, and try another cable or port. |

Run the unit tests with `flutter test`.
