extends CanvasLayer
## Score / combo / shield HUD, connection status, popups and title overlay.

var _root: Control
var _vignette: ColorRect
var _score: Label
var _combo: Label
var _wave: Label
var _shield_lbl: Label
var _shield_bar: ProgressBar
var _shield_fill: StyleBoxFlat
var _status: Label
var _overlay: Panel
var _ov_title: Label
var _ov_body: Label
var _popup_i := 0


func _ready() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_vignette = ColorRect.new()
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.color = Color(1.0, 0.05, 0.05, 0.0)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_vignette)

	_score = _label(44, Color.WHITE)
	_set_rect(_score, Vector4(0, 0, 0, 0), Vector4(36, 18, 800, 76))
	_combo = _label(26, Color(0.45, 0.85, 1.0))
	_set_rect(_combo, Vector4(0, 0, 0, 0), Vector4(38, 76, 800, 112))

	_wave = _label(30, Color.WHITE)
	_wave.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_set_rect(_wave, Vector4(1, 0, 1, 0), Vector4(-460, 20, -36, 64))
	_shield_lbl = _label(18, Color(0.85, 0.92, 1.0))
	_shield_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_shield_lbl.text = "SHIELD"
	_set_rect(_shield_lbl, Vector4(1, 0, 1, 0), Vector4(-460, 66, -36, 92))

	_shield_bar = ProgressBar.new()
	_shield_bar.show_percentage = false
	_shield_bar.max_value = 100.0
	_shield_bar.value = 100.0
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.03, 0.05, 0.09, 0.7)
	bg.set_corner_radius_all(4)
	_shield_fill = StyleBoxFlat.new()
	_shield_fill.bg_color = Color(0.3, 0.8, 1.0)
	_shield_fill.set_corner_radius_all(4)
	_shield_bar.add_theme_stylebox_override("background", bg)
	_shield_bar.add_theme_stylebox_override("fill", _shield_fill)
	_shield_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_shield_bar)
	_set_rect(_shield_bar, Vector4(1, 0, 1, 0), Vector4(-460, 96, -36, 114))

	_status = _label(17, Color(0.85, 0.9, 1.0))
	_set_rect(_status, Vector4(0, 1, 1, 1), Vector4(36, -48, -36, -16))

	_overlay = Panel.new()
	var ob := StyleBoxFlat.new()
	ob.bg_color = Color(0.015, 0.025, 0.05, 0.8)
	_overlay.add_theme_stylebox_override("panel", ob)
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_overlay)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(center)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 22)
	center.add_child(vb)
	_ov_title = _label(68, Color(0.4, 0.85, 1.0), false)
	_ov_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_ov_title)
	_ov_body = _label(23, Color(0.92, 0.95, 1.0), false)
	_ov_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_ov_body)
	set_hud_visible(false)


func _label(size: int, color: Color, add := true) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0.0, 0.02, 0.06, 0.85))
	l.add_theme_constant_override("outline_size", maxi(4, int(size / 6.0)))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if add:
		_root.add_child(l)
	return l


## anchors = (left, top, right, bottom); offsets = (left, top, right, bottom)
func _set_rect(c: Control, anchors: Vector4, offsets: Vector4) -> void:
	c.anchor_left = anchors.x
	c.anchor_top = anchors.y
	c.anchor_right = anchors.z
	c.anchor_bottom = anchors.w
	c.offset_left = offsets.x
	c.offset_top = offsets.y
	c.offset_right = offsets.z
	c.offset_bottom = offsets.w


func set_hud_visible(v: bool) -> void:
	_score.visible = v
	_combo.visible = v
	_wave.visible = v
	_shield_lbl.visible = v
	_shield_bar.visible = v


func set_stats(score: int, mult: int, streak: int, shield: float, wave: int) -> void:
	_score.text = "%d" % score
	_combo.text = "x%d   streak %d" % [mult, streak]
	_wave.text = "WAVE %d" % wave
	_shield_bar.value = shield
	_shield_fill.bg_color = Color(1.0, 0.3, 0.25) if shield < 30.0 else Color(0.3, 0.8, 1.0)


func set_status(text: String) -> void:
	_status.text = text


func show_overlay(title: String, body: String) -> void:
	_ov_title.text = title
	_ov_body.text = body
	_overlay.visible = true


func hide_overlay() -> void:
	_overlay.visible = false


func damage_flash() -> void:
	_vignette.color.a = 0.38
	var tw := create_tween()
	tw.tween_property(_vignette, "color:a", 0.0, 0.45)


func popup(text: String, color: Color, size := 40) -> void:
	var l := _label(size, color)
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var y := 0.0 + (_popup_i % 3) * (size + 8)
	_popup_i += 1
	_set_rect(l, Vector4(0.5, 0.26, 0.5, 0.26), Vector4(-600, y, 600, y + size + 16))
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "modulate:a", 0.0, 0.7).set_delay(0.45)
	tw.tween_property(l, "position:y", l.position.y - 60.0, 1.15)
	tw.chain().tween_callback(l.queue_free)
