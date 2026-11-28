package com.sabermotion.hilt.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

data class UiState(
  val target: String? = null,
  val linked: Boolean = false,
  val rateHz: Int = 0,
  val discovered: String? = null,
  val ipInput: String = "",
  val bladeOn: Boolean = true,
  val sensorOk: Boolean = true,
  val hasLinearAccel: Boolean = false,
  val rumbleOn: Boolean = true,
)

private val Bg = Color(0xFF05070B)
private val Cyan = Color(0xFF39C8FF)
private val Amber = Color(0xFFFFB238)
private val Green = Color(0xFF3DFF8F)
private val Dim = Color(0xFF8A94A6)

@Composable
fun HiltScreen(
  state: UiState,
  onIpChange: (String) -> Unit,
  onConnect: () -> Unit,
  onRecenter: () -> Unit,
  onToggleBlade: () -> Unit,
  onAbility: (Boolean) -> Unit,
  onToggleRumble: () -> Unit,
) {
  Column(
    modifier = Modifier
      .fillMaxSize()
      .background(Bg)
      .systemBarsPadding()
      .padding(horizontal = 20.dp, vertical = 12.dp),
    horizontalAlignment = Alignment.CenterHorizontally,
  ) {
    // Header + link status
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
      Text("SABER HILT", color = Cyan, fontSize = 22.sp, fontWeight = FontWeight.Black, letterSpacing = 4.sp)
      Spacer(Modifier.weight(1f))
      val (dot, label) = when {
        !state.sensorOk -> Color.Red to "NO SENSOR"
        state.linked -> Green to "LINKED"
        state.target != null -> Amber to "SENDING"
        else -> Dim to "SEARCHING"
      }
      Box(Modifier.size(10.dp).clip(CircleShape).background(dot))
      Spacer(Modifier.width(8.dp))
      Text(label, color = dot, fontSize = 13.sp, fontWeight = FontWeight.Bold)
    }
    Spacer(Modifier.height(6.dp))
    val accelTag = if (state.hasLinearAccel) " · 6D Thrust" else ""
    val detail = when {
      !state.sensorOk -> "This phone has no rotation-vector sensor."
      state.target == null -> "Looking for the PC game on this Wi-Fi…"
      state.linked -> "PC ${state.target} · ${state.rateHz} Hz$accelTag"
      else -> "Streaming to ${state.target} · ${state.rateHz} Hz · waiting for PC reply"
    }
    Text(detail, color = Dim, fontSize = 13.sp, modifier = Modifier.fillMaxWidth())

    Spacer(Modifier.height(10.dp))
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
      Button(
        onClick = onToggleRumble,
        colors = ButtonDefaults.buttonColors(
          containerColor = if (state.rumbleOn) Cyan.copy(alpha = 0.25f) else Color(0xFF141A24),
          contentColor = if (state.rumbleOn) Cyan else Dim,
        ),
      ) {
        Text(if (state.rumbleOn) "SWING RUMBLE: ON" else "SWING RUMBLE: OFF", fontSize = 12.sp, fontWeight = FontWeight.Bold)
      }
    }

    Spacer(Modifier.height(12.dp))
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
      OutlinedTextField(
        value = state.ipInput,
        onValueChange = onIpChange,
        singleLine = true,
        label = { Text("PC IP (auto)") },
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri),
        colors = OutlinedTextFieldDefaults.colors(
          focusedTextColor = Color.White,
          unfocusedTextColor = Color.White,
          focusedBorderColor = Cyan,
          unfocusedBorderColor = Dim,
          focusedLabelColor = Cyan,
          unfocusedLabelColor = Dim,
        ),
        modifier = Modifier.weight(1f),
      )
      Spacer(Modifier.width(10.dp))
      Button(onClick = onConnect, colors = ButtonDefaults.buttonColors(containerColor = Cyan, contentColor = Bg)) {
        Text("Connect", fontWeight = FontWeight.Bold)
      }
    }

    Spacer(Modifier.weight(1f))

    Row(horizontalArrangement = Arrangement.spacedBy(36.dp), verticalAlignment = Alignment.CenterVertically) {
      RoundButton(
        label = if (state.bladeOn) "RETRACT" else "IGNITE",
        size = 104.dp,
        color = Cyan,
        filled = state.bladeOn,
        onPress = onToggleBlade,
      )
      HoldButton(label = "FORCE", size = 104.dp, color = Amber, onHold = onAbility)
    }
    Spacer(Modifier.height(28.dp))
    RoundButton(label = "RE-CENTER", size = 190.dp, color = Cyan, filled = false, onPress = onRecenter, big = true)
    Spacer(Modifier.height(20.dp))
    Text(
      "Hold the phone like a hilt — the top edge is the blade.\nPoint it at the screen and tap RE-CENTER.",
      color = Dim,
      fontSize = 13.sp,
      textAlign = TextAlign.Center,
    )
    Spacer(Modifier.height(8.dp))
  }
}

@Composable
private fun RoundButton(
  label: String,
  size: Dp,
  color: Color,
  filled: Boolean,
  onPress: () -> Unit,
  big: Boolean = false,
) {
  var pressed by remember { mutableStateOf(false) }
  val bg = when {
    pressed -> color.copy(alpha = 0.55f)
    filled -> color.copy(alpha = 0.28f)
    else -> Color(0xFF0E141E)
  }
  Box(
    contentAlignment = Alignment.Center,
    modifier = Modifier
      .size(size)
      .clip(CircleShape)
      .background(bg)
      .border(if (big) 4.dp else 2.dp, color, CircleShape)
      .pointerInput(onPress) {
        detectTapGestures(onPress = {
          pressed = true
          onPress() // fire on touch-down for minimum latency
          tryAwaitRelease()
          pressed = false
        })
      },
  ) {
    Text(label, color = Color.White, fontWeight = FontWeight.Black, fontSize = if (big) 22.sp else 14.sp, letterSpacing = 2.sp)
  }
}

@Composable
private fun HoldButton(label: String, size: Dp, color: Color, onHold: (Boolean) -> Unit) {
  var held by remember { mutableStateOf(false) }
  Box(
    contentAlignment = Alignment.Center,
    modifier = Modifier
      .size(size)
      .clip(CircleShape)
      .background(if (held) color.copy(alpha = 0.5f) else Color(0xFF0E141E))
      .border(2.dp, color, CircleShape)
      .pointerInput(onHold) {
        detectTapGestures(onPress = {
          held = true
          onHold(true)
          tryAwaitRelease()
          held = false
          onHold(false)
        })
      },
  ) {
    Text(label, color = Color.White, fontWeight = FontWeight.Black, fontSize = 14.sp, letterSpacing = 2.sp)
  }
}
