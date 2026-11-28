extends RefCounted
## Persistent user settings, play modifiers, blade customization, and per-song high scores.

const PATH := "user://settings.cfg"

const BLADE_PRESETS: Array[Dictionary] = [
	{"name": "Cyan", "color": Color(0.2, 0.78, 1.0)},
	{"name": "Emerald", "color": Color(0.18, 0.95, 0.45)},
	{"name": "Purple", "color": Color(0.72, 0.25, 1.0)},
	{"name": "Crimson", "color": Color(1.0, 0.16, 0.22)},
	{"name": "Gold", "color": Color(1.0, 0.78, 0.18)},
]

const SPEED_OPTIONS: Array[float] = [0.85, 1.0, 1.2]

var offset_phone_ms := 0.0
var offset_mouse_ms := 0.0
var music_vol := 0.85
var sfx_vol := 0.9
var tutorial_seen := false
var blade_color_idx := 0
var speed_idx := 1 # 1.0x
var zen_no_arrows := false
var thrusts_enabled := true
var high_scores: Dictionary = {} # song_key -> {"score": int, "acc": float, "rank": String}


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
	blade_color_idx = clampi(int(cfg.get_value("style", "blade_color_idx", 0)), 0, BLADE_PRESETS.size() - 1)
	speed_idx = clampi(int(cfg.get_value("mods", "speed_idx", 1)), 0, SPEED_OPTIONS.size() - 1)
	zen_no_arrows = bool(cfg.get_value("mods", "zen_no_arrows", false))
	thrusts_enabled = bool(cfg.get_value("mods", "thrusts_enabled", true))
	if cfg.has_section("scores"):
		for k in cfg.get_section_keys("scores"):
			var v = cfg.get_value("scores", k, {})
			if typeof(v) == TYPE_DICTIONARY:
				high_scores[k] = v
	apply_audio_buses()


func save_to_disk() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("timing", "offset_phone_ms", offset_phone_ms)
	cfg.set_value("timing", "offset_mouse_ms", offset_mouse_ms)
	cfg.set_value("audio", "music_vol", music_vol)
	cfg.set_value("audio", "sfx_vol", sfx_vol)
	cfg.set_value("ux", "tutorial_seen", tutorial_seen)
	cfg.set_value("style", "blade_color_idx", blade_color_idx)
	cfg.set_value("mods", "speed_idx", speed_idx)
	cfg.set_value("mods", "zen_no_arrows", zen_no_arrows)
	cfg.set_value("mods", "thrusts_enabled", thrusts_enabled)
	for k in high_scores.keys():
		cfg.set_value("scores", k, high_scores[k])
	cfg.save(PATH)
	apply_audio_buses()


func blade_color() -> Color:
	return BLADE_PRESETS[blade_color_idx]["color"]


func blade_color_name() -> String:
	return str(BLADE_PRESETS[blade_color_idx]["name"])


func cycle_blade_color() -> void:
	blade_color_idx = (blade_color_idx + 1) % BLADE_PRESETS.size()
	save_to_disk()


func song_speed() -> float:
	return SPEED_OPTIONS[speed_idx]


func cycle_speed() -> void:
	speed_idx = (speed_idx + 1) % SPEED_OPTIONS.size()
	save_to_disk()


func toggle_zen() -> void:
	zen_no_arrows = not zen_no_arrows
	save_to_disk()


func toggle_thrusts() -> void:
	thrusts_enabled = not thrusts_enabled
	save_to_disk()


func record_score(song_key: String, sc: int, acc: float, rank: String) -> bool:
	var prev: Dictionary = high_scores.get(song_key, {})
	if prev.is_empty() or sc > int(prev.get("score", -1)):
		high_scores[song_key] = {"score": sc, "acc": snappedf(acc, 0.1), "rank": rank}
		save_to_disk()
		return true
	return false


func get_best_score(song_key: String) -> Dictionary:
	return high_scores.get(song_key, {})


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
