# Saber Motion: Realistic Saber Physics & Waveform Haptics

* **Author:** muhtadeetaron
* **Date:** 2026-11-28

## Overview

Saber Motion currently moves the lightsaber hilt with a 4-line static rotation blend (`_swing_arm_hand` in `main.gd`), ignores forward thrusts and side reaches, gives the blade no physical recoil or flex on fast swings/impacts, and plays uniform single-pulse vibrations on Android.

This upgrade adds realistic weapon weight, natural arm reach, spring-damped thrusts/side reaches, and multi-stage haptic waveforms using only the phone's built-in sensors (no camera), while keeping rhythm hit detection 100% rigid and 1:1 with the player's wrist.

## Analysis

### 1. Strict Separation of Logical Hitbox vs. Visual Weight
All six review lenses flagged the same core hazard: `rhythm_mode.gd` computes `_blade_hit_plane_xy`, the 6-frame swipe vector (`_plane_hist`), and 3D swept collision (`base_now`/`tip_now`) directly from `saber.position` and `saber.quaternion`.
- **Risk:** Applying impact recoil or blade flex directly to `Saber`'s root transform shifts the collision segment during fast consecutive notes, causing phantom misses and `WRONG DIR` errors.
- **Design:** Keep `Saber`'s root transform and collision sweep strictly 1:1 with the logical arm pose. Mount all hilt and blade meshes under a child `_visual_rig: Node3D` that applies:
  - Short, critically damped impact recoil (settling in `< 75 ms` and immediately yielding on reverse swings) triggered distinctly for clean slices, bad cuts, and drone deflections.
  - Quadratic shader-driven blade flex (`core.gdshader` / `glow.gdshader` using the existing `rings = 6` capsule geometry) driven by angular swing velocity—zero hitbox lag.

### 2. Biomechanical Arm Model & Bounded Linear-Acceleration Reaches
- **Wrist-Roll Orbit Bug:** Currently `_swing_arm_hand` slerps the full quaternion `q` into the shoulder (`0.24`) and elbow (`0.62`), so twisting your wrist in place orbits the hilt sideways. Decomposing `q` into swing + twist and feeding only the swing component (attenuated roll) into the shoulder/elbow keeps wrist twists natural.
- **Centripetal Contamination & Drift:** Fast Beat Saber wrist flicks (`8–20 rad/s`) create `15–50 m/s²` of centripetal/tangential acceleration at the phone IMU. Double-integrating raw `TYPE_LINEAR_ACCELERATION` drifts off-screen and triggers phantom lunges during normal cuts.
- **Hit-Plane Ray Jump:** Default hand sits near `z ≈ -0.56` with `HIT_PLANE_Z = -1.05`. If forward thrust pushes `base_now.z` past `-1.05`, `_blade_hit_plane_xy` flips sign and snaps the aim dot.
- **Design:** Extract a per-hand `SwingArmModel` (`swing_arm_model.gd`, one instance per phone) that:
  - Consumes `(q, gyro, lin_accel_local, dt)` and resets cleanly on `RE-CENTER`, disconnect, and pause.
  - Rotates device-frame linear acceleration into recentered world space (`q * accel_godot`), rejects `NaN`/`Inf`, applies a deadzone, and strongly attenuates acceleration whenever `gyro.length()` is high (rejecting centripetal spin spikes).
  - Feeds the filtered impulse into a critically damped spring-return offset clamped to `±0.18 m` lateral/vertical and `+0.22 m` forward thrust (guaranteed to keep `base_now.z` safely behind `HIT_PLANE_Z`).

### 3. Backward-Compatible UDP Protocol (36B v1 / 48B v2)
- **Risk:** Expanding the phone-to-PC packet from 36 to 48 bytes (`+ float32[3]` linear acceleration) will break mixed dual-phone sessions (one old APK, one new APK) or crash budget phones where `Sensor.TYPE_LINEAR_ACCELERATION` returns `null`. Also, `MotionStreamer.kt`'s `onSensorChanged` currently treats any non-gyroscope event as the rotation vector—adding a third sensor without an explicit `when (event.sensor.type)` switch would corrupt `quat`.
- **Design:**
  - Keep bytes `0..35` byte-for-byte identical. Append `accel_x, accel_y, accel_z` in bytes `36..47` when `TYPE_LINEAR_ACCELERATION` is available (otherwise send `0.0f` or 36-byte v1).
  - Make `motion_link.gd` length-tolerant per phone channel (`pkt.size() >= 48` decodes linear accel; `36..47` defaults to `Vector3.ZERO`) and extract a typed `PhoneChannel` helper so P1 and P2 share one code path.
  - Keep the 8-byte PC-to-phone feedback packet format unchanged (already carries `event`, `intensity`, `duration_ms`), adding semantic event IDs (`6 = ARC_TICK`) that v1 APKs safely handle as a short pulse.

### 4. Prioritized Waveform Haptics Without Binder IPC Thrash
- **Risk:** Streaming continuous swing rumble over UDP at 60–120 Hz saturates Android's `VibratorManagerService` Binder IPC, causes audible clicking on LRA motors, risks stuck vibrations if a stop packet drops, and blasts 100% harsh buzzes on ERM phones where `hasAmplitudeControl() == false`. Additionally, calling `vibrate()` outside `try/catch` in `MotionStreamer.kt`'s `receiveLoop()` can kill the feedback thread on `IllegalArgumentException`.
- **Design:** Extract a thread-safe `HapticEngine.kt` on Android:
  - **Event waveforms (from PC UDP):**
    - `IGNITE` (rising plasma power-up ramp)
    - `SLASH` (crisp high-amplitude crunch + short kinetic tail, scaled by cut score/speed)
    - `DEFLECT` (sharp clash snap + ring decay)
    - `BLOCK / BAD_CUT` (dull double-thud)
    - `PLAYER_HIT / MISS` (deep heavy drop)
    - `ARC_TICK` (subtle low-priority micro-pulse during melody arc glides)
  - **Local on-device swing weight:** Computed directly in Kotlin from local `gyro` speed (zero UDP latency/traffic), gated behind `hasAmplitudeControl()`, rate-limited to `≤ 15 Hz`, and assigned the **lowest priority** so any slice or miss immediately preempts it.
  - **Preemption & Safety:** Synchronize `(activePriority, activeUntilMs)` across UI and network threads; allow `newPriority >= activePriority` to preempt so rapid 6–8 NPS slash streams never drop impacts; wrap all vibrator calls in `try/catch`; fall back to timing-only waveforms when `!hasAmplitudeControl()`; call `vibrator.cancel()` on `onPause()` and disconnect.

### 5. Observability
- Add `pkt_sz` (36B/48B), live world `lin_accel` magnitude, and clamped spring `reach_off` to Godot's `F3` debug HUD.
- Log `hasAmplitudeControl()` and `hasLinearAccel` on Android startup and show linear-accel status in the phone UI.

## Goals vs. Non-Goals

* **In-Scope Goals:**
  * Per-hand `SwingArmModel` with swing-twist wrist-roll isolation and spring-damped linear-acceleration thrusts/side reaches (clamped behind `HIT_PLANE_Z`).
  * Strict logical vs. visual split in `Saber` (`_visual_rig` for `< 75 ms` impact recoil + velocity-driven shader blade flex; zero collision lag).
  * Backward-compatible 36B/48B UDP protocol with `TYPE_LINEAR_ACCELERATION` in `MotionStreamer.kt` and `PhoneChannel` refactor in `motion_link.gd`.
  * Thread-safe `HapticEngine.kt` on Android with prioritized `VibrationEffect.createWaveform` patterns, ERM/non-amplitude fallbacks, and local gyro-driven swing-weight texture.
  * Updated debug APK built and installed to connected Android device(s).

* **Out-of-Scope Non-Goals:**
  * Camera/webcam-based 6-DOF hand tracking.
  * Unbounded double-integration positional tracking from IMU.
  * Full-body/inverse-kinematics avatar rendering.
  * Streaming continuous rumble waveforms over UDP from PC to phone.

## Alternatives Weighed

* **Full 3-joint IK solver for shoulder/elbow/wrist:** Rejected because a single hand IMU is mathematically underdetermined for independent joint angles and adds tuning lag; replaced with swing-twist rotational split + bounded spring reach.
* **Driving hitbox position directly from double-integrated accelerometer:** Rejected because MEMS sensor noise and 15–50 m/s² centripetal swing spikes cause rapid drift and phantom lunges; replaced with gyro-gated, spring-damped impulse offsets clamped to `±18–22 cm`.
* **Streaming continuous swing rumble over UDP from Godot:** Rejected due to Android Binder IPC throttling, Wi-Fi jitter, and stuck-motor risk on dropped packets; replaced with local on-device gyro rumble (lowest priority, amplitude-capable phones only) + discrete UDP event triggers.
* **Applying visual recoil directly to `Saber` root node:** Rejected because it corrupts `_plane_hist` and swept collision during fast note streams; isolated to `_visual_rig` + blade vertex shader.

## Key Decisions & Staging for Next Steps

* **Resolved:**
  * Keep rhythm collision 100% 1:1; confine recoil and blade flex strictly to `_visual_rig` and blade shaders.
  * Use additive 48-byte UDP packet (v1 36-byte legacy compatible per phone channel).
  * Keep continuous swing-weight rumble local on Android (gated by `hasAmplitudeControl()`, lowest priority, with an On/Off toggle on the phone screen) and drive impact waveforms from the existing 8-byte UDP feedback packet via `HapticEngine.kt`.
  * Enable linear-acceleration thrusts/side reaches by default with a toggle in Pause/Settings.
