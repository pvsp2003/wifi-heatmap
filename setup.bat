@echo off
REM ==========================================================================
REM  One-time setup for WiFi Heatmap.
REM  Generates the standard Android build files that Flutter needs (Gradle
REM  scripts, app icons, etc.). Files that already exist - our code,
REM  AndroidManifest.xml, MainActivity.kt - are NOT overwritten.
REM ==========================================================================
cd /d "%~dp0"

echo.
echo [1/3] Generating Android project files...
call flutter create --org com.example --project-name wifi_heatmap --platforms android .
if errorlevel 1 goto :error

echo.
echo [2/3] Downloading packages...
call flutter pub get
if errorlevel 1 goto :error

echo.
echo [3/3] Running tests...
call flutter test

echo.
echo Done! Plug in your phone (USB debugging on) and run:  flutter run
pause
exit /b 0

:error
echo.
echo Something went wrong. Run "flutter doctor" and fix any red X items first.
pause
exit /b 1
