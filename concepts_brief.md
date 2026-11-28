# Saber Motion: Single-Hand Rhythm Game Refocus

* **Author:** muhtadeetaron
* **Date:** 2026-11-28

## Overview

Saber Motion currently runs as a first-person sci-fi drone-deflection game controlled by an Android phone over local Wi-Fi UDP (with mouse fallback). This concept shifts the main game to a single-hand Beat Saber-style rhythm game set in a dark, beat-reactive neon tunnel, while keeping the existing sci-fi drone training bay as a short, skippable tutorial.

The player holds one Android phone like a saber hilt (or uses the mouse) and slices incoming directional arrow and dot blocks on the beat across a single difficulty tier. To make popular songs playable without bundling copyrighted audio, the game loads standard Beat Saber custom song folders (`Info.dat` + `OneSaber` `.dat` + `.ogg`/`.egg`) from a local `songs/` directory alongside 2–3 bundled starter tracks that use the same format.

## Analysis

### 1. 3-DOF Reachability and Cut-Angle Detection
A phone IMU reports 3-DOF orientation (rotation) around a fixed hand pivot (`HAND_OFFSET = (0.12, -0.32, -0.5)`, `BLADE_LENGTH = 1.05`), not 6-DOF hand translation. Standard Beat Saber places blocks on a 2.4 m wide `4×3` grid assuming full arm movement.
- **Risk:** Mapping `4×3` coordinates 1:1 onto a fixed pivot puts outer lanes outside comfortable wrist reach and distorts diagonal cut vectors. Mouse mode also produces a different angular-velocity curve than a physical wrist swing.
- **Direction:** Compress the `4×3` grid onto a compact reach arc at the hit plane (roughly `0.42–0.50 m` cell spacing) verified against `BLADE_LENGTH`. Evaluate cut direction in the 2D hit plane (XY) from the blade tip's swept motion (`tip_now - tip_prev`), applying an explicit angular tolerance (e.g., `±60°` for a valid cut) and separate swing-speed thresholds for phone vs. mouse input.

### 2. Audio-Clock Timing and Hitstop Conflict
The existing `main.gd` advances gameplay with `_process(delta)` and slows `Engine.time_scale` to `0.06` during hitstop.
- **Risk:** Frame-delta accumulation drifts out of sync with music playback within seconds, and mutating `Engine.time_scale` breaks audio-to-visual lock and `MotionLink` smoothing. Reading raw `AudioStreamPlayer.get_playback_position()` also steps in 10–20 ms mix-buffer jumps.
- **Direction:** Add a `SongConductor` that computes monotonic song time from `playback_position + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency() + user_offset_s`. Compute every block's Z position directly from `(note_time - song_time) * note_jump_speed`. Remove `Engine.time_scale` hitstop from Rhythm Mode and use visual flash + phone haptics instead.

### 3. Beat Saber Map Parsing and `.egg` Audio Loading
Community Beat Saber song folders vary in filename casing (`Info.dat` vs `info.dat`), map schema versions (v2 `_notes`, v3 `colorNotes`, v4 separate files), and audio extensions (`.egg` is Ogg Vorbis with a renamed extension).
- **Risk:** Godot's `ResourceLoader` will not load external `songs/` files or `.egg` extensions, and unguarded JSON parsing will crash Song Select on unsupported v4 maps, bombs, walls, or maps lacking a `OneSaber` set.
- **Direction:** Load `.ogg` and `.egg` at runtime with `AudioStreamOggVorbis.load_from_file()` after checking Ogg header bytes (`OggS`). Support Beat Saber v2 and v3 `Info.dat` + `OneSaber` `.dat` charts; skip bombs, walls, arcs, chains, and v4 maps with clear non-fatal warnings in Song Select. Use the exact same folder/parser format for the 2–3 bundled starter tracks so there is only one chart pipeline.

### 4. Flat-Monitor Depth Perception and Latency Calibration
On a flat 16:9 monitor without VR stereo depth, players struggle to tell whether an approaching block is 0.4 m in front of the blade or already past it. Meanwhile, real end-to-end delay combines Windows audio buffering (15–40 ms), Wi-Fi UDP (2–10 ms), IMU smoothing (10 ms), and display vsync.
- **Risk:** Players will swing early or late and perceive the game as laggy even when UDP is fast.
- **Direction:** Pair the 3D hit-plane frame and floor rails with per-block arrival cues (such as a converging target ring on the hit plane as `note_time - song_time` approaches `0`). Add an interactive swing/tap-to-beat calibration tool (8–12 beats computing median offset in ms, plus `±5 ms` nudge) saved in `user://settings.cfg`, with separate offsets or clear labeling for phone vs. mouse.

### 5. Scene Decoupling, Frame Budget, and Audio Mixing
Currently `main.gd` owns the camera, HUD, drone, bolts, and room directly; `room.gd` enables SSAO, SSR, and 6 dynamic `OmniLight3D`s; `main.gd` allocates a new `CPUParticles3D` per hit; and `sfx.gd` plays a loud 90 Hz saber hum on the `Master` bus.
- **Risk:** Adding Song Select, Calibration, Neon Tunnel, Rhythm Mode, and Pause onto `main.gd` will create a fragile god-script. Per-hit particle allocation and SSR/SSAO in the neon tunnel will cause frame spikes during fast note streams, and the continuous 90 Hz hum will clash with music.
- **Direction:** Refactor `main.gd` into a thin router owning persistent services (`MotionLink`, `Saber`, `Sfx`, `Camera3D`, `SettingsStore`). Separate `TrainingBayArena` (bright bay, skippable tutorial) and `NeonTunnelArena` (dark tunnel, no SSAO/SSR, shader-driven beat pulses, pooled blocks and sparks). Split audio into `Music` and `SFX` buses and duck saber hum during Rhythm Mode. Keep the existing 36-byte UDP protocol unchanged so no Android APK update is required for v1.

### 6. Observability and Testing
- Add a toggleable `F3` debug overlay showing `song_time` vs. audio playback position, output latency, user offset, UDP rate/jitter, and the last cut's `{timing_ms, swing_speed, angle_err_deg, result}`.
- Extend the existing `--autoplay` CLI flag to play Rhythm Mode automatically for repeatable timing and collision regression checks.

## Goals vs. Non-Goals

* **In-Scope Goals:**
  * Single-hand 3-DOF phone (UDP) and mouse-fallback Beat Saber-style rhythm gameplay.
  * 8-direction arrow blocks and any-direction dot blocks on a single difficulty tier per song, with minimum swing-speed and cut-angle scoring.
  * Dark beat-reactive neon tunnel arena with a 3D hit-plane indicator and block arrival cues.
  * Existing sci-fi drone bay retained as a short, skippable tutorial.
  * Song-select screen, live combo/accuracy ring HUD, pause/retry flow (with resume countdown), and interactive audio/input offset calibration.
  * Bundled starter tracks (2–3 original/synthesized `.ogg` tracks in Beat Saber `OneSaber` format) plus runtime loading of local `songs/` Beat Saber v2/v3 `OneSaber` folders.
  * Zero breaking changes to the existing Android 36-byte UDP wire protocol.

* **Out-of-Scope Non-Goals:**
  * Dual-phone / two-saber red-and-blue gameplay (deferred past v1).
  * Bundling copyrighted commercial music.
  * Beat Saber v4 schema, bombs, crouch/dodge walls, arcs, chains, and Noodle/Mapping Extensions.
  * Multiple difficulty selectors per song in v1 (one selected difficulty per track).
  * In-game beatmap editor or online leaderboards.
  * Android companion app protocol changes or new APK features.

## Alternatives Weighed

* **Bundling copyrighted popular songs:** Rejected due to copyright/licensing constraints; replaced with local Beat Saber `OneSaber` folder import plus bundled original starter tracks.
* **Purely procedural/auto-generated charts from arbitrary MP3s:** Rejected for v1 because automated onset detection produces weak directional patterns compared to authored `OneSaber` charts.
* **Keeping the bright white sci-fi room for rhythm mode:** Rejected because high ambient brightness and ceiling bloom reduce contrast against glowing directional arrows and the hit-plane indicator; kept strictly for the skippable drone tutorial.
* **Driving note positions from frame `delta` and keeping `Engine.time_scale` hitstop:** Rejected because both cause audio/visual desync in a rhythm game; replaced with an audio-clock `SongConductor`.
* **Changing the Android UDP packet format for pause/rhythm controls:** Rejected to avoid breaking existing installed APKs; existing `recenter` and `ability_held` inputs are sufficient.

## Key Decisions & Staging for Next Steps

* **Resolved:**
  * One phone (3-DOF) + mouse fallback; keep the 36-byte UDP protocol unchanged.
  * Dark beat-reactive neon tunnel for Rhythm Mode; existing sci-fi drone bay for a short skippable tutorial.
  * Audio-clock `SongConductor` with interactive millisecond offset calibration and separate `Music`/`SFX` buses.
  * Support Beat Saber v2/v3 `Info.dat` + `OneSaber` `.dat` + `.ogg`/`.egg` for both bundled starter tracks and local `songs/` folders.
* **Open Decisions Before `/egm-draft`:**
  1. **Scoring formula:** Use Beat Saber's 115-point breakdown or a 3-DOF-native formula (`cut_angle + swing_speed + timing`) since 3-DOF cannot measure lateral center-cut offset independently of wrist angle?
  2. **Fail condition:** Drain an energy/health bar on misses (with fail screen) or let players finish every song and grade by final accuracy/rank (`S / A / B / C`)?
  3. **Tutorial entry flow:** Auto-launch the drone tutorial only on first run (with an immediate "Skip to Songs" button) or make it an optional button on Song Select?
  4. **Starter tracks:** Generate 2–3 original synth-wave `.ogg` starter tracks via a build script in the repo (self-contained, no external downloads) with authored `OneSaber` charts?
