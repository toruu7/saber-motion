extends Node3D
## Saber Motion AppShell: owns persistent services (MotionLink, Saber, Sfx, Camera3D,
## SettingsStore, SongLibrary) and routes cleanly between Song Select, Rhythm Mode,
## Skippable Drone Tutorial, and Interactive Latency Calibration.

const MotionLinkScript := preload("res://scripts/motion_link.gd")
const SaberScript := preload("res://scripts/saber.gd")
const SfxScript := preload("res://scripts/sfx.gd")
const SettingsScript := preload("res://scripts/settings_store.gd")
const LibraryScript := preload("res://scripts/song_library.gd")
const RhythmModeScript := preload("res://scripts/rhythm_mode.gd")
const TutorialModeScript := preload("res://scripts/tutorial_mode.gd")
const HudScript := preload("res://scripts/rhythm_hud.gd")

const CAM_POS := Vector3(0.0, 1.6, 0.0)
const HAND_OFFSET := Vector3(0.0, -0.28, -0.45)

enum Screen { SONG_SELECT, RHYTHM, TUTORIAL, CALIBRATE, RESULTS }

var link: MotionLinkScript
var saber: SaberScript
var sfx: SfxScript
var camera: Camera3D
var hud: HudScript
var settings: SettingsScript
var library: LibraryScript

var rhythm: RhythmModeScript
var tutorial: TutorialModeScript
var screen: int = Screen.SONG_SELECT
var selected_song := 0
var autoplay := false

var _force_hold_t := 0.0
var _calib_t := 0.0
var _calib_last_beat := -1
var _calib_pulse := 0.0
var _calib_samples: Array[float] = []
var _calib_swing_armed := true
var _calib_return_to_pause := false


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	autoplay = args.has("--autoplay")

	camera = Camera3D.new()
	camera.fov = 72.0
	camera.near = 0.02
	camera.far = 200.0
	camera.position = CAM_POS
	add_child(camera)
	camera.current = true

	settings = SettingsScript.new()
	settings.load_from_disk()
	library = LibraryScript.new()
	library.rescan()

	link = MotionLinkScript.new()
	link.name = "MotionLink"
	add_child(link)
	sfx = SfxScript.new()
	sfx.name = "Sfx"
	add_child(sfx)
	saber = SaberScript.new()
	saber.name = "Saber"
	add_child(saber)
	hud = HudScript.new()
	add_child(hud)

	link.phone_connected.connect(_on_phone_connected)
	link.phone_disconnected.connect(_on_phone_disconnected)
	link.blade_toggled.connect(_set_blade)

	hud.song_selected.connect(func(i): selected_song = i)
	hud.play_pressed.connect(_start_selected_song)
	hud.tutorial_pressed.connect(_enter_tutorial)
	hud.skip_tutorial_pressed.connect(_enter_song_select)
	hud.calibrate_pressed.connect(func(): _enter_calibrate(screen == Screen.RHYTHM))
	hud.rescan_pressed.connect(_on_rescan)
	hud.resume_pressed.connect(_resume_rhythm)
	hud.retry_pressed.connect(_start_selected_song)
	hud.back_to_songs_pressed.connect(_enter_song_select)
	hud.offset_nudged.connect(_nudge_offset)
	hud.offset_reset.connect(_reset_offset)
	hud.calib_done_pressed.connect(_exit_calibrate)
	hud.volume_changed.connect(_on_volume_changed)

	_set_blade(true)
	_ensure_rhythm_arena()

	if autoplay or args.has("--start"):
		_start_selected_song()
	elif args.has("--tutorial"):
		_enter_tutorial()
	else:
		_enter_song_select()


# ---------------------------------------------------------------- mode routing

func _ensure_rhythm_arena() -> void:
	if tutorial != null:
		tutorial.queue_free()
		tutorial = null
	if rhythm == null:
		rhythm = RhythmModeScript.new()
		add_child(rhythm)
		rhythm.finished.connect(_on_rhythm_finished)
		rhythm.cut_feedback.connect(func(t, c): hud.popup(t, c))


func _enter_song_select() -> void:
	Engine.time_scale = 1.0
	_ensure_rhythm_arena()
	rhythm.stop()
	sfx.set_rhythm_mode(false)
	screen = Screen.SONG_SELECT
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.show_song_select(library.songs, selected_song, library.scan_warnings)


func _on_rescan() -> void:
	library.rescan()
	selected_song = clampi(selected_song, 0, maxi(library.songs.size() - 1, 0))
	sfx.play("ui")
	hud.show_song_select(library.songs, selected_song, library.scan_warnings)


func _start_selected_song() -> void:
	if library.songs.is_empty():
		hud.popup("NO SONGS FOUND", Color(1.0, 0.3, 0.3))
		return
	_ensure_rhythm_arena()
	var s: Dictionary = library.songs[clampi(selected_song, 0, library.songs.size() - 1)]
	var stream := library.load_audio_stream(str(s["audio_path"]))
	if stream == null:
		hud.popup("COULD NOT LOAD AUDIO", Color(1.0, 0.3, 0.3))
		return
	screen = Screen.RHYTHM
	sfx.set_rhythm_mode(true)
	sfx.play("ui")
	if not saber.active:
		_set_blade(true)
	hud.show_rhythm_hud("%s — %s" % [s["title"], s["artist"]])
	rhythm.start(s, stream, settings.get_offset_ms(link.connected))
	if not link.connected and not autoplay:
		Input.mouse_mode = Input.MOUSE_MODE_CONFINED_HIDDEN


func _pause_rhythm() -> void:
	if screen != Screen.RHYTHM or rhythm == null or rhythm.conductor.paused:
		return
	rhythm.conductor.pause_song()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.show_pause(settings.music_vol, settings.sfx_vol)


func _resume_rhythm() -> void:
	if screen != Screen.RHYTHM or rhythm == null:
		return
	hud.hide_pause()
	rhythm.conductor.set_offset_ms(settings.get_offset_ms(link.connected))
	rhythm.conductor.begin_resume_countdown(2.0)
	if not link.connected and not autoplay:
		Input.mouse_mode = Input.MOUSE_MODE_CONFINED_HIDDEN


func _on_rhythm_finished(res: Dictionary) -> void:
	screen = Screen.RESULTS
	sfx.set_rhythm_mode(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.show_results(res)


func _enter_tutorial() -> void:
	if rhythm != null:
		rhythm.stop()
		rhythm.queue_free()
		rhythm = null
	if tutorial != null:
		tutorial.queue_free()
	tutorial = TutorialModeScript.new()
	add_child(tutorial)
	tutorial.progress_changed.connect(hud.update_tutorial_progress)
	tutorial.feedback.connect(func(t, c): hud.popup(t, c))
	tutorial.tutorial_completed.connect(func():
		settings.tutorial_seen = true
		settings.save_to_disk()
		_enter_song_select()
	)
	screen = Screen.TUTORIAL
	sfx.set_rhythm_mode(false)
	sfx.play("ui")
	hud.show_tutorial_hud()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _enter_calibrate(from_pause: bool) -> void:
	_calib_return_to_pause = from_pause
	if from_pause and rhythm != null:
		rhythm.conductor.pause_song()
	else:
		_ensure_rhythm_arena()
		rhythm.stop()
	screen = Screen.CALIBRATE
	_calib_t = 0.0
	_calib_last_beat = -1
	_calib_pulse = 0.0
	_calib_samples.clear()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var mode_name := "Phone" if link.connected else "Mouse"
	hud.show_calibrator(settings.get_offset_ms(link.connected), mode_name)


func _exit_calibrate() -> void:
	if _calib_return_to_pause and rhythm != null and rhythm.conductor.playing:
		screen = Screen.RHYTHM
		hud.show_rhythm_hud("%s — %s" % [rhythm.song["title"], rhythm.song["artist"]])
		hud.show_pause(settings.music_vol, settings.sfx_vol)
	else:
		_enter_song_select()


func _record_calib_tap() -> void:
	var period := 0.5 # 120 BPM
	var phase := fmod(_calib_t, period)
	var err_s := phase if phase < period * 0.5 else (phase - period)
	_calib_samples.append(clampf(-err_s * 1000.0, -250.0, 250.0))
	if _calib_samples.size() >= 8:
		var sorted := _calib_samples.duplicate()
		sorted.sort()
		var median: float = sorted[sorted.size() / 2]
		settings.set_offset_ms(link.connected, median)
		_calib_samples.clear()
		sfx.play("ui")


func _nudge_offset(delta_ms: float) -> void:
	settings.set_offset_ms(link.connected, settings.get_offset_ms(link.connected) + delta_ms)


func _reset_offset() -> void:
	settings.set_offset_ms(link.connected, 0.0)


func _on_volume_changed(mv: float, sv: float) -> void:
	settings.music_vol = mv
	settings.sfx_vol = sv
	settings.save_to_disk()


# ---------------------------------------------------------------- frame loop

func _process(delta: float) -> void:
	var hand_base := CAM_POS + HAND_OFFSET
	var q: Quaternion
	var gyro_spd := 0.0
	if autoplay and screen == Screen.RHYTHM and rhythm != null:
		q = rhythm.autoplay_orientation(delta, hand_base)
	elif link.connected:
		q = link.get_orientation()
		gyro_spd = link.gyro.length()
	else:
		q = _mouse_orientation()

	var hand := hand_base + (q * Vector3.FORWARD) * 0.16
	saber.update_pose(q, hand, delta, gyro_spd)
	sfx.update_hum(saber.swing_speed, saber.extension)

	# Hold phone FORCE button for 0.6s to pause during Rhythm Mode
	if screen == Screen.RHYTHM and link.connected and link.ability_held:
		_force_hold_t += delta
		if _force_hold_t >= 0.6:
			_force_hold_t = 0.0
			_pause_rhythm()
	else:
		_force_hold_t = 0.0

	match screen:
		Screen.SONG_SELECT, Screen.RESULTS:
			if rhythm != null:
				rhythm.tunnel.update_visuals(delta, 0.25 + 0.2 * sin(Time.get_ticks_msec() * 0.004), [], 0.0)
		Screen.RHYTHM:
			rhythm.step(delta, saber, link, sfx, link.connected)
			hud.update_rhythm_hud(rhythm.score, rhythm.combo, rhythm.multiplier(), rhythm.accuracy(), rhythm.rank_letter(), rhythm.progress(), rhythm.conductor.resume_countdown_left())
			hud.set_debug(_debug_text())
		Screen.TUTORIAL:
			tutorial.step(delta, saber, link, sfx)
		Screen.CALIBRATE:
			_step_calibrate(delta)

	hud.set_status(_status_text())


func _step_calibrate(dt: float) -> void:
	_calib_t += dt
	var b := int(floor(_calib_t / 0.5))
	if b != _calib_last_beat:
		_calib_last_beat = b
		_calib_pulse = 1.0
		sfx.play("metronome", null, -2.0)
	else:
		_calib_pulse = maxf(0.0, _calib_pulse - dt * 5.0)
	if link.connected:
		if saber.swing_speed > 5.0 and _calib_swing_armed:
			_calib_swing_armed = false
			_record_calib_tap()
		elif saber.swing_speed < 2.2:
			_calib_swing_armed = true
	var mode_name := "Phone" if link.connected else "Mouse"
	hud.update_calibrator(_calib_pulse, _calib_samples.size(), settings.get_offset_ms(link.connected), mode_name)


func _mouse_orientation() -> Quaternion:
	var vp := get_viewport()
	var size := vp.get_visible_rect().size
	var m := vp.get_mouse_position()
	var nx := clampf(m.x / size.x * 2.0 - 1.0, -1.0, 1.0)
	var ny := clampf(m.y / size.y * 2.0 - 1.0, -1.0, 1.0)
	return Quaternion.from_euler(Vector3(-ny * 1.05 + 0.15, -nx * 1.15, -nx * 0.35))


func _status_text() -> String:
	var ips := ", ".join(link.local_ips) if link.local_ips.size() > 0 else "?"
	var s := "PHONE %s (%d Hz)" % [link.phone_ip, int(link.packet_rate)] if link.connected else ("AUTOPLAY" if autoplay else "MOUSE MODE (connect phone on same Wi-Fi)")
	return "%s    |    PC %s : %d    |    Offset %+d ms    |    F3 Debug  F11 Fullscreen" % [
		s, ips, MotionLinkScript.GAME_PORT, int(round(settings.get_offset_ms(link.connected)))]


func _debug_text() -> String:
	if rhythm == null:
		return ""
	var c := rhythm.conductor
	return "song_t=%.3f  audio=%.3f  out_lat=%dms  offset=%+dms\nudp=%.0fHz  swing=%.1f rad/s\nlast_cut=%s" % [
		c.song_time, c.last_raw_audio_pos, int(c.last_output_latency * 1000.0),
		int(c.user_offset_s * 1000.0), link.packet_rate, saber.swing_speed, str(rhythm.last_cut_debug)]


func _set_blade(on: bool) -> void:
	if saber.active == on and saber.extension > 0.0:
		return
	saber.set_ignited(on)
	sfx.play("ignite" if on else "retract")
	link.send_haptic(MotionLinkScript.Haptic.IGNITE, 160, 60)


func _on_phone_connected(ip: String) -> void:
	hud.popup("PHONE CONNECTED %s" % ip, Color(0.35, 0.92, 1.0))
	sfx.play("ui")
	link.send_haptic(MotionLinkScript.Haptic.IGNITE, 200, 80)
	if screen == Screen.RHYTHM:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		rhythm.conductor.set_offset_ms(settings.get_offset_ms(true))


func _on_phone_disconnected() -> void:
	hud.popup("PHONE LOST - MOUSE MODE", Color(1.0, 0.55, 0.2))


func _unhandled_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k and k.pressed and not k.echo:
		match k.keycode:
			KEY_F3:
				hud.toggle_debug()
			KEY_F11:
				var fs := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if fs else DisplayServer.WINDOW_MODE_FULLSCREEN)
			KEY_F:
				if not link.connected:
					_set_blade(not saber.active)
			KEY_R:
				if link.connected:
					link.recenter()
			KEY_TAB:
				if screen == Screen.TUTORIAL:
					_enter_song_select()
			KEY_SPACE:
				if screen == Screen.CALIBRATE:
					_record_calib_tap()
				elif screen == Screen.SONG_SELECT:
					_start_selected_song()
			KEY_ESCAPE:
				if screen == Screen.RHYTHM:
					if rhythm.conductor.paused:
						_resume_rhythm()
					else:
						_pause_rhythm()
				elif screen == Screen.TUTORIAL or screen == Screen.RESULTS:
					_enter_song_select()
				elif screen == Screen.CALIBRATE:
					_exit_calibrate()
				else:
					get_tree().quit()


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	if rhythm != null:
		print("RHYTHM_STATS good=", rhythm.good_cuts, " bad=", rhythm.bad_cuts, " miss=", rhythm.misses,
			" score=", rhythm.score, " acc=", snappedf(rhythm.accuracy() * 100.0, 0.1), "% rank=", rhythm.rank_letter(),
			" songs=", library.songs.size(), " phone=", link.connected)
