extends Node
## Procedurally synthesised saber audio routed to the SFX bus:
## looping hum + swing whoosh (ducked in Rhythm Mode), plus slice / clash / blaster / metronome sounds.

const RATE := 22050

var streams: Dictionary = {}
var rhythm_duck := false

var _hum: AudioStreamPlayer
var _swing: AudioStreamPlayer
var _pool: Array[AudioStreamPlayer] = []
var _pool_i := 0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 1234
	streams["hum"] = _wav(_gen_hum(), true)
	streams["swing"] = _wav(_gen_swing(), true)
	streams["ignite"] = _wav(_gen_sweep(0.55, 40.0, 130.0, true), false)
	streams["retract"] = _wav(_gen_sweep(0.4, 130.0, 35.0, false), false)
	streams["clash"] = _wav(_gen_clash(0.3, false), false)
	streams["deflect"] = _wav(_gen_clash(0.45, true), false)
	streams["slice_good"] = _wav(_gen_slice(true), false)
	streams["slice_bad"] = _wav(_gen_slice(false), false)
	streams["metronome"] = _wav(_gen_metronome(), false)
	streams["fire"] = _wav(_gen_fire(), false)
	streams["charge"] = _wav(_gen_charge(), false)
	streams["hit"] = _wav(_gen_hit(), false)
	streams["explode"] = _wav(_gen_explode(), false)
	streams["ui"] = _wav(_gen_ui(), false)

	_hum = AudioStreamPlayer.new()
	_hum.stream = streams["hum"]
	_hum.bus = &"SFX"
	_hum.volume_db = -80.0
	add_child(_hum)
	_hum.play()

	_swing = AudioStreamPlayer.new()
	_swing.stream = streams["swing"]
	_swing.bus = &"SFX"
	_swing.volume_db = -80.0
	add_child(_swing)
	_swing.play()

	for i in 16:
		var p := AudioStreamPlayer.new()
		p.bus = &"SFX"
		add_child(p)
		_pool.append(p)


func set_rhythm_mode(enabled: bool) -> void:
	rhythm_duck = enabled


func update_hum(swing_speed: float, extension: float) -> void:
	var hum_gain := 0.015 if rhythm_duck else 0.32
	var swing_gain := 0.12 if rhythm_duck else 0.9
	_hum.volume_db = linear_to_db(hum_gain * extension + 0.0001)
	_hum.pitch_scale = 1.0 + minf(swing_speed, 20.0) * 0.012
	var s := clampf((swing_speed - 1.5) / 10.0, 0.0, 1.0)
	_swing.volume_db = linear_to_db(s * swing_gain * extension + 0.0001)
	_swing.pitch_scale = 0.8 + s * 0.7


func play(sound: String, pos: Variant = null, volume_db := 0.0, pitch := 1.0) -> void:
	if not streams.has(sound):
		return
	if pos is Vector3:
		var p3 := AudioStreamPlayer3D.new()
		p3.stream = streams[sound]
		p3.bus = &"SFX"
		p3.volume_db = volume_db
		p3.pitch_scale = pitch
		p3.unit_size = 6.0
		var parent := get_parent() as Node3D
		parent.add_child(p3)
		p3.global_position = pos
		p3.finished.connect(p3.queue_free)
		p3.play()
	else:
		var p := _pool[_pool_i]
		_pool_i = (_pool_i + 1) % _pool.size()
		p.stream = streams[sound]
		p.volume_db = volume_db
		p.pitch_scale = pitch
		p.play()


func _wav(samples: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = samples.size()
	return w


func _noise() -> float:
	return _rng.randf_range(-1.0, 1.0)


func _buf(seconds: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(RATE * seconds))
	return out


func _gen_hum() -> PackedFloat32Array:
	var out := _buf(1.0)
	var lp := 0.0
	for i in out.size():
		var t := float(i) / RATE
		var s := 0.55 * sin(TAU * 90.0 * t) + 0.3 * sin(TAU * 93.0 * t) + 0.18 * sin(TAU * 180.0 * t) + 0.08 * sin(TAU * 270.0 * t)
		lp += (_noise() - lp) * 0.05
		out[i] = (s + lp * 0.25) * 0.5
	return out


func _gen_swing() -> PackedFloat32Array:
	var out := _buf(1.0)
	var lp := 0.0
	for i in out.size():
		var t := float(i) / RATE
		var buzz := sin(TAU * 120.0 * t + 1.5 * sin(TAU * 6.0 * t))
		lp += (_noise() - lp) * 0.12
		out[i] = (buzz * 0.35 + lp * 1.2) * 0.6
	return out


func _gen_slice(good: bool) -> PackedFloat32Array:
	# Warm, smooth Beat Saber-style sub-bass boom + silky plasma air whoosh (NO click, NO tik, NO laser chirp)
	var dur := 0.19 if good else 0.14
	var out := _buf(dur)
	var lp1 := 0.0
	var lp2 := 0.0
	var phase := 0.0
	for i in out.size():
		var t := float(i) / RATE
		var n := _noise()
		if good:
			# Smooth 10 ms ramp-in eliminates any harsh "tik/click" transient
			var attack := minf(1.0, t / 0.010)
			# Deep warm cinematic bass drum/beat punch (76 -> 42 Hz)
			var f := 42.0 + 34.0 * exp(-t * 30.0)
			phase += TAU * f / RATE
			var boom := sin(phase) * attack * exp(-t * 17.0) * 0.95
			# Silky band-limited plasma whoosh (soft low-mid air, zero high-frequency click)
			lp1 += (n - lp1) * 0.14
			lp2 += (lp1 - lp2) * 0.14
			var whoosh := lp2 * attack * exp(-t * 14.0) * 0.85
			out[i] = tanh((boom + whoosh) * 1.15) * 0.82
		else:
			# Very soft, muted low whiff (no click, no buzz)
			var attack := minf(1.0, t / 0.012)
			lp1 += (n - lp1) * 0.06
			out[i] = tanh(lp1 * attack * exp(-t * 18.0) * 0.7) * 0.55
	return out


func _gen_metronome() -> PackedFloat32Array:
	var out := _buf(0.06)
	for i in out.size():
		var t := float(i) / RATE
		out[i] = (sin(TAU * 1100.0 * t) + 0.5 * sin(TAU * 2200.0 * t)) * exp(-t * 75.0) * 0.6
	return out


func _gen_sweep(dur: float, f0: float, f1: float, up: bool) -> PackedFloat32Array:
	var out := _buf(dur)
	var phase := 0.0
	var lp := 0.0
	for i in out.size():
		var t := float(i) / RATE
		var k := t / dur
		var f := lerpf(f0, f1, k * k * (3.0 - 2.0 * k))
		phase += TAU * f / RATE
		var env := minf(1.0, t / 0.03) * (1.0 - 0.4 * k) if up else pow(1.0 - k, 1.5)
		lp += (_noise() - lp) * 0.3
		var s := (sin(phase) + 0.5 * sin(2.0 * phase) + 0.25 * sin(3.0 * phase)) * 0.45 * env
		s += lp * 0.7 * exp(-t * 12.0)
		out[i] = tanh(s * 1.2) * 0.8
	return out


func _gen_clash(dur: float, zing: bool) -> PackedFloat32Array:
	var out := _buf(dur)
	var lp := 0.0
	var phase := 0.0
	for i in out.size():
		var t := float(i) / RATE
		lp += (_noise() - lp) * 0.5
		var s := lp * exp(-t * 20.0) * 0.9 + sin(TAU * 1900.0 * t) * exp(-t * 35.0) * 0.35 + sin(TAU * 240.0 * t) * exp(-t * 12.0) * 0.35
		if zing:
			var f := 900.0 + 2600.0 * exp(-t * 9.0)
			phase += TAU * f / RATE
			s += sin(phase) * exp(-t * 6.0) * 0.3
		out[i] = tanh(s * 1.3) * 0.8
	return out


func _gen_fire() -> PackedFloat32Array:
	var out := _buf(0.3)
	var phase := 0.0
	for i in out.size():
		var t := float(i) / RATE
		var f := 250.0 + 1700.0 * exp(-t * 10.0)
		phase += TAU * f / RATE
		out[i] = tanh(3.0 * sin(phase)) * exp(-t * 7.0) * 0.4
	return out


func _gen_charge() -> PackedFloat32Array:
	var dur := 0.45
	var out := _buf(dur)
	var phase := 0.0
	for i in out.size():
		var t := float(i) / RATE
		var k := t / dur
		phase += TAU * (500.0 + 1100.0 * k) / RATE
		var trem := 0.6 + 0.4 * sin(TAU * 28.0 * t)
		out[i] = sin(phase) * k * trem * 0.3
	return out


func _gen_hit() -> PackedFloat32Array:
	var out := _buf(0.5)
	var phase := 0.0
	var lp := 0.0
	for i in out.size():
		var t := float(i) / RATE
		phase += TAU * (45.0 + 65.0 * exp(-t * 12.0)) / RATE
		lp += (_noise() - lp) * 0.2
		out[i] = tanh(sin(phase) * exp(-t * 6.0) * 0.9 + lp * exp(-t * 14.0) * 0.8) * 0.85
	return out


func _gen_explode() -> PackedFloat32Array:
	var dur := 1.1
	var out := _buf(dur)
	var lp := 0.0
	for i in out.size():
		var t := float(i) / RATE
		var c := lerpf(0.6, 0.03, t / dur)
		lp += (_noise() - lp) * c
		var s := lp * exp(-t * 2.5) * 1.4 + sin(TAU * 42.0 * t) * exp(-t * 3.0) * 0.5
		out[i] = tanh(s) * 0.85
	return out


func _gen_ui() -> PackedFloat32Array:
	var out := _buf(0.09)
	for i in out.size():
		var t := float(i) / RATE
		out[i] = sin(TAU * 1400.0 * t) * exp(-t * 50.0) * 0.4
	return out
