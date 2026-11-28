extends CanvasLayer
## Complete UI layer: Song Select (with High Scores, Modifiers, BeatSaver Search),
## Live Rhythm HUD (accuracy ring + progress bar), Tutorial overlay (with Skip),
## Pause menu, Results screen, Latency Calibrator, and F3 Debug HUD.

signal song_selected(index: int)
signal difficulty_selected(diff_index: int)
signal play_pressed
signal tutorial_pressed
signal skip_tutorial_pressed
signal calibrate_pressed
signal rescan_pressed
signal blade_color_pressed
signal speed_pressed
signal zen_pressed
signal thrusts_pressed
signal beatsaver_open_pressed
signal beatsaver_search_submitted(query: String)
signal beatsaver_download_pressed(entry: Dictionary)
signal beatsaver_close_pressed
signal resume_pressed
signal retry_pressed
signal back_to_songs_pressed
signal offset_nudged(delta_ms: float)
signal offset_reset
signal calib_done_pressed
signal volume_changed(music_v: float, sfx_v: float)

const AccuracyRingScript := preload("res://scripts/accuracy_ring.gd")

const C_BG := Color(0.02, 0.03, 0.07, 0.88)
const C_CARD := Color(0.06, 0.09, 0.17, 0.92)
const C_CARD_SEL := Color(0.09, 0.20, 0.34, 0.96)
const C_CYAN := Color(0.25, 0.90, 1.0)
const C_MAG := Color(1.0, 0.32, 0.80)
const C_GOLD := Color(1.0, 0.82, 0.30)
const C_DIM := Color(0.68, 0.75, 0.88)

var _root: Control
var _status_lbl: Label
var _debug_lbl: Label

# Song Select
var _select_panel: PanelContainer
var _song_list_vb: VBoxContainer
var _song_buttons: Array[Button] = []
var _diff_row: HBoxContainer
var _diff_buttons: Array[Button] = []
var _selected_diff := 0
var _songs_info_lbl: Label
var _selected_idx := 0
var _btn_color: Button
var _btn_speed: Button
var _btn_zen: Button
var _btn_thrusts: Button
var _btn_pause_thrusts: Button

# BeatSaver Browser
var _bs_panel: PanelContainer
var _bs_input: LineEdit
var _bs_status: Label
var _bs_list_vb: VBoxContainer

# Live Rhythm HUD
var _rhythm_box: Control
var _score_lbl: Label
var _combo_lbl: Label
var _mult_lbl: Label
var _song_hdr_lbl: Label
var _prog_bar: ProgressBar
var _acc_ring: AccuracyRingScript
var _countdown_lbl: Label
var _popup_i := 0

# Tutorial HUD
var _tut_box: Control
var _tut_prog_lbl: Label

# Pause Overlay
var _pause_panel: PanelContainer
var _music_slider: HSlider
var _sfx_slider: HSlider

# Results Overlay
var _results_panel: PanelContainer
var _res_title: Label
var _res_rank: Label
var _res_stats: Label

# Calibrator Overlay
var _calib_panel: PanelContainer
var _calib_ring_lbl: Label
var _calib_offset_lbl: Label
var _calib_hint_lbl: Label


func _ready() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_build_rhythm_hud()
	_build_tutorial_hud()
	_build_song_select()
	_build_beatsaver()
	_build_pause_menu()
	_build_results()
	_build_calibrator()

	_status_lbl = _label(15, C_DIM)
	_set_rect(_status_lbl, Vector4(0, 1, 1, 1), Vector4(24, -36, -24, -10))

	_debug_lbl = _label(14, Color(0.55, 1.0, 0.65))
	_set_rect(_debug_lbl, Vector4(0, 0, 0.5, 0), Vector4(24, 150, 0, 320))
	_debug_lbl.visible = false

	hide_all_screens()


func _style_box(bg: Color, border := Color.TRANSPARENT, bw := 0, radius := 10) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	if bw > 0:
		s.border_color = border
		s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 16
	s.content_margin_right = 16
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	return s


func _label(sz: int, col: Color, add := true) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0.01, 0.04, 0.9))
	l.add_theme_constant_override("outline_size", maxi(3, int(sz / 7.0)))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if add:
		_root.add_child(l)
	return l


func _button(text: String, accent: Color, min_sz := Vector2(150, 44), sz := 16) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_sz
	b.add_theme_font_size_override("font_size", sz)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_stylebox_override("normal", _style_box(C_CARD, accent, 2, 10))
	b.add_theme_stylebox_override("hover", _style_box(accent * Color(1, 1, 1, 0.28), accent, 2, 10))
	b.add_theme_stylebox_override("pressed", _style_box(accent * Color(1, 1, 1, 0.5), Color.WHITE, 2, 10))
	return b


func _set_rect(c: Control, a: Vector4, o: Vector4) -> void:
	c.anchor_left = a.x
	c.anchor_top = a.y
	c.anchor_right = a.z
	c.anchor_bottom = a.w
	c.offset_left = o.x
	c.offset_top = o.y
	c.offset_right = o.z
	c.offset_bottom = o.w


# ---------------------------------------------------------------- builders

func _build_song_select() -> void:
	_select_panel = PanelContainer.new()
	_select_panel.add_theme_stylebox_override("panel", _style_box(C_BG, C_CYAN, 2, 16))
	_set_rect(_select_panel, Vector4(0.5, 0.5, 0.5, 0.5), Vector4(-490, -340, 490, 320))
	_root.add_child(_select_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	_select_panel.add_child(vb)

	var hdr := HBoxContainer.new()
	vb.add_child(hdr)
	var title := _label(36, C_CYAN, false)
	title.text = "SABER MOTION"
	hdr.add_child(title)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(sp)
	var sub := _label(15, C_DIM, false)
	sub.text = "DRAG & DROP ANY MP3 HERE OR SEARCH BEATSAVER"
	sub.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hdr.add_child(sub)

	_songs_info_lbl = _label(14, C_DIM, false)
	vb.add_child(_songs_info_lbl)

	# Modifier row: Blade Color, Speed, Arrows/Zen, BeatSaver
	var mod_row := HBoxContainer.new()
	mod_row.add_theme_constant_override("separation", 10)
	vb.add_child(mod_row)

	_btn_color = _button("BLADE: Cyan", C_CYAN, Vector2(165, 40), 14)
	_btn_color.pressed.connect(func(): blade_color_pressed.emit())
	mod_row.add_child(_btn_color)

	_btn_speed = _button("SPEED: 1.0x", C_GOLD, Vector2(145, 40), 14)
	_btn_speed.pressed.connect(func(): speed_pressed.emit())
	mod_row.add_child(_btn_speed)

	_btn_zen = _button("ARROWS: ON", C_MAG, Vector2(145, 40), 14)
	_btn_zen.pressed.connect(func(): zen_pressed.emit())
	mod_row.add_child(_btn_zen)

	_btn_thrusts = _button("THRUSTS: ON", C_CYAN, Vector2(145, 40), 14)
	_btn_thrusts.pressed.connect(func(): thrusts_pressed.emit())
	mod_row.add_child(_btn_thrusts)

	var sp2 := Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mod_row.add_child(sp2)

	var b_bs := _button("SEARCH BEATSAVER", Color(0.35, 0.95, 0.55), Vector2(205, 40), 14)
	b_bs.pressed.connect(func(): beatsaver_open_pressed.emit())
	mod_row.add_child(b_bs)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 320)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(scroll)
	_song_list_vb = VBoxContainer.new()
	_song_list_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_song_list_vb.add_theme_constant_override("separation", 8)
	scroll.add_child(_song_list_vb)

	# Difficulty selector bar for the currently highlighted song
	_diff_row = HBoxContainer.new()
	_diff_row.add_theme_constant_override("separation", 8)
	vb.add_child(_diff_row)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	vb.add_child(row)

	var b_play := _button("PLAY SONG", C_CYAN, Vector2(220, 54), 22)
	b_play.pressed.connect(func(): play_pressed.emit())
	row.add_child(b_play)

	var b_tut := _button("DRONE TUTORIAL", C_MAG, Vector2(190, 54), 16)
	b_tut.pressed.connect(func(): tutorial_pressed.emit())
	row.add_child(b_tut)

	var b_cal := _button("CALIBRATE", C_GOLD, Vector2(150, 54), 16)
	b_cal.pressed.connect(func(): calibrate_pressed.emit())
	row.add_child(b_cal)

	var b_scan := _button("RESCAN", C_DIM, Vector2(120, 54), 15)
	b_scan.pressed.connect(func(): rescan_pressed.emit())
	row.add_child(b_scan)


func _build_beatsaver() -> void:
	_bs_panel = PanelContainer.new()
	_bs_panel.add_theme_stylebox_override("panel", _style_box(C_BG, Color(0.35, 0.95, 0.55), 2, 16))
	_set_rect(_bs_panel, Vector4(0.5, 0.5, 0.5, 0.5), Vector4(-460, -310, 460, 290))
	_root.add_child(_bs_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	_bs_panel.add_child(vb)

	var hdr := HBoxContainer.new()
	vb.add_child(hdr)
	var t := _label(28, Color(0.35, 0.95, 0.55), false)
	t.text = "BEATSAVER COMMUNITY SONGS"
	hdr.add_child(t)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(sp)
	var b_close := _button("CLOSE", C_DIM, Vector2(110, 40), 15)
	b_close.pressed.connect(func(): beatsaver_close_pressed.emit())
	hdr.add_child(b_close)

	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 10)
	vb.add_child(srow)
	_bs_input = LineEdit.new()
	_bs_input.placeholder_text = "Search popular songs (e.g. Daft Punk, Imagine Dragons, Linkin Park)..."
	_bs_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bs_input.custom_minimum_size = Vector2(0, 44)
	_bs_input.add_theme_font_size_override("font_size", 16)
	_bs_input.text_submitted.connect(func(q): beatsaver_search_submitted.emit(q))
	srow.add_child(_bs_input)
	var b_go := _button("SEARCH", C_CYAN, Vector2(130, 44), 16)
	b_go.pressed.connect(func(): beatsaver_search_submitted.emit(_bs_input.text))
	srow.add_child(b_go)

	_bs_status = _label(14, C_DIM, false)
	_bs_status.text = "Type a song or artist name and click Search."
	vb.add_child(_bs_status)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 360)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(scroll)
	_bs_list_vb = VBoxContainer.new()
	_bs_list_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bs_list_vb.add_theme_constant_override("separation", 8)
	scroll.add_child(_bs_list_vb)


func _build_rhythm_hud() -> void:
	_rhythm_box = Control.new()
	_rhythm_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rhythm_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_rhythm_box)

	_score_lbl = _label(44, Color.WHITE, false)
	_rhythm_box.add_child(_score_lbl)
	_set_rect(_score_lbl, Vector4(0, 0, 0, 0), Vector4(30, 18, 420, 74))

	_combo_lbl = _label(24, C_CYAN, false)
	_rhythm_box.add_child(_combo_lbl)
	_set_rect(_combo_lbl, Vector4(0, 0, 0, 0), Vector4(32, 74, 420, 108))

	_mult_lbl = _label(20, C_MAG, false)
	_rhythm_box.add_child(_mult_lbl)
	_set_rect(_mult_lbl, Vector4(0, 0, 0, 0), Vector4(32, 106, 420, 136))

	_song_hdr_lbl = _label(18, C_DIM, false)
	_song_hdr_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rhythm_box.add_child(_song_hdr_lbl)
	_set_rect(_song_hdr_lbl, Vector4(0.5, 0, 0.5, 0), Vector4(-240, 16, 240, 42))

	_prog_bar = ProgressBar.new()
	_prog_bar.show_percentage = false
	_prog_bar.max_value = 1.0
	_prog_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prog_bar.add_theme_stylebox_override("background", _style_box(Color(0.08, 0.1, 0.18, 0.7), Color.TRANSPARENT, 0, 4))
	_prog_bar.add_theme_stylebox_override("fill", _style_box(C_CYAN, Color.TRANSPARENT, 0, 4))
	_rhythm_box.add_child(_prog_bar)
	_set_rect(_prog_bar, Vector4(0.5, 0, 0.5, 0), Vector4(-220, 46, 220, 56))

	_acc_ring = AccuracyRingScript.new()
	_acc_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rhythm_box.add_child(_acc_ring)
	_set_rect(_acc_ring, Vector4(1, 0, 1, 0), Vector4(-154, 14, -22, 146))

	_countdown_lbl = _label(84, C_CYAN, false)
	_countdown_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_rhythm_box.add_child(_countdown_lbl)
	_set_rect(_countdown_lbl, Vector4(0.5, 0.45, 0.5, 0.45), Vector4(-120, -60, 120, 60))
	_countdown_lbl.visible = false


func _build_tutorial_hud() -> void:
	_tut_box = Control.new()
	_tut_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tut_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_tut_box)

	var t := _label(30, C_CYAN, false)
	t.text = "TRAINING BAY TUTORIAL"
	_tut_box.add_child(t)
	_set_rect(t, Vector4(0, 0, 0, 0), Vector4(30, 20, 540, 62))

	_tut_prog_lbl = _label(20, Color.WHITE, false)
	_tut_prog_lbl.text = "Deflect 4 drone bolts (0 / 4)  —  or skip straight to songs"
	_tut_box.add_child(_tut_prog_lbl)
	_set_rect(_tut_prog_lbl, Vector4(0, 0, 0, 0), Vector4(30, 62, 700, 96))

	var b_skip := _button("SKIP TUTORIAL  (TAB)", C_MAG, Vector2(230, 48), 16)
	b_skip.pressed.connect(func(): skip_tutorial_pressed.emit())
	_tut_box.add_child(b_skip)
	_set_rect(b_skip, Vector4(1, 0, 1, 0), Vector4(-260, 22, -26, 72))


func _build_pause_menu() -> void:
	_pause_panel = PanelContainer.new()
	_pause_panel.add_theme_stylebox_override("panel", _style_box(C_BG, C_CYAN, 2, 16))
	_set_rect(_pause_panel, Vector4(0.5, 0.5, 0.5, 0.5), Vector4(-230, -240, 230, 240))
	_root.add_child(_pause_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	_pause_panel.add_child(vb)

	var t := _label(36, C_CYAN, false)
	t.text = "PAUSED"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)

	for item in [
		["RESUME", C_CYAN, func(): resume_pressed.emit()],
		["RETRY SONG", C_GOLD, func(): retry_pressed.emit()],
		["CALIBRATE OFFSET", C_MAG, func(): calibrate_pressed.emit()],
		["SONG SELECT", C_DIM, func(): back_to_songs_pressed.emit()],
	]:
		var b := _button(item[0], item[1], Vector2(360, 44), 17)
		b.pressed.connect(item[2])
		vb.add_child(b)

	_btn_pause_thrusts = _button("6D THRUSTS: ON", C_CYAN, Vector2(360, 42), 16)
	_btn_pause_thrusts.pressed.connect(func(): thrusts_pressed.emit())
	vb.add_child(_btn_pause_thrusts)

	var ml := _label(14, C_DIM, false)
	ml.text = "Music Volume"
	vb.add_child(ml)
	_music_slider = HSlider.new()
	_music_slider.min_value = 0.0
	_music_slider.max_value = 1.0
	_music_slider.step = 0.05
	_music_slider.value = 0.85
	_music_slider.value_changed.connect(func(_v): volume_changed.emit(_music_slider.value, _sfx_slider.value))
	vb.add_child(_music_slider)

	var sl := _label(14, C_DIM, false)
	sl.text = "SFX Volume"
	vb.add_child(sl)
	_sfx_slider = HSlider.new()
	_sfx_slider.min_value = 0.0
	_sfx_slider.max_value = 1.0
	_sfx_slider.step = 0.05
	_sfx_slider.value = 0.9
	_sfx_slider.value_changed.connect(func(_v): volume_changed.emit(_music_slider.value, _sfx_slider.value))
	vb.add_child(_sfx_slider)


func _build_results() -> void:
	_results_panel = PanelContainer.new()
	_results_panel.add_theme_stylebox_override("panel", _style_box(C_BG, C_CYAN, 2, 16))
	_set_rect(_results_panel, Vector4(0.5, 0.5, 0.5, 0.5), Vector4(-280, -230, 280, 230))
	_root.add_child(_results_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	_results_panel.add_child(vb)

	_res_title = _label(28, Color.WHITE, false)
	_res_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_res_title)

	_res_rank = _label(76, C_GOLD, false)
	_res_rank.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_res_rank)

	_res_stats = _label(20, C_DIM, false)
	_res_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_res_stats)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	vb.add_child(row)
	var b_retry := _button("RETRY", C_CYAN, Vector2(180, 50), 18)
	b_retry.pressed.connect(func(): retry_pressed.emit())
	row.add_child(b_retry)
	var b_songs := _button("SONGS", C_MAG, Vector2(180, 50), 18)
	b_songs.pressed.connect(func(): back_to_songs_pressed.emit())
	row.add_child(b_songs)


func _build_calibrator() -> void:
	_calib_panel = PanelContainer.new()
	_calib_panel.add_theme_stylebox_override("panel", _style_box(C_BG, C_GOLD, 2, 16))
	_set_rect(_calib_panel, Vector4(0.5, 0.5, 0.5, 0.5), Vector4(-290, -210, 290, 210))
	_root.add_child(_calib_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	_calib_panel.add_child(vb)

	var t := _label(30, C_GOLD, false)
	t.text = "LATENCY CALIBRATION"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)

	_calib_hint_lbl = _label(17, Color.WHITE, false)
	_calib_hint_lbl.text = "Swing the saber or press SPACE on every click (8 beats)"
	_calib_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_calib_hint_lbl)

	_calib_ring_lbl = _label(48, C_CYAN, false)
	_calib_ring_lbl.text = "●"
	_calib_ring_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_calib_ring_lbl)

	_calib_offset_lbl = _label(24, Color.WHITE, false)
	_calib_offset_lbl.text = "Offset: 0 ms"
	_calib_offset_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_calib_offset_lbl)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	vb.add_child(row)
	for pair in [["-5 ms", -5.0], ["+5 ms", 5.0]]:
		var b := _button(pair[0], C_DIM, Vector2(90, 42), 16)
		var d: float = pair[1]
		b.pressed.connect(func(): offset_nudged.emit(d))
		row.add_child(b)
	var b_rst := _button("RESET", C_DIM, Vector2(95, 42), 15)
	b_rst.pressed.connect(func(): offset_reset.emit())
	row.add_child(b_rst)
	var b_done := _button("DONE", C_CYAN, Vector2(120, 42), 16)
	b_done.pressed.connect(func(): calib_done_pressed.emit())
	row.add_child(b_done)


# ---------------------------------------------------------------- API

func hide_all_screens() -> void:
	_select_panel.visible = false
	_bs_panel.visible = false
	_rhythm_box.visible = false
	_tut_box.visible = false
	_pause_panel.visible = false
	_results_panel.visible = false
	_calib_panel.visible = false


func update_modifiers(color_name: String, color_val: Color, speed: float, zen: bool, thrusts := true) -> void:
	_btn_color.text = "BLADE: %s" % color_name
	_btn_color.add_theme_stylebox_override("normal", _style_box(C_CARD, color_val, 2, 10))
	_btn_speed.text = "SPEED: %sx" % str(speed)
	_btn_zen.text = "ZEN (NO ARROWS)" if zen else "ARROWS: ON"
	_btn_thrusts.text = "THRUSTS: ON" if thrusts else "THRUSTS: OFF"
	if _btn_pause_thrusts != null:
		_btn_pause_thrusts.text = "6D THRUSTS: ON" if thrusts else "6D THRUSTS: OFF"


func show_song_select(songs: Array, selected: int, warnings: PackedStringArray, scores: Dictionary) -> void:
	hide_all_screens()
	_select_panel.visible = true
	_selected_idx = clampi(selected, 0, maxi(songs.size() - 1, 0))
	for c in _song_list_vb.get_children():
		c.queue_free()
	_song_buttons.clear()

	for i in songs.size():
		var s: Dictionary = songs[i]
		var tag := "BUILT-IN" if s["is_builtin"] else ("CUSTOM 1H" if s["is_standard_fallback"] else "CUSTOM")
		var best: Dictionary = scores.get(str(s["id"]), {})
		var best_txt := ""
		if not best.is_empty():
			best_txt = "   ★ %s (%d)" % [str(best.get("rank", "")), int(best.get("score", 0))]
		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(0, 58)
		btn.add_theme_font_size_override("font_size", 17)
		btn.add_theme_color_override("font_color", Color.WHITE)
		btn.text = "  %s — %s   |   %d BPM   |   %d notes   [%s]%s" % [
			s["title"], s["artist"], int(s["bpm"]), int(s["note_count"]), tag, best_txt]
		var idx := i
		btn.pressed.connect(func():
			_selected_idx = idx
			_refresh_card_styles()
			song_selected.emit(idx)
		)
		_song_list_vb.add_child(btn)
		_song_buttons.append(btn)
	_refresh_card_styles()

	if warnings.size() > 0:
		_songs_info_lbl.text = "%d songs loaded  |  Skipped: %s" % [songs.size(), "; ".join(warnings)]
	else:
		_songs_info_lbl.text = "%d songs ready  |  Drop any .mp3/.ogg/.wav onto this window to auto-chart & play." % songs.size()


func update_difficulties(diffs: Array, selected_d: int, song_id: String, scores: Dictionary) -> void:
	_selected_diff = clampi(selected_d, 0, maxi(diffs.size() - 1, 0))
	for c in _diff_row.get_children():
		c.queue_free()
	_diff_buttons.clear()
	var lbl := _label(15, C_DIM, false)
	lbl.text = "DIFFICULTY:"
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_diff_row.add_child(lbl)
	for i in diffs.size():
		var d: Dictionary = diffs[i]
		var dname := str(d["name"])
		var best: Dictionary = scores.get("%s::%s" % [song_id, dname], {})
		var star := " ★%s" % str(best.get("rank", "")) if not best.is_empty() else ""
		var col := Color(0.35, 0.95, 0.55) if dname == "Easy" else (C_CYAN if dname == "Normal" else (C_GOLD if dname == "Hard" else C_MAG))
		var b := _button("%s (%d)%s" % [dname.to_upper(), int(d["note_count"]), star], col, Vector2(130, 38), 13)
		var idx := i
		b.pressed.connect(func():
			_selected_diff = idx
			_refresh_diff_styles(diffs)
			difficulty_selected.emit(idx)
		)
		_diff_row.add_child(b)
		_diff_buttons.append(b)
	_refresh_diff_styles(diffs)


func _refresh_diff_styles(diffs: Array) -> void:
	for i in _diff_buttons.size():
		var sel := i == _selected_diff
		var dname := str(diffs[i]["name"])
		var col := Color(0.35, 0.95, 0.55) if dname == "Easy" else (C_CYAN if dname == "Normal" else (C_GOLD if dname == "Hard" else C_MAG))
		_diff_buttons[i].add_theme_stylebox_override("normal", _style_box(col * Color(1, 1, 1, 0.32) if sel else C_CARD, col if sel else Color(0.25, 0.3, 0.42), 2 if sel else 1, 8))


func _refresh_card_styles() -> void:
	for i in _song_buttons.size():
		var sel := i == _selected_idx
		_song_buttons[i].add_theme_stylebox_override("normal", _style_box(C_CARD_SEL if sel else C_CARD, C_CYAN if sel else Color(0.2, 0.28, 0.45), 2 if sel else 1, 10))
		_song_buttons[i].add_theme_stylebox_override("hover", _style_box(C_CARD_SEL, C_CYAN, 2, 10))


func show_beatsaver() -> void:
	hide_all_screens()
	_bs_panel.visible = true
	_bs_input.grab_focus()


func set_beatsaver_status(msg: String) -> void:
	_bs_status.text = msg


func set_beatsaver_results(results: Array) -> void:
	for c in _bs_list_vb.get_children():
		c.queue_free()
	for entry in results:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		_bs_list_vb.add_child(row)
		var lbl := _label(16, Color.WHITE, false)
		var tag := "[OneSaber]" if entry["one_saber"] else "[Standard->1H]"
		lbl.text = "%s — %s   (%d BPM)  %s" % [entry["title"], entry["artist"], int(entry["bpm"]), tag]
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lbl)
		var dl := _button("DOWNLOAD", Color(0.35, 0.95, 0.55), Vector2(140, 40), 14)
		var e: Dictionary = entry
		dl.pressed.connect(func(): beatsaver_download_pressed.emit(e))
		row.add_child(dl)


func show_rhythm_hud(title: String) -> void:
	hide_all_screens()
	_rhythm_box.visible = true
	_song_hdr_lbl.text = title
	_countdown_lbl.visible = false


func update_rhythm_hud(score: int, combo: int, mult: int, acc: float, rank: String, prog: float, countdown: float) -> void:
	_score_lbl.text = "%d" % score
	_combo_lbl.text = "COMBO  %d" % combo
	_mult_lbl.text = "x%d" % mult
	_prog_bar.value = prog
	_acc_ring.set_values(acc, rank)
	if countdown > 0.0:
		_countdown_lbl.visible = true
		_countdown_lbl.text = "%d" % int(ceil(countdown))
	else:
		_countdown_lbl.visible = false


func show_tutorial_hud() -> void:
	hide_all_screens()
	_tut_box.visible = true
	_tut_prog_lbl.text = "Deflect 4 drone bolts (0 / 4)  —  or skip straight to songs"


func update_tutorial_progress(done: int, total: int) -> void:
	_tut_prog_lbl.text = "Deflect %d drone bolts (%d / %d)  —  or skip straight to songs" % [total, done, total]


func show_pause(music_v: float, sfx_v: float) -> void:
	_music_slider.set_value_no_signal(music_v)
	_sfx_slider.set_value_no_signal(sfx_v)
	_pause_panel.visible = true


func hide_pause() -> void:
	_pause_panel.visible = false


func show_results(res: Dictionary, is_new_best: bool) -> void:
	hide_all_screens()
	_results_panel.visible = true
	_res_title.text = "%s — %s" % [res["title"], res["artist"]]
	_res_rank.text = str(res["rank"]) + ("  NEW BEST!" if is_new_best else "")
	_res_stats.text = "Score  %d     Accuracy  %.1f%%\nMax Combo  %d\nGood  %d     Bad  %d     Miss  %d" % [
		res["score"], res["accuracy"], res["max_combo"], res["good"], res["bad"], res["miss"]]


func show_calibrator(offset_ms: float, mode_name: String) -> void:
	hide_all_screens()
	_calib_panel.visible = true
	_calib_offset_lbl.text = "%s Offset: %+d ms" % [mode_name, int(round(offset_ms))]


func update_calibrator(pulse: float, samples_done: int, offset_ms: float, mode_name: String) -> void:
	_calib_ring_lbl.modulate = Color(0.25, 0.92, 1.0, 0.35 + pulse * 0.65)
	_calib_offset_lbl.text = "%s Offset: %+d ms" % [mode_name, int(round(offset_ms))]
	_calib_hint_lbl.text = "Swing saber or press SPACE on every click  (%d / 8 samples)" % samples_done


func set_status(text: String) -> void:
	_status_lbl.text = text


func toggle_debug() -> void:
	_debug_lbl.visible = not _debug_lbl.visible


func set_debug(text: String) -> void:
	if _debug_lbl.visible:
		_debug_lbl.text = text


func popup(text: String, color: Color) -> void:
	var l := _label(30, color)
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var y := (_popup_i % 3) * 34.0
	_popup_i += 1
	_set_rect(l, Vector4(0.5, 0.16, 0.5, 0.16), Vector4(-260, y, 260, y + 36))
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "modulate:a", 0.0, 0.5).set_delay(0.25)
	tw.tween_property(l, "position:y", l.position.y - 44.0, 0.75)
	tw.chain().tween_callback(l.queue_free)
