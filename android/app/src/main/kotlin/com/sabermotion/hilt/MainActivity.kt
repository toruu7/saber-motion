package com.sabermotion.hilt

import android.content.SharedPreferences
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.mutableStateOf
import com.sabermotion.hilt.ui.HiltScreen
import com.sabermotion.hilt.ui.UiState
import com.sabermotion.hilt.ui.theme.SaberHiltTheme
import java.net.InetSocketAddress

class MainActivity : ComponentActivity(), MotionStreamer.Listener {

  private lateinit var streamer: MotionStreamer
  private lateinit var prefs: SharedPreferences
  private val ui = mutableStateOf(UiState())

  private var manualPinned = false

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    enableEdgeToEdge()
    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    prefs = getSharedPreferences("hilt", MODE_PRIVATE)
    streamer = MotionStreamer(this, this)
    val rumbleOn = prefs.getBoolean("rumble", true)
    streamer.haptics.rumbleEnabled = rumbleOn
    ui.value = ui.value.copy(
      ipInput = prefs.getString("ip", "") ?: "",
      sensorOk = streamer.hasOrientationSensor,
      hasLinearAccel = streamer.hasLinearAccelSensor,
      rumbleOn = rumbleOn,
    )

    setContent {
      SaberHiltTheme(darkTheme = true) {
        HiltScreen(
          state = ui.value,
          onIpChange = { ui.value = ui.value.copy(ipInput = it.trim()) },
          onConnect = ::connectManual,
          onRecenter = {
            streamer.recenter()
            streamer.haptics.playUiTap(140, 16)
          },
          onToggleBlade = {
            streamer.bladeOn = !streamer.bladeOn
            ui.value = ui.value.copy(bladeOn = streamer.bladeOn)
            streamer.haptics.playEvent(HapticEngine.EVENT_IGNITE, 220, 80)
          },
          onAbility = { held -> streamer.abilityHeld = held },
          onToggleRumble = {
            val next = !ui.value.rumbleOn
            streamer.haptics.rumbleEnabled = next
            prefs.edit().putBoolean("rumble", next).apply()
            ui.value = ui.value.copy(rumbleOn = next)
            streamer.haptics.playUiTap(120, 14)
          },
        )
      }
    }
  }

  override fun onResume() {
    super.onResume()
    streamer.start()
  }

  override fun onPause() {
    streamer.stop()
    super.onPause()
  }

  private fun connectManual() {
    val ip = ui.value.ipInput
    if (ip.isBlank()) return
    manualPinned = true
    prefs.edit().putString("ip", ip).apply()
    Thread {
      val addr = InetSocketAddress(ip, MotionStreamer.GAME_PORT)
      streamer.target = addr
    }.start()
    ui.value = ui.value.copy(target = ip)
  }

  override fun onDiscovered(host: String, port: Int) {
    ui.value = ui.value.copy(discovered = host)
    if (!manualPinned && ui.value.target != host) {
      streamer.target = InetSocketAddress(host, port)
      ui.value = ui.value.copy(target = host, ipInput = host)
    }
  }

  override fun onStats(sendRateHz: Int, linked: Boolean) {
    ui.value = ui.value.copy(rateHz = sendRateHz, linked = linked)
  }
}
