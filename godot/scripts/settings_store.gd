extends RefCounted
## Persistent user settings (latency offsets, audio bus volumes, tutorial flag).

const PATH := "user://settings.cfg"

var offset_phone_ms := 0.0
var offset_mouse_ms := 0.0
var music_vol := 0.85
var sfx_vol := 0.9
var tutorial_seen := false


func load_from_disk() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		apply_audio_buses()
		return
	offset_phone_ms = float(cfg.get_value("timing", "offset_phone_ms", 0.0))
	offset_mouse_ms = float(cfg.get_value("timing", "offset_mouse_ms", 0.0))
	music_vol = clampf(float(cfg.get_value("audio", "music_vol", 0.85)), 0.0, 1.0)
	sfx_vol = clampf(float(cfg.get_value("audio", "sfx_vol", 0.9)), 0.0, 1.0)
	tutorial_seen = bool(cfg.get_value("ux", "tutorial_seen", false))
	apply_audio_buses()


func save_to_disk() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("timing", "offset_phone_ms", offset_phone_ms)
	cfg.set_value("timing", "offset_mouse_ms", offset_mouse_ms)
	cfg.set_value("audio", "music_vol", music_vol)
	cfg.set_value("audio", "sfx_vol", sfx_vol)
	cfg.set_value("ux", "tutorial_seen", tutorial_seen)
	cfg.save(PATH)
	apply_audio_buses()


func get_offset_ms(using_phone: bool) -> float:
	return offset_phone_ms if using_phone else offset_mouse_ms


func set_offset_ms(using_phone: bool, val: float) -> void:
	var clamped := clampf(val, -250.0, 250.0)
	if using_phone:
		offset_phone_ms = clamped
	else:
		offset_mouse_ms = clamped
	save_to_disk()


func apply_audio_buses() -> void:
	var m_idx := AudioServer.get_bus_index("Music")
	if m_idx >= 0:
		AudioServer.set_bus_volume_db(m_idx, linear_to_db(maxf(music_vol, 0.0001)))
	var s_idx := AudioServer.get_bus_index("SFX")
	if s_idx >= 0:
		AudioServer.set_bus_volume_db(s_idx, linear_to_db(maxf(sfx_vol, 0.0001)))
