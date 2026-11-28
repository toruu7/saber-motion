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

  /** True once the user typed an IP and pressed Connect; discovery then won't override it. */
  private var manualPinned = false

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    enableEdgeToEdge()
    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    prefs = getSharedPreferences("hilt", MODE_PRIVATE)
    streamer = MotionStreamer(this, this)
    ui.value = ui.value.copy(
      ipInput = prefs.getString("ip", "") ?: "",
      sensorOk = streamer.hasOrientationSensor,
    )

    setContent {
      SaberHiltTheme(darkTheme = true) {
        HiltScreen(
          state = ui.value,
          onIpChange = { ui.value = ui.value.copy(ipInput = it.trim()) },
          onConnect = ::connectManual,
          onRecenter = {
            streamer.recenter()
            streamer.vibrate(120, 15)
          },
          onToggleBlade = {
            streamer.bladeOn = !streamer.bladeOn
            ui.value = ui.value.copy(bladeOn = streamer.bladeOn)
            streamer.vibrate(200, 30)
          },
          onAbility = { held -> streamer.abilityHeld = held },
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
    streamer.target = InetSocketAddress(ip, MotionStreamer.GAME_PORT)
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
