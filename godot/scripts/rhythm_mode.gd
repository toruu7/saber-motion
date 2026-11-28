extends Node3D
## Single-hand (or Dual-Phone) 3-DOF Beat Saber-style rhythm mode.
## Features: audio-clock sync, dual 2D-hit-plane + 3D-swept collision, sustained melody arcs,
## slash-line flash juice, interactive Music reactivity, Zen/Speed modifiers, and autoplay.

signal finished(results: Dictionary)
signal cut_feedback(text: String, color: Color)
signal fov_kick(amount: float)

const TunnelScript := preload("res://scripts/neon_tunnel.gd")
const BlockScript := preload("res://scripts/note_block.gd")
const ConductorScript := preload("res://scripts/song_conductor.gd")
const MotionLinkScript := preload("res://scripts/motion_link.gd")
const SparkShader := preload("res://shaders/spark.gdshader")

const HIT_PLANE_Z := -1.05
const SPAWN_LEAD_S := 2.4
const HIT_WINDOW_S := 0.32
const MISS_AFTER_S := 0.36
const BLOCK_RADIUS_3D := 0.34
const HIT_PLANE_RADIUS := 0.34
const MAX_ANGLE_ERR_DEG := 82.0
const MIN_SPEED_PHONE := 1.3
const MIN_SPEED_MOUSE := 0.7
const CELL_X := 0.36
const CELL_Y := 0.32
const BASE_Y := 1.18

var tunnel: TunnelScript
var conductor: ConductorScript
var song: Dictionary = {}
var active_blocks: Array = []

var score := 0
var combo := 0
var max_combo := 0
var good_cuts := 0
var bad_cuts := 0
var misses := 0
var earned_pts := 0.0
var max_pts := 0.0
var last_cut_debug := {}
var zen_no_arrows := false

var _notes: Array = []
var _spawn_idx := 0
var _njs := 12.0
var _plane_hist: Array[Vector2] = []
var _plane_hist_2: Array[Vector2] = []
var _have_prev_plane := false
var _prev_plane_xy := Vector2.ZERO
var _have_prev_plane_2 := false
var _prev_plane_xy_2 := Vector2.ZERO
var _spark_mat: ShaderMaterial
var _spark_mesh: BoxMesh
var _spark_ramp: Gradient
var _auto_q := Quaternion.IDENTITY
var _music_muffle_t := 0.0
var _music_boost_t := 0.0
var _base_music_db := -1.0
var _hit_surge := 0.0
var _arc_tick_t := 0.0


func _ready() -> void:
	tunnel = TunnelScript.new()
	add_child(tunnel)
	conductor = ConductorScript.new()
	add_child(conductor)
	conductor.song_finished.connect(_on_song_finished)
	_make_spark_assets()


func start(song_dict: Dictionary, stream: AudioStream, offset_ms: float, song_speed := 1.0, zen := false) -> void:
	_clear_blocks()
	song = song_dict
	_notes = song_dict["notes"]
	_njs = float(song_dict.get("njs", 12.0))
	zen_no_arrows = zen
	_spawn_idx = 0
	score = 0
	combo = 0
	max_combo = 0
	good_cuts = 0
	bad_cuts = 0
	misses = 0
	earned_pts = 0.0
	max_pts = 0.0
	last_cut_debug = {}
	_plane_hist.clear()
	_plane_hist_2.clear()
	_have_prev_plane = false
	_have_prev_plane_2 = false
	_music_muffle_t = 0.0
	_music_boost_t = 0.0
	_hit_surge = 0.0
	_arc_tick_t = 0.0
	var m_idx := AudioServer.get_bus_index("Music")
	if m_idx >= 0:
		_base_music_db = AudioServer.get_bus_volume_db(m_idx)
		AudioServer.set_bus_effect_enabled(m_idx, 0, false)
	conductor.start_song(stream, float(song_dict["bpm"]), float(song_dict["duration"]), offset_ms, song_speed)


func stop() -> void:
	conductor.stop_song()
	_restore_music_bus()
	tunnel.update_arcs([])
	_clear_blocks()


func _restore_music_bus() -> void:
	var m_idx := AudioServer.get_bus_index("Music")
	if m_idx >= 0:
		AudioServer.set_bus_volume_db(m_idx, _base_music_db)
		AudioServer.set_bus_effect_enabled(m_idx, 0, false)


func lane_to_world(col: int, row: int) -> Vector3:
	return Vector3((float(col) - 1.5) * CELL_X, BASE_Y + float(row) * CELL_Y, HIT_PLANE_Z)


func accuracy() -> float:
	if max_pts <= 0.0:
		return 1.0
	return clampf(earned_pts / max_pts, 0.0, 1.0)


func rank_letter() -> String:
	var a := accuracy() * 100.0
	if a >= 95.0:
		return "S+"
	if a >= 90.0:
		return "S"
	if a >= 80.0:
		return "A"
	if a >= 70.0:
		return "B"
	if a >= 55.0:
		return "C"
	return "D"


func multiplier() -> int:
	return 1 + mini(int(combo / 6.0), 7)


func progress() -> float:
	if conductor.duration <= 0.01:
		return 0.0
	return clampf(conductor.song_time / conductor.duration, 0.0, 1.0)


func _blade_hit_plane_xy(saber: Node3D) -> Vector2:
	var b: Vector3 = saber.base_now
	var tip: Vector3 = saber.tip_now
	var d := tip - b
	if d.z >= -0.05:
		return Vector2(tip.x, tip.y)
	var k := (HIT_PLANE_Z - b.z) / d.z
	if k < 0.0 or k > 2.2:
		return Vector2(tip.x, tip.y)
	var p := b + d * k
	return Vector2(clampf(p.x, -1.4, 1.4), clampf(p.y, 0.4, 2.5))


func _seg_dist_2d(a: Vector2, b: Vector2, p: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.00001:
		return a.distance_to(p)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return (a + ab * t).distance_to(p)


func step(dt: float, saber: Node3D, link: Node, sfx: Node, using_phone: bool, saber2: Node3D = null) -> void:
	conductor.step(dt)
	var t := conductor.song_time

	var cur_plane_xy := _blade_hit_plane_xy(saber)
	var cur_plane_xy_2 := Vector2.ZERO
	var has_s2: bool = saber2 != null and saber2.visible and bool(saber2.is_blade_live())
	if has_s2:
		cur_plane_xy_2 = _blade_hit_plane_xy(saber2)
		if not _have_prev_plane_2:
			_prev_plane_xy_2 = cur_plane_xy_2
			_have_prev_plane_2 = true
		_plane_hist_2.push_front(cur_plane_xy_2)
		if _plane_hist_2.size() > 6:
			_plane_hist_2.pop_back()

	tunnel.set_aim_point(cur_plane_xy if saber.is_blade_live() else null, cur_plane_xy_2 if has_s2 else null)
	if not _have_prev_plane:
		_prev_plane_xy = cur_plane_xy
		_have_prev_plane = true
	_plane_hist.push_front(cur_plane_xy)
	if _plane_hist.size() > 6:
		_plane_hist.pop_back()

	var arcs: Array = []
	if not conductor.paused and conductor.playing:
		while _spawn_idx < _notes.size() and float(_notes[_spawn_idx]["time"]) <= t + SPAWN_LEAD_S:
			var nd: Dictionary = _notes[_spawn_idx]
			_spawn_idx += 1
			var blk := BlockScript.new()
			add_child(blk)
			var lp := lane_to_world(int(nd["x"]), int(nd["y"]))
			var cut_d := 8 if zen_no_arrows else int(nd["cut"])
			var b_col := int(nd.get("color", 0 if int(nd["x"]) <= 1 else 1))
			blk.setup(float(nd["time"]), cut_d, lp, b_col)
			var pos0 := Vector3(lp.x, lp.y - 0.5, HIT_PLANE_Z - (blk.note_time - t) * _njs)
			blk.position = pos0
			blk.prev_pos = pos0
			active_blocks.append(blk)

		for i in range(active_blocks.size() - 1, -1, -1):
			var blk: BlockScript = active_blocks[i]
			var dt_hit := blk.note_time - t
			blk.prev_pos = blk.position
			# Beat Saber signature jump-in: rise smoothly from below the lane during initial spawn
			var spawn_age := SPAWN_LEAD_S - dt_hit
			var jump_k := clampf(spawn_age / 0.42, 0.0, 1.0)
			var ease_k := 1.0 - pow(1.0 - jump_k, 3.0)
			var y_off := (1.0 - ease_k) * -0.55
			var sc := 0.55 + 0.45 * ease_k
			blk.scale = Vector3(sc, sc, sc)
			blk.position = Vector3(blk.lane_pos.x, blk.lane_pos.y + y_off, HIT_PLANE_Z - dt_hit * _njs)

			if absf(dt_hit) <= HIT_WINDOW_S:
				var hit_res := _check_saber_hit(blk, dt_hit, saber, _prev_plane_xy, cur_plane_xy, _plane_hist, using_phone, false)
				if not hit_res["hit"] and has_s2:
					hit_res = _check_saber_hit(blk, dt_hit, saber2, _prev_plane_xy_2, cur_plane_xy_2, _plane_hist_2, true, true)
				if hit_res["hit"]:
					_judge_cut(blk, hit_res["point"], dt_hit, hit_res["saber"], hit_res["hist"], link, sfx, hit_res["phone"], hit_res["is_p2"])
					active_blocks.remove_at(i)
					blk.queue_free()
					continue

			if dt_hit < -MISS_AFTER_S:
				_on_miss(blk, link, sfx)
				active_blocks.remove_at(i)
				blk.queue_free()

		# Build sustained melody arcs connecting consecutive flowing notes (0.38s .. 0.90s apart)
		_arc_tick_t += dt
		for i in range(active_blocks.size() - 1):
			var b0: BlockScript = active_blocks[i]
			var b1: BlockScript = active_blocks[i + 1]
			var gap := b1.note_time - b0.note_time
			if gap >= 0.38 and gap <= 0.90:
				var col := Color(0.25, 0.92, 1.0, 0.35) if b0.cut_dir != 8 else Color(1.0, 0.32, 0.82, 0.4)
				arcs.append({"p0": b0.position, "p1": b1.position, "color": col})
				# Award gentle glide bonus when blade tracks through an active arc passing the hit plane
				if b0.note_time <= t + 0.15 and b1.note_time >= t - 0.1 and _arc_tick_t >= 0.12:
					var u := clampf((t - b0.note_time) / maxf(gap, 0.01), 0.0, 1.0)
					var arc_xy := Vector2(b0.lane_pos.x, b0.lane_pos.y).lerp(Vector2(b1.lane_pos.x, b1.lane_pos.y), u)
					if cur_plane_xy.distance_to(arc_xy) < 0.35:
						_arc_tick_t = 0.0
						score += 5 * multiplier()
						_hit_surge = maxf(_hit_surge, 0.3)
						link.send_haptic(MotionLinkScript.Haptic.ARC_TICK, 150, 12)

	_prev_plane_xy = cur_plane_xy
	if has_s2:
		_prev_plane_xy_2 = cur_plane_xy_2
	_update_music_reactivity(dt)
	tunnel.update_arcs(arcs)
	tunnel.update_visuals(dt, clampf(conductor.beat_pulse + _hit_surge, 0.0, 1.4), active_blocks, t, multiplier())


func _check_saber_hit(blk: BlockScript, dt_hit: float, sb: Node3D, p_prev: Vector2, p_cur: Vector2, hist: Array[Vector2], is_phone: bool, is_p2: bool) -> Dictionary:
	if not sb.is_blade_live():
		return {"hit": false}
	var did_hit := false
	var hit_pt := Vector3(blk.lane_pos.x, blk.lane_pos.y, HIT_PLANE_Z)
	if _seg_dist_2d(p_prev, p_cur, Vector2(blk.lane_pos.x, blk.lane_pos.y)) <= HIT_PLANE_RADIUS:
		did_hit = true
	else:
		var hit3d: Dictionary = sb.sweep_test(blk.prev_pos, blk.position, Vector3.FORWARD, BlockScript.SIZE * 0.65, BLOCK_RADIUS_3D)
		if hit3d["hit"]:
			did_hit = true
			hit_pt = hit3d["point"]
	if not did_hit:
		return {"hit": false}
	var min_spd := MIN_SPEED_PHONE if is_phone else MIN_SPEED_MOUSE
	var eff_spd := maxf(sb.swing_speed as float, _best_swipe_xy(hist).length() * 14.0)
	if eff_spd < min_spd and dt_hit > -0.06:
		return {"hit": false}
	return {"hit": true, "point": hit_pt, "saber": sb, "hist": hist, "phone": is_phone, "is_p2": is_p2}


func _update_music_reactivity(dt: float) -> void:
	_hit_surge = maxf(0.0, _hit_surge - dt * 4.5)
	var m_idx := AudioServer.get_bus_index("Music")
	if m_idx < 0:
		return
	if _music_muffle_t > 0.0:
		_music_muffle_t = maxf(0.0, _music_muffle_t - dt)
		var k := _music_muffle_t / 0.45
		AudioServer.set_bus_volume_db(m_idx, _base_music_db - 7.5 * k)
		AudioServer.set_bus_effect_enabled(m_idx, 0, _music_muffle_t > 0.05)
	elif _music_boost_t > 0.0:
		_music_boost_t = maxf(0.0, _music_boost_t - dt)
		var k := _music_boost_t / 0.18
		AudioServer.set_bus_volume_db(m_idx, _base_music_db + 1.8 * k)
		AudioServer.set_bus_effect_enabled(m_idx, 0, false)
	else:
		AudioServer.set_bus_volume_db(m_idx, _base_music_db)
		AudioServer.set_bus_effect_enabled(m_idx, 0, false)


func _best_swipe_xy(hist: Array[Vector2]) -> Vector2:
	if hist.size() < 2:
		return Vector2.ZERO
	var cur := hist[0]
	var best := Vector2.ZERO
	for idx in range(1, hist.size()):
		var v := cur - hist[idx]
		if v.length_squared() > best.length_squared():
			best = v
	return best


func _judge_cut(blk: BlockScript, point: Vector3, dt_hit: float, saber: Node3D, hist: Array[Vector2], link: Node, sfx: Node, using_phone: bool, is_p2: bool) -> void:
	max_pts += 100.0
	var swipe_xy := _best_swipe_xy(hist)
	var min_spd := MIN_SPEED_PHONE if using_phone else MIN_SPEED_MOUSE
	var speed: float = saber.swing_speed
	var eff_speed := maxf(speed, swipe_xy.length() * 14.0)

	var is_dot := blk.cut_dir == 8
	var angle_err_deg := 0.0
	if not is_dot:
		var want := blk.expected_cut_vec()
		if swipe_xy.length() < 0.012:
			angle_err_deg = 180.0
		else:
			angle_err_deg = rad_to_deg(absf(swipe_xy.normalized().angle_to(want)))

	var timing_ms := dt_hit * 1000.0
	var speed_ok := eff_speed >= min_spd
	var dir_ok := is_dot or angle_err_deg <= MAX_ANGLE_ERR_DEG

	if speed_ok and dir_ok:
		var angle_pts := 45.0 if is_dot else 45.0 * clampf(1.0 - angle_err_deg / MAX_ANGLE_ERR_DEG, 0.0, 1.0)
		var speed_pts := 30.0 * clampf(eff_speed / 7.5, 0.0, 1.0)
		var timing_pts := 25.0 * clampf(1.0 - absf(dt_hit) / HIT_WINDOW_S, 0.0, 1.0)
		var cut_pts := clampi(int(round(angle_pts + speed_pts + timing_pts)), 20, 100)
		earned_pts += float(cut_pts)
		combo += 1
		max_combo = maxi(max_combo, combo)
		good_cuts += 1
		score += cut_pts * multiplier()
		var cut_dir_v := swipe_xy if swipe_xy.length() > 0.01 else blk.expected_cut_vec()
		saber.trigger_impact(Vector3(cut_dir_v.x, cut_dir_v.y, 0.0), clampf(float(cut_pts) / 90.0, 0.4, 1.15), true)
		blk.spawn_sliced_halves(self, cut_dir_v)
		_spawn_slash_line(point, cut_dir_v, Color(1.0, 0.9, 0.45) if cut_pts >= 85 else Color(0.55, 0.96, 1.0))
		var col := Color(1.0, 0.85, 0.35) if cut_pts >= 85 else Color(0.4, 0.92, 1.0)
		_spawn_sparks(point, col, 28)
		_music_muffle_t = 0.0
		_music_boost_t = 0.18
		_hit_surge = 0.75
		if multiplier() >= 4:
			fov_kick.emit(1.6 if multiplier() >= 8 else 0.9)
		sfx.play("slice_good", null, -0.5, randf_range(0.96, 1.04))
		var hap_amp := clampi(150 + int(cut_pts * 1.05), 160, 255)
		if is_p2:
			link.send_haptic_2(MotionLinkScript.Haptic.SLASH, hap_amp, 35)
		else:
			link.send_haptic(MotionLinkScript.Haptic.SLASH, hap_amp, 35)
		cut_feedback.emit("%d" % cut_pts, col)
		last_cut_debug = {"timing_ms": int(timing_ms), "speed": snappedf(eff_speed, 0.1), "ang_deg": int(angle_err_deg), "res": "GOOD %d" % cut_pts}
	else:
		combo = 0
		bad_cuts += 1
		var reason := "TOO SLOW" if not speed_ok else "WRONG DIR"
		saber.trigger_impact(Vector3(0, 0, 1), 0.95, false)
		_spawn_sparks(point, Color(1.0, 0.35, 0.2), 16)
		_music_boost_t = 0.0
		_music_muffle_t = 0.45
		sfx.play("slice_bad", null, -5.0)
		if is_p2:
			link.send_haptic_2(MotionLinkScript.Haptic.BLOCK, 170, 45)
		else:
			link.send_haptic(MotionLinkScript.Haptic.BLOCK, 170, 45)
		cut_feedback.emit(reason, Color(1.0, 0.45, 0.25))
		last_cut_debug = {"timing_ms": int(timing_ms), "speed": snappedf(eff_speed, 0.1), "ang_deg": int(angle_err_deg), "res": reason}


func _on_miss(_blk: BlockScript, link: Node, sfx: Node) -> void:
	max_pts += 100.0
	combo = 0
	misses += 1
	_music_boost_t = 0.0
	_music_muffle_t = 0.45
	sfx.play("slice_bad", null, -7.0, 0.8)
	link.send_haptic(MotionLinkScript.Haptic.PLAYER_HIT, 160, 70)
	cut_feedback.emit("MISS", Color(1.0, 0.25, 0.25))
	last_cut_debug = {"timing_ms": -360, "speed": 0.0, "ang_deg": 0, "res": "MISS"}


func _on_song_finished() -> void:
	_restore_music_bus()
	finished.emit({
		"id": str(song.get("id", "")),
		"title": str(song.get("title", "")),
		"artist": str(song.get("artist", "")),
		"score": score,
		"accuracy": accuracy() * 100.0,
		"rank": rank_letter(),
		"max_combo": max_combo,
		"good": good_cuts,
		"bad": bad_cuts,
		"miss": misses,
	})


func _spawn_slash_line(pos: Vector3, cut_xy: Vector2, col: Color) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.55, 0.024, 0.01)
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = col
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	mi.global_position = Vector3(pos.x, pos.y, HIT_PLANE_Z + 0.03)
	mi.rotation.z = atan2(cut_xy.y, cut_xy.x) if cut_xy.length_squared() > 0.001 else 0.0
	var tw := mi.create_tween()
	tw.set_parallel(true)
	tw.tween_property(mi, "scale", Vector3(1.5, 0.05, 1.0), 0.16)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.16)
	tw.chain().tween_callback(mi.queue_free)


func autoplay_orientation(dt: float, hand: Vector3) -> Quaternion:
	var t := conductor.song_time
	var target_blk: BlockScript = null
	var best_dt := 999.0
	for b in active_blocks:
		var dt_hit: float = b.note_time - t
		if dt_hit > -0.08 and dt_hit < best_dt:
			best_dt = dt_hit
			target_blk = b

	var aim := Vector3(0.0, 0.15, -1.0).normalized()
	if target_blk != null:
		var cv := target_blk.expected_cut_vec()
		if cv.length_squared() < 0.01:
			cv = Vector2(0.0, -1.0)
		var phase := clampf(best_dt / 0.14, -1.0, 1.0)
		var offset := Vector3(-cv.x, -cv.y, 0.0) * phase * 0.42
		var world_pt := target_blk.lane_pos + offset
		aim = (world_pt - hand).normalized()

	var up := Vector3.UP if absf(aim.y) < 0.95 else Vector3.BACK
	var q_tgt := Basis.looking_at(aim, up).get_rotation_quaternion()
	_auto_q = _auto_q.slerp(q_tgt, 1.0 - exp(-dt * 24.0))
	return _auto_q


func _clear_blocks() -> void:
	for b in active_blocks:
		if is_instance_valid(b):
			b.queue_free()
	active_blocks.clear()


func _make_spark_assets() -> void:
	_spark_mat = ShaderMaterial.new()
	_spark_mat.shader = SparkShader
	_spark_mesh = BoxMesh.new()
	_spark_mesh.size = Vector3(0.006, 0.05, 0.006)
	_spark_mesh.material = _spark_mat
	_spark_ramp = Gradient.new()
	_spark_ramp.set_color(0, Color(1, 1, 1, 1))
	_spark_ramp.set_color(1, Color(1, 1, 1, 0))


func _spawn_sparks(pos: Vector3, color: Color, amount: int) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = 0.35
	p.mesh = _spark_mesh
	p.particle_flag_align_y = true
	p.direction = Vector3(0, 0, 1)
	p.spread = 85.0
	p.initial_velocity_min = 1.8
	p.initial_velocity_max = 5.5
	p.gravity = Vector3(0.0, -6.0, 0.0)
	p.color = color
	p.color_ramp = _spark_ramp
	add_child(p)
	p.global_position = pos
	p.emitting = true
	get_tree().create_timer(0.8).timeout.connect(p.queue_free)
