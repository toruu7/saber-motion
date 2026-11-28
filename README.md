# Saber Motion

A Windows 3D single-hand Beat Saber-style rhythm game (plus a skippable sci-fi drone training bay tutorial) controlled by your Android phone over local Wi-Fi UDP, with mouse fallback.

## Features
- **Wireless 3-DOF Phone Controller (`android/`):** Kotlin Jetpack Compose app streaming fused IMU quaternions (`TYPE_GAME_ROTATION_VECTOR`) + gyroscope velocity over raw UDP (`47810`) with auto-discovery (`47811`) and return-packet haptic vibration.
- **One-Saber Rhythm Mode (`godot/`):** Godot 4.7.2 dark beat-reactive neon tunnel, 3D hit-plane indicator with arrival reticles and aim dot, cardinal Up/Down/Left/Right + Dot directional blocks, interactive music reactivity, live circular accuracy ring (`S+`–`D`), latency offset calibrator, pause/retry flow, and mouse fallback.
- **Custom Songs & Melody Auto-Charter (`tools/chart_from_audio.py`):** Loads Beat Saber v2/v3 `OneSaber` (and single-saber filtered `Standard`) song folders from `songs/`, plus includes a melody-contour auto-charter for any `.mp3`/`.ogg`/`.wav` file and 3 built-in synthwave starter tracks (`godot/songs/`).
- **Skippable Drone Tutorial:** Sci-fi training bay with a hovering drone, swept blade deflections, and an immediate Skip option.

## Quick Start
1. Install [Godot 4.7+](https://godotengine.org/download/windows/) (or extract portable Godot into `tools/godot/` to use `play.bat`).
2. Open `godot/project.godot` in Godot and run (or run `play.bat`).
3. Build and install the Android companion app:
   ```powershell
   cd android
   .\gradlew.bat assembleDebug
   adb install -r app\build\outputs\apk\debug\app-debug.apk
   ```
4. Connect your phone and PC to the same Wi-Fi, open **Saber Hilt**, point the top edge of your phone at the screen, and tap **RE-CENTER**.

## Adding Custom Songs
- Drop any Beat Saber song folder into `songs/` and click **RESCAN** in Song Select.
- Or auto-chart any local MP3/OGG/WAV to its main melody:
  ```powershell
  python tools/chart_from_audio.py "path/to/song.mp3" "songs/My Song" --title "My Song" --artist "Artist"
  ```
