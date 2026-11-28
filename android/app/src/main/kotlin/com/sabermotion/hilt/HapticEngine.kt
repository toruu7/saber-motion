package com.sabermotion.hilt

import android.content.Context
import android.os.Build
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log
import kotlin.math.roundToInt

/**
 * Thread-safe prioritized haptic synthesizer using Android VibrationEffect waveforms.
 * - Discrete game events (IGNITE, SLASH, DEFLECT, BLOCK, PLAYER_HIT, ARC_TICK) use
 *   multi-stage waveforms with priority preemption (newPriority >= activePriority wins).
 * - Continuous swing-weight rumble runs locally from gyro speed at <= 15 Hz, gated by
 *   hasAmplitudeControl() and assigned priority 0 so impacts always preempt it cleanly.
 */
class HapticEngine(context: Context) {

  companion object {
    private const val TAG = "HapticEngine"

    const val EVENT_HEARTBEAT = 0
    const val EVENT_IGNITE = 1
    const val EVENT_BLOCK = 2
    const val EVENT_DEFLECT = 3
    const val EVENT_PLAYER_HIT = 4
    const val EVENT_SLASH = 5
    const val EVENT_ARC_TICK = 6

    private const val PRIO_RUMBLE = 0
    private const val PRIO_ARC = 1
    private const val PRIO_UI = 2
    private const val PRIO_SLASH = 3
    private const val PRIO_DEFLECT = 4
    private const val PRIO_HEAVY = 5

    private const val RUMBLE_INTERVAL_MS = 70L // ~14 Hz max IPC rate
  }

  private val vibrator: Vibrator =
    if (Build.VERSION.SDK_INT >= 31) {
      (context.applicationContext.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
    } else {
      @Suppress("DEPRECATION")
      context.applicationContext.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
    }

  val hasVibrator: Boolean = vibrator.hasVibrator()
  val hasAmplitude: Boolean = hasVibrator && vibrator.hasAmplitudeControl()

  @Volatile var rumbleEnabled: Boolean = true

  private val lock = Any()
  private var activePriority = -1
  private var activeUntilMs = 0L
  private var lastRumbleMs = 0L

  init {
    Log.i(TAG, "init hasVibrator=$hasVibrator hasAmplitudeControl=$hasAmplitude")
  }

  fun cancel() {
    if (!hasVibrator) return
    synchronized(lock) {
      activePriority = -1
      activeUntilMs = 0L
      try {
        vibrator.cancel()
      } catch (e: Exception) {
        Log.w(TAG, "cancel failed", e)
      }
    }
  }

  fun playUiTap(amplitude: Int = 140, durationMs: Int = 18) {
    playOneShot(PRIO_UI, amplitude, durationMs)
  }

  fun playEvent(event: Int, intensity: Int, durationMs: Int) {
    if (!hasVibrator || event == EVENT_HEARTBEAT) return
    val scale = (intensity.coerceIn(20, 255) / 255f)
    when (event) {
      EVENT_IGNITE -> {
        // Rising plasma power-up ramp
        val timings = longArrayOf(0, 18, 12, 24, 12, 36)
        val amps = intArrayOf(0, amp(70, scale), 0, amp(145, scale), 0, amp(230, scale))
        playWaveform(PRIO_HEAVY, timings, amps, 110L)
      }
      EVENT_SLASH -> {
        // Crisp high-amplitude slice crunch + short kinetic tail
        val timings = longArrayOf(0, 22, 10, 16)
        val amps = intArrayOf(0, amp(255, scale), 0, amp(95, scale))
        playWaveform(PRIO_SLASH, timings, amps, 48L)
      }
      EVENT_DEFLECT -> {
        // Sharp clash snap + resonant ring decay
        val timings = longArrayOf(0, 26, 12, 18, 10, 14)
        val amps = intArrayOf(0, amp(255, scale), 0, amp(165, scale), 0, amp(75, scale))
        playWaveform(PRIO_DEFLECT, timings, amps, 80L)
      }
      EVENT_BLOCK -> {
        // Dull double-thud for bad cut / weak block
        val timings = longArrayOf(0, 20, 18, 28)
        val amps = intArrayOf(0, amp(150, scale), 0, amp(190, scale))
        playWaveform(PRIO_SLASH, timings, amps, 66L)
      }
      EVENT_PLAYER_HIT -> {
        // Deep heavy drop for miss / player hit
        val timings = longArrayOf(0, 55, 20, 65)
        val amps = intArrayOf(0, amp(240, scale), 0, amp(170, scale))
        playWaveform(PRIO_HEAVY, timings, amps, 140L)
      }
      EVENT_ARC_TICK -> {
        // Subtle light glide pulse along melody arcs
        if (hasAmplitude) {
          playOneShot(PRIO_ARC, amp(85, scale), 12)
        } else {
          playOneShot(PRIO_ARC, VibrationEffect.DEFAULT_AMPLITUDE, 10)
        }
      }
      else -> {
        playOneShot(PRIO_UI, intensity.coerceIn(1, 255), durationMs.coerceIn(8, 200))
      }
    }
  }

  /** Local gyro-driven swing weight texture. Only runs on amplitude-capable motors to avoid harsh ERM buzz. */
  fun updateSwingRumble(gyroSpeedRadS: Float, bladeOn: Boolean) {
    if (!hasVibrator || !hasAmplitude || !rumbleEnabled || !bladeOn) return
    if (gyroSpeedRadS < 3.2f) return
    val now = SystemClock.elapsedRealtime()
    if (now - lastRumbleMs < RUMBLE_INTERVAL_MS) return
    val norm = ((gyroSpeedRadS - 3.2f) / 11.0f).coerceIn(0f, 1f)
    val a = (35 + norm * 85f).roundToInt().coerceIn(30, 125)
    synchronized(lock) {
      if (now < activeUntilMs && activePriority > PRIO_RUMBLE) return
      lastRumbleMs = now
      activePriority = PRIO_RUMBLE
      activeUntilMs = now + 55L
      try {
        vibrator.vibrate(VibrationEffect.createOneShot(55L, a))
      } catch (e: Exception) {
        Log.w(TAG, "rumble failed", e)
      }
    }
  }

  private fun amp(base: Int, scale: Float): Int = (base * scale).roundToInt().coerceIn(1, 255)

  private fun playOneShot(priority: Int, amplitude: Int, durationMs: Int) {
    if (!hasVibrator) return
    val now = SystemClock.elapsedRealtime()
    val ms = durationMs.coerceIn(6, 250).toLong()
    val a = if (hasAmplitude) amplitude.coerceIn(1, 255) else VibrationEffect.DEFAULT_AMPLITUDE
    synchronized(lock) {
      if (now < activeUntilMs && priority < activePriority) return
      activePriority = priority
      activeUntilMs = now + ms
      try {
        vibrator.vibrate(VibrationEffect.createOneShot(ms, a))
      } catch (e: Exception) {
        Log.w(TAG, "oneShot failed", e)
      }
    }
  }

  private fun playWaveform(priority: Int, timings: LongArray, amplitudes: IntArray, totalMs: Long) {
    if (!hasVibrator) return
    val now = SystemClock.elapsedRealtime()
    synchronized(lock) {
      if (now < activeUntilMs && priority < activePriority) return
      activePriority = priority
      activeUntilMs = now + totalMs
      try {
        val effect = if (hasAmplitude) {
          VibrationEffect.createWaveform(timings, amplitudes, -1)
        } else {
          VibrationEffect.createWaveform(timings, -1)
        }
        vibrator.vibrate(effect)
      } catch (e: Exception) {
        Log.w(TAG, "waveform failed", e)
      }
    }
  }
}
