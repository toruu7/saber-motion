package com.sabermotion.hilt

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.net.wifi.WifiManager
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetSocketAddress
import java.net.SocketException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.sqrt

/**
 * Streams fused IMU orientation + gyro + linear acceleration + button state to the PC over UDP
 * and delegates haptic feedback + local swing rumble to HapticEngine.
 *
 * Wire format v2 (little-endian), phone -> PC, 48 bytes (first 36 bytes identical to v1):
 *   0  u8   magic 'S' (0x53)
 *   1  u8   type 1 = state
 *   2  u8   recenter counter
 *   3  u8   buttons bitmask: bit0 blade on, bit1 ability held
 *   4  u32  sequence number
 *   8  f32x4 orientation quaternion x, y, z, w (Android sensor frame)
 *   24 f32x3 gyroscope rad/s x, y, z (device frame)
 *   36 f32x3 linear acceleration m/s^2 x, y, z (device frame, gravity removed)
 */
class MotionStreamer(context: Context, private val listener: Listener) : SensorEventListener {

  interface Listener {
    fun onDiscovered(host: String, port: Int)
    fun onStats(sendRateHz: Int, linked: Boolean)
  }

  companion object {
    const val GAME_PORT = 47810
    const val DISCOVERY_PORT = 47811
    private const val MAGIC: Byte = 0x53
    private const val TYPE_STATE: Byte = 1
    private const val TYPE_FEEDBACK: Byte = 2
    private const val STATE_SIZE_V2 = 48
    private const val STATS_INTERVAL_MS = 500L
  }

  private val appContext = context.applicationContext
  private val sensorManager = appContext.getSystemService(Context.SENSOR_SERVICE) as SensorManager
  private val rotationSensor: Sensor? =
    sensorManager.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR)
      ?: sensorManager.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
  private val gyroSensor: Sensor? = sensorManager.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
  private val linAccelSensor: Sensor? = sensorManager.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION)
  val haptics = HapticEngine(appContext)

  private val mainHandler = Handler(Looper.getMainLooper())

  val hasOrientationSensor: Boolean get() = rotationSensor != null
  val hasLinearAccelSensor: Boolean get() = linAccelSensor != null

  @Volatile var target: InetSocketAddress? = null
  @Volatile var bladeOn = true
  @Volatile var abilityHeld = false
  @Volatile private var recenterCount = 0

  private val quat = FloatArray(4) // w, x, y, z
  private val gyro = FloatArray(3)
  private val linAccel = FloatArray(3)
  private var lastAccelTsNs = 0L
  private val packetBytes = ByteArray(STATE_SIZE_V2)
  private val buf: ByteBuffer = ByteBuffer.wrap(packetBytes).order(ByteOrder.LITTLE_ENDIAN)
  private val packet = DatagramPacket(packetBytes, STATE_SIZE_V2)
  private var seq = 0

  @Volatile private var sentCount = 0
  @Volatile private var lastAckMs = 0L
  @Volatile private var running = false

  private var socket: DatagramSocket? = null
  private var discoverySocket: DatagramSocket? = null
  private var sensorThread: HandlerThread? = null
  private var multicastLock: WifiManager.MulticastLock? = null

  private val statsRunnable = object : Runnable {
    override fun run() {
      val n = sentCount
      sentCount = 0
      val linked = SystemClock.elapsedRealtime() - lastAckMs < 1500
      listener.onStats((n * 1000 / STATS_INTERVAL_MS).toInt(), linked)
      if (running) mainHandler.postDelayed(this, STATS_INTERVAL_MS)
    }
  }

  fun recenter() {
    recenterCount = (recenterCount + 1) and 0xFF
  }

  fun start() {
    if (running) return
    running = true
    socket = DatagramSocket()

    val wifi = appContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
    multicastLock = wifi.createMulticastLock("saber-discovery").apply {
      setReferenceCounted(false)
      acquire()
    }

    val thread = HandlerThread("imu", Process.THREAD_PRIORITY_URGENT_DISPLAY).also { it.start() }
    sensorThread = thread
    val handler = Handler(thread.looper)
    rotationSensor?.let { sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_FASTEST, handler) }
    gyroSensor?.let { sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_FASTEST, handler) }
    linAccelSensor?.let { sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_FASTEST, handler) }

    Thread(::receiveLoop, "saber-feedback").apply { isDaemon = true; start() }
    Thread(::discoveryLoop, "saber-discovery").apply { isDaemon = true; start() }
    mainHandler.postDelayed(statsRunnable, STATS_INTERVAL_MS)
  }

  fun stop() {
    if (!running) return
    running = false
    haptics.cancel()
    sensorManager.unregisterListener(this)
    sensorThread?.quitSafely()
    sensorThread = null
    socket?.close()
    socket = null
    discoverySocket?.close()
    discoverySocket = null
    multicastLock?.release()
    multicastLock = null
    mainHandler.removeCallbacks(statsRunnable)
  }

  override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

  override fun onSensorChanged(event: SensorEvent) {
    when (event.sensor.type) {
      Sensor.TYPE_GYROSCOPE -> {
        gyro[0] = event.values[0]
        gyro[1] = event.values[1]
        gyro[2] = event.values[2]
        val spd = sqrt(gyro[0] * gyro[0] + gyro[1] * gyro[1] + gyro[2] * gyro[2])
        haptics.updateSwingRumble(spd, bladeOn)
      }
      Sensor.TYPE_LINEAR_ACCELERATION -> {
        linAccel[0] = event.values[0]
        linAccel[1] = event.values[1]
        linAccel[2] = event.values[2]
        lastAccelTsNs = event.timestamp
      }
      Sensor.TYPE_GAME_ROTATION_VECTOR, Sensor.TYPE_ROTATION_VECTOR -> {
        SensorManager.getQuaternionFromVector(quat, event.values)
        send(event.timestamp)
      }
    }
  }

  private fun send(rotTsNs: Long) {
    val dest = target ?: return
    val s = socket ?: return
    var buttons = 0
    if (bladeOn) buttons = buttons or 1
    if (abilityHeld) buttons = buttons or 2
    // Zero stale linear accel if timestamp skew > 25 ms
    val accelFresh = linAccelSensor != null && kotlin.math.abs(rotTsNs - lastAccelTsNs) < 25_000_000L
    buf.clear()
    buf.put(MAGIC)
    buf.put(TYPE_STATE)
    buf.put(recenterCount.toByte())
    buf.put(buttons.toByte())
    buf.putInt(seq++)
    buf.putFloat(quat[1]) // x
    buf.putFloat(quat[2]) // y
    buf.putFloat(quat[3]) // z
    buf.putFloat(quat[0]) // w
    buf.putFloat(gyro[0])
    buf.putFloat(gyro[1])
    buf.putFloat(gyro[2])
    if (accelFresh) {
      buf.putFloat(linAccel[0])
      buf.putFloat(linAccel[1])
      buf.putFloat(linAccel[2])
    } else {
      buf.putFloat(0f)
      buf.putFloat(0f)
      buf.putFloat(0f)
    }
    try {
      packet.socketAddress = dest
      s.send(packet)
      sentCount++
    } catch (_: Exception) {
      // Network hiccup: drop this frame, the next one is ~5 ms away.
    }
  }

  private fun receiveLoop() {
    val data = ByteArray(64)
    val dp = DatagramPacket(data, data.size)
    while (running) {
      val s = socket ?: break
      try {
        s.receive(dp)
      } catch (_: SocketException) {
        break
      } catch (_: Exception) {
        continue
      }
      if (dp.length >= 5 && data[0] == MAGIC && data[1] == TYPE_FEEDBACK) {
        lastAckMs = SystemClock.elapsedRealtime()
        val event = data[2].toInt() and 0xFF
        val intensity = data[3].toInt() and 0xFF
        val duration = data[4].toInt() and 0xFF
        haptics.playEvent(event, intensity, duration)
      }
    }
  }

  private fun discoveryLoop() {
    try {
      val ds = DatagramSocket(null).apply {
        reuseAddress = true
        broadcast = true
        bind(InetSocketAddress(DISCOVERY_PORT))
      }
      discoverySocket = ds
      val data = ByteArray(64)
      val dp = DatagramPacket(data, data.size)
      while (running) {
        ds.receive(dp)
        if (dp.length >= 10 && String(data, 0, 8, Charsets.US_ASCII) == "SABERPC1") {
          val port = (data[8].toInt() and 0xFF) or ((data[9].toInt() and 0xFF) shl 8)
          val host = dp.address?.hostAddress ?: continue
          mainHandler.post { listener.onDiscovered(host, port) }
        }
      }
    } catch (_: Exception) {
      // Socket closed on stop(), or port unavailable: manual IP entry still works.
    }
  }
}
