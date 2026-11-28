extends Node3D
## Saber Motion AppShell: owns persistent services (MotionLink, SwingArmModel, Dual Sabers,
## Sfx, Camera3D, SettingsStore, SongLibrary, BeatSaverClient, Drag-and-Drop MP3 Importer)
## and routes cleanly between Song Select, BeatSaver, Rhythm Mode, Tutorial, and Calibration.

const MotionLinkScript := preload("res://scripts/motion_link.gd")
const SwingArmScript := preload("res://scripts/swing_arm_model.gd")
const SaberScript := preload("res://scripts/saber.gd")
const SfxScript := preload("res://scripts/sfx.gd")
const SettingsScript := preload("res://scripts/settings_store.gd")
const LibraryScript := preload("res://scripts/song_library.gd")
const BeatSaverScript := preload("res://scripts/beatsaver_client.gd")
const RhythmModeScript := preload("res://scripts/rhythm_mode.gd")
const TutorialModeScript := preload("res://scripts/tutorial_mode.gd")
const HudScript := preload("res://scripts/rhythm_hud.gd")

const CAM_POS := Vector3(0.0, 1.6, 0.0)
const BASE_FOV := 72.0

enum Screen { SONG_SELECT, BEATSAVER, RHYTHM, TUTORIAL, CALIBRATE, RESULTS }

var link: MotionLinkScript
var arm1 := SwingArmScript.new()
var arm2 := SwingArmScript.new()
var saber: SaberScript
var saber2: SaberScript
var sfx: SfxScript
var camera: Camera3D
var hud: HudScript
var settings: SettingsScript
var library: LibraryScript
var beatsaver: BeatSaverScript

var rhythm: RhythmModeScript
var tutorial: TutorialModeScript
var screen: int = Screen.SONG_SELECT
var selected_song := 0
var selected_diff := 0
var autoplay := false

var _fov_boost := 0.0
var _force_hold_t := 0.0
var _calib_t := 0.0
var _calib_last_beat := -1
var _calib_pulse := 0.0
var _calib_samples: Array[float] = []
var _calib_swing_armed := true
var _calib_return_to_pause := false
var _drop_thread: Thread


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	autoplay = args.has("--autoplay")

	camera = Camera3D.new()
	camera.fov = BASE_FOV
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
	beatsaver = BeatSaverScript.new()
	add_child(beatsaver)

	saber = SaberScript.new()
	saber.name = "Saber"
	add_child(saber)
	saber.set_blade_color(settings.blade_color())

	saber2 = SaberScript.new()
	saber2.name = "Saber2"
	add_child(saber2)
	saber2.set_blade_color(Color(1.0, 0.22, 0.58))
	saber2.visible = false

	hud = HudScript.new()
	add_child(hud)

	link.phone_connected.connect(_on_phone_connected)
	link.phone_disconnected.connect(_on_phone_disconnected)
	link.phone2_connected.connect(_on_phone2_connected)
	link.phone2_disconnected.connect(_on_phone2_disconnected)
	link.recenter_pressed.connect(func(): arm1.reset(); arm2.reset())
	link.blade_toggled.connect(_set_blade)

	beatsaver.search_completed.connect(_on_bs_search_done)
	beatsaver.download_completed.connect(_on_bs_download_done)

	hud.song_selected.connect(_on_song_selected)
	hud.difficulty_selected.connect(func(d): selected_diff = d; sfx.play("ui"))
	hud.play_pressed.connect(_start_selected_song)
	hud.tutorial_pressed.connect(_enter_tutorial)
	hud.skip_tutorial_pressed.connect(_enter_song_select)
	hud.calibrate_pressed.connect(func(): _enter_calibrate(screen == Screen.RHYTHM))
	hud.rescan_pressed.connect(_on_rescan)
	hud.blade_color_pressed.connect(_on_cycle_color)
	hud.speed_pressed.connect(_on_cycle_speed)
	hud.zen_pressed.connect(_on_toggle_zen)
	hud.thrusts_pressed.connect(_on_toggle_thrusts)
	hud.beatsaver_open_pressed.connect(_enter_beatsaver)
	hud.beatsaver_search_submitted.connect(_on_bs_search)
	hud.beatsaver_download_pressed.connect(_on_bs_download)
	hud.beatsaver_close_pressed.connect(_enter_song_select)
	hud.resume_pressed.connect(_resume_rhythm)
	hud.retry_pressed.connect(_start_selected_song)
	hud.back_to_songs_pressed.connect(_enter_song_select)
	hud.offset_nudged.connect(_nudge_offset)
	hud.offset_reset.connect(_reset_offset)
	hud.calib_done_pressed.connect(_exit_calibrate)
	hud.volume_changed.connect(_on_volume_changed)

	get_window().files_dropped.connect(_on_files_dropped)

	_set_blade(true)
	_ensure_rhythm_arena()
	_refresh_modifiers_ui()

	if autoplay or args.has("--start"):
		_start_selected_song()
	elif args.has("--tutorial"):
		_enter_tutorial()
	else:
		_enter_song_select()


func _ensure_rhythm_arena() -> void:
	if tutorial != null:
		tutorial.queue_free()
		tutorial = null
	if rhythm == null:
		rhythm = RhythmModeScript.new()
		add_child(rhythm)
		rhythm.finished.connect(_on_rhythm_finished)
		rhythm.cut_feedback.connect(func(t, c): hud.popup(t, c))
		rhythm.fov_kick.connect(func(a): _fov_boost = maxf(_fov_boost, a))


func _refresh_modifiers_ui() -> void:
	hud.update_modifiers(settings.blade_color_name(), settings.blade_color(), settings.song_speed(), settings.zen_no_arrows, settings.thrusts_enabled)
	saber.set_blade_color(settings.blade_color())


func _on_toggle_thrusts() -> void:
	settings.toggle_thrusts()
	arm1.reset()
	arm2.reset()
	_refresh_modifiers_ui()
	sfx.play("ui")


func _on_cycle_color() -> void:
	settings.cycle_blade_color()
	_refresh_modifiers_ui()
	sfx.play("ui")


func _on_cycle_speed() -> void:
	settings.cycle_speed()
	_refresh_modifiers_ui()
	sfx.play("ui")


func _on_toggle_zen() -> void:
	settings.toggle_zen()
	_refresh_modifiers_ui()
	sfx.play("ui")


func _on_song_selected(i: int) -> void:
	selected_song = clampi(i, 0, maxi(library.songs.size() - 1, 0))
	if not library.songs.is_empty():
		var s: Dictionary = library.songs[selected_song]
		selected_diff = int(s.get("default_diff_idx", 0))
		hud.update_difficulties(s["difficulties"], selected_diff, str(s["id"]), settings.high_scores)


func _enter_song_select() -> void:
	Engine.time_scale = 1.0
	_ensure_rhythm_arena()
	rhythm.stop()
	sfx.set_rhythm_mode(false)
	screen = Screen.SONG_SELECT
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_refresh_modifiers_ui()
	hud.show_song_select(library.songs, selected_song, library.scan_warnings, settings.high_scores)
	if not library.songs.is_empty():
		var s: Dictionary = library.songs[clampi(selected_song, 0, library.songs.size() - 1)]
		selected_diff = clampi(selected_diff, 0, maxi(s["difficulties"].size() - 1, 0))
		hud.update_difficulties(s["difficulties"], selected_diff, str(s["id"]), settings.high_scores)


func _on_rescan() -> void:
	library.rescan()
	selected_song = clampi(selected_song, 0, maxi(library.songs.size() - 1, 0))
	sfx.play("ui")
	hud.show_song_select(library.songs, selected_song, library.scan_warnings, settings.high_scores)
	if not library.songs.is_empty():
		var s: Dictionary = library.songs[selected_song]
		selected_diff = int(s.get("default_diff_idx", 0))
		hud.update_difficulties(s["difficulties"], selected_diff, str(s["id"]), settings.high_scores)


func _enter_beatsaver() -> void:
	screen = Screen.BEATSAVER
	hud.show_beatsaver()


func _on_bs_search(query: String) -> void:
	hud.set_beatsaver_status("Searching BeatSaver for '%s'..." % query)
	beatsaver.search(query)


func _on_bs_search_done(results: Array, err: String) -> void:
	if err != "":
		hud.set_beatsaver_status(err)
		return
	hud.set_beatsaver_status("Found %d maps. Click DOWNLOAD to add to your library." % results.size())
	hud.set_beatsaver_results(results)


func _on_bs_download(entry: Dictionary) -> void:
	hud.set_beatsaver_status("Downloading '%s'..." % str(entry.get("title", "")))
	beatsaver.download_map(entry)


func _on_bs_download_done(folder: String, err: String) -> void:
	if err != "":
		hud.set_beatsaver_status("Download error: " + err)
		return
	sfx.play("ui")
	library.rescan()
	selected_song = 0
	hud.popup("DOWNLOADED TO SONGS!", Color(0.35, 0.95, 0.55))
	_enter_song_select()


func _on_files_dropped(files: PackedStringArray) -> void:
	if files.is_empty():
		return
	var path := files[0]
	var ext := path.get_extension().to_lower()
	if ext not in ["mp3", "ogg", "wav"]:
		hud.popup("DROP AN MP3, OGG, OR WAV FILE", Color(1.0, 0.5, 0.2))
		return
	var title := path.get_file().get_basename()
	var root := ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
	var script_p := root.path_join("tools/chart_from_audio.py")
	var out_dir := root.path_join("songs").path_join(title)
	hud.popup("AUTO-CHARTING %s..." % title, Color(0.35, 0.92, 1.0))
	if _drop_thread != null and _drop_thread.is_started():
		_drop_thread.wait_to_finish()
	_drop_thread = Thread.new()
	_drop_thread.start(func():
		var out := []
		var code := OS.execute("python", [script_p, path, out_dir, "--title", title, "--artist", "Imported"], out, true)
		call_deferred("_on_drop_chart_done", title, code == 0)
	)


func _on_drop_chart_done(title: String, ok: bool) -> void:
	if _drop_thread != null and _drop_thread.is_started():
		_drop_thread.wait_to_finish()
	if not ok:
		hud.popup("COULD NOT AUTO-CHART FILE", Color(1.0, 0.3, 0.3))
		return
	library.rescan()
	for i in library.songs.size():
		if str(library.songs[i]["title"]) == title:
			selected_song = i
			break
	sfx.play("ui")
	hud.popup("ADDED %s!" % title, Color(0.35, 0.95, 0.55))
	if screen == Screen.SONG_SELECT:
		hud.show_song_select(library.songs, selected_song, library.scan_warnings, settings.high_scores)


func _start_selected_song() -> void:
	if library.songs.is_empty():
		hud.popup("NO SONGS FOUND", Color(1.0, 0.3, 0.3))
		return
	_ensure_rhythm_arena()
	var s: Dictionary = library.songs[clampi(selected_song, 0, library.songs.size() - 1)].duplicate()
	var diffs: Array = s["difficulties"]
	var d: Dictionary = diffs[clampi(selected_diff, 0, diffs.size() - 1)]
	s["difficulty"] = d["name"]
	s["njs"] = d["njs"]
	s["notes"] = d["notes"]
	s["note_count"] = d["note_count"]
	s["duration"] = d["duration"]
	s["score_key"] = "%s::%s" % [str(s["id"]), str(d["name"])]
	var stream := library.load_audio_stream(str(s["audio_path"]))
	if stream == null:
		hud.popup("COULD NOT LOAD AUDIO", Color(1.0, 0.3, 0.3))
		return
	screen = Screen.RHYTHM
	sfx.set_rhythm_mode(true)
	sfx.play("ui")
	if not saber.active:
		_set_blade(true)
	hud.show_rhythm_hud("%s [%s] — %s" % [s["title"], str(d["name"]).to_upper(), s["artist"]])
	rhythm.start(s, stream, settings.get_offset_ms(link.connected), settings.song_speed(), settings.zen_no_arrows)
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
	var sk := str(rhythm.song.get("score_key", res.get("id", "")))
	var is_best := settings.record_score(sk, int(res["score"]), float(res["accuracy"]), str(res["rank"]))
	hud.show_results(res, is_best)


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
	var period := 0.5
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
	var q: Quaternion
	var gyro_spd := 0.0
	if autoplay and screen == Screen.RHYTHM and rhythm != null:
		q = rhythm.autoplay_orientation(delta, CAM_POS + Vector3(0.0, -0.28, -0.45))
	elif link.connected:
		q = link.get_orientation()
		gyro_spd = link.gyro.length()
	else:
		q = _mouse_orientation()

	var side := 1.0 if link.connected_2 else 0.0
	var hand := arm1.compute_hand_pos(CAM_POS, q, link.gyro, link.lin_accel, delta, side, settings.thrusts_enabled and link.connected)
	saber.update_pose(q, hand, delta, gyro_spd)

	if link.connected_2:
		saber2.visible = true
		if saber2.active != link.blade_on_2:
			saber2.set_ignited(link.blade_on_2)
		var q2 := link.get_orientation_2()
		var hand2 := arm2.compute_hand_pos(CAM_POS, q2, link.gyro_2, link.lin_accel_2, delta, -1.0, settings.thrusts_enabled)
		saber2.update_pose(q2, hand2, delta, link.gyro_2.length())
	else:
		saber2.visible = false

	sfx.update_hum(saber.swing_speed, saber.extension)

	# Smooth FOV punch decay
	_fov_boost = maxf(0.0, _fov_boost - delta * 9.0)
	camera.fov = BASE_FOV + _fov_boost

	if screen == Screen.RHYTHM and link.connected and link.ability_held:
		_force_hold_t += delta
		if _force_hold_t >= 0.6:
			_force_hold_t = 0.0
			_pause_rhythm()
	else:
		_force_hold_t = 0.0

	match screen:
		Screen.SONG_SELECT, Screen.RESULTS, Screen.BEATSAVER:
			if rhythm != null:
				rhythm.tunnel.update_visuals(delta, 0.25 + 0.2 * sin(Time.get_ticks_msec() * 0.004), [], 0.0, 1)
		Screen.RHYTHM:
			rhythm.step(delta, saber, link, sfx, link.connected, saber2 if link.connected_2 else null)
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
	var p := ""
	if link.connected and link.connected_2:
		p = "DUAL PHONES %s + %s (%d Hz)" % [link.phone_ip, link.phone2_ip, int(link.packet_rate)]
	elif link.connected:
		p = "PHONE %s (%d Hz)" % [link.phone_ip, int(link.packet_rate)]
	elif autoplay:
		p = "AUTOPLAY"
	else:
		p = "MOUSE MODE (connect 1 or 2 phones on Wi-Fi)"
	return "%s   |   PC %s : %d   |   Offset %+d ms   |   F3 Debug  F11 Fullscreen" % [
		p, ips, MotionLinkScript.GAME_PORT, int(round(settings.get_offset_ms(link.connected)))]


func _debug_text() -> String:
	if rhythm == null:
		return ""
	var c := rhythm.conductor
	return "song_t=%.3f  audio=%.3f  out_lat=%dms  offset=%+dms\nudp=%.0fHz (%dB)  swing=%.1f rad/s  lin_acc=%.1f  reach=%s\nlast_cut=%s" % [
		c.song_time, c.last_raw_audio_pos, int(c.last_output_latency * 1000.0),
		int(c.user_offset_s * 1000.0), link.packet_rate, link.pkt_size, saber.swing_speed,
		arm1.last_world_accel.length(), str(arm1.reach_offset.snapped(Vector3(0.01, 0.01, 0.01))), str(rhythm.last_cut_debug)]


func _set_blade(on: bool) -> void:
	if saber.active == on and saber.extension > 0.0:
		return
	saber.set_ignited(on)
	sfx.play("ignite" if on else "retract")
	link.send_haptic(MotionLinkScript.Haptic.IGNITE, 160, 60)


func _on_phone_connected(ip: String) -> void:
	hud.popup("PHONE 1 CONNECTED %s" % ip, Color(0.35, 0.92, 1.0))
	sfx.play("ui")
	link.send_haptic(MotionLinkScript.Haptic.IGNITE, 200, 80)
	if screen == Screen.RHYTHM:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		rhythm.conductor.set_offset_ms(settings.get_offset_ms(true))


func _on_phone_disconnected() -> void:
	hud.popup("PHONE 1 LOST - MOUSE MODE", Color(1.0, 0.55, 0.2))


func _on_phone2_connected(ip: String) -> void:
	hud.popup("DUAL SABER ACTIVE! PHONE 2: %s" % ip, Color(1.0, 0.35, 0.8))
	saber2.set_ignited(true)
	sfx.play("ignite")
	link.send_haptic_2(MotionLinkScript.Haptic.IGNITE, 220, 80)


func _on_phone2_disconnected() -> void:
	hud.popup("PHONE 2 DISCONNECTED", Color(1.0, 0.55, 0.2))


func _unhandled_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k and k.pressed and not k.echo:
		if screen == Screen.BEATSAVER and k.keycode != KEY_ESCAPE:
			return # let user type in the search box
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
				elif screen == Screen.TUTORIAL or screen == Screen.RESULTS or screen == Screen.BEATSAVER:
					_enter_song_select()
				elif screen == Screen.CALIBRATE:
					_exit_calibrate()
				else:
					get_tree().quit()


func _exit_tree() -> void:
	if _drop_thread != null and _drop_thread.is_started():
		_drop_thread.wait_to_finish()
	Engine.time_scale = 1.0
	if rhythm != null:
		print("RHYTHM_STATS good=", rhythm.good_cuts, " bad=", rhythm.bad_cuts, " miss=", rhythm.misses,
			" score=", rhythm.score, " acc=", snappedf(rhythm.accuracy() * 100.0, 0.1), "% rank=", rhythm.rank_letter(),
			" songs=", library.songs.size(), " phone=", link.connected)
