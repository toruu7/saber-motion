<p align="center">
  <img src="docs/media/logo.png" alt="Saber Motion Logo" width="180" />
</p>

<h1 align="center">Saber Motion</h1>

<p align="center">
  <strong>Turn your Android phone into a wireless 3D lightsaber rhythm controller for Windows.</strong><br/>
  No VR headset. No camera. Just your phone, your PC, and your home Wi-Fi.
</p>

<p align="center">
  <a href="https://github.com/toruu7/saber-motion/releases/latest">
    <img src="https://img.shields.io/badge/Download-Latest%20Release%20(Windows%20%2B%20Android)-00d4ff?style=for-the-badge" alt="Download Latest Release" />
  </a>
</p>

---

## Screenshots

| Song Select & BeatSaver Browser | Neon Tunnel Rhythm Gameplay |
| :---: | :---: |
| ![Song Select](docs/media/song_select.png) | ![Rhythm Gameplay](docs/media/rhythm_gameplay.png) |

| Skippable Sci-Fi Drone Training Bay |
| :---: |
| ![Drone Tutorial](docs/media/drone_tutorial.png) |

---

## Download & Play (2 Minutes, Zero Setup)

1. Go to the **[Releases Page](https://github.com/toruu7/saber-motion/releases/latest)** and download:
   - **`SaberMotion-Windows.zip`** on your Windows PC.
   - **`SaberHilt-Android.apk`** on your Android phone (Android 8.0+ / API 26+).
2. **PC:** Unzip `SaberMotion-Windows.zip` and double-click **`SaberMotion.exe`**.
   - When Windows Firewall prompts, allow access on your network. *(If your phone still shows `SENDING` instead of `LINKED`, double-click **`fix_firewall.bat`** included in the zip.)*
3. **Phone:** Install and open **Saber Hilt** on the same Wi-Fi network as your PC.
   - It automatically discovers your PC (or type the IP shown at the bottom of the game window and tap **Connect**).
   - Hold the phone like a saber hilt (top edge = blade), point it toward your monitor, and tap **RE-CENTER**.
4. **No Android phone handy?** You can play immediately with your **mouse** (`F` toggles blade, `Space` plays, `Esc` pauses).

---

## Features

- **Low-Latency Wireless 3-DOF + 6D Thrust Controller (`android/`):**
  - Streams hardware-fused IMU orientation (`TYPE_GAME_ROTATION_VECTOR`), gyroscope speed, and linear acceleration (`TYPE_LINEAR_ACCELERATION`) over raw local Wi-Fi UDP (`47810`) with zero-config LAN auto-discovery (`47811`).
  - **Prioritized Waveform Haptics (`HapticEngine.kt`):** Multi-stage vibration patterns for plasma ignition, slice crunch (scaled by cut accuracy), melody-arc glide ticks, bad cuts, misses, and optional on-device gyro swing rumble.
  - **Dual-Phone Support:** Connect a second Android phone on the same Wi-Fi to automatically activate a second magenta left-hand lightsaber.
- **One-Saber Rhythm Gameplay (`godot/`):**
  - **Beat-Reactive Neon Tunnel:** Dark high-contrast corridor with beat-pulsing arched ribs, combo-escalating colors (`x1`–`x8`), 3D hit-plane frame, converging arrival reticles, and a glowing hit-plane aim dot for flat-monitor depth perception.
  - **Realistic `SwingArmModel` & Visual Weight:** Roll-free shoulder → elbow → wrist sweep, spring-damped thrusts/side reaches (toggleable), render-only impact recoil, and velocity-driven shader blade flex—while keeping the collision hitbox 100% rigid and 1:1.
  - **Interactive Audio & Sync:** Hardware audio-clock `SongConductor` with an interactive 8-beat **Latency Calibrator**, separate `Music`/`SFX` buses, and Guitar-Hero-style music swell/muffle feedback.
  - **Modifiers & High Scores:** Blade color presets (`Cyan`, `Emerald`, `Purple`, `Crimson`, `Gold`), speed (`0.85x`, `1.0x`, `1.2x`), **Zen (No Arrows)** mode, and persistent per-song `S+`–`D` ranks.
- **Play Popular Songs & Your Own MP3s:**
  - **Built-In BeatSaver Search:** Click **SEARCH BEATSAVER** in Song Select to search and download community Beat Saber maps (`OneSaber` and auto-filtered single-saber `Standard` maps) in one click.
  - **Drag & Drop Any Audio File:** Drop any `.mp3`, `.ogg`, or `.wav` directly onto the game window (when Python + `ffmpeg` are available) to auto-chart its main melody (`tools/chart_from_audio.py`).
  - **3 Built-In Starter Tracks:** *Neon Pulse* (118 BPM), *Hyperdrive* (134 BPM), and *Void Runner* (150 BPM).
- **Skippable Sci-Fi Drone Tutorial:** Classic first-person spaceship training bay with hovering drone bolt deflections and an immediate **Skip (`Tab`)** button.

---

## Controls

| Action | Android Phone (`Saber Hilt`) | Keyboard / Mouse |
| :--- | :--- | :--- |
| **Aim & Slice** | Tilt, twist, swing, and thrust phone | Move mouse |
| **Re-center Forward** | Tap **RE-CENTER** | `R` (when phone connected) |
| **Ignite / Retract Blade** | Tap **IGNITE / RETRACT** | `F` |
| **Pause Song** | Hold **FORCE** for `0.6 s` | `Esc` |
| **Skip Drone Tutorial** | — | `Tab` |
| **Fullscreen / Debug HUD** | — | `F11` / `F3` |

---

## Building From Source

### Prerequisites
- [Godot 4.7.2](https://godotengine.org/download/windows/) (Forward Plus)
- JDK 17 + Android SDK (for building the Android companion app)
- Python 3.10+ (optional, for `tools/chart_from_audio.py` and `tools/fake_phone.py`)

### Run PC Game
Open `godot/project.godot` in Godot 4.7.2 and press **F5** (or extract portable Godot into `tools/godot/` and run `play.bat`).

### Build & Install Android App
```powershell
cd android
.\gradlew.bat assembleDebug
adb install -r app\build\outputs\apk\debug\app-debug.apk
```

### Troubleshooting Wi-Fi Connection
- Ensure your PC and phone are on the **same Wi-Fi router** (not mobile data or a guest-isolated Wi-Fi).
- If the phone stays on `SENDING` instead of `LINKED`, run **`fix_firewall.bat`** as Administrator to unblock inbound UDP ports `47810` and `47811` in Windows Firewall.
- For dual-phone play, connect both phones to the same IP shown on the bottom bar of the game window.
