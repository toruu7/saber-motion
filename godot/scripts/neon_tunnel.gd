extends Node3D
## Dark beat-reactive neon tunnel for Rhythm Mode + 3D hit-plane indicator + arrival reticles.
## Avoids SSAO/SSR so frame times stay flat during dense note streams.

const HIT_PLANE_Z := -1.05
const GRID_CENTER_Y := 1.48
const GRID_W := 1.72
const GRID_H := 1.24
const RETICLE_POOL := 16

var _rib_cyan_mat: StandardMaterial3D
var _rib_mag_mat: StandardMaterial3D
var _rail_mat: StandardMaterial3D
var _plane_frame_mat: StandardMaterial3D
var _reticles: Array[MeshInstance3D] = []
var _reticle_mats: Array[StandardMaterial3D] = []
var _aim_dot: MeshInstance3D
var _aim_dot_2: MeshInstance3D
var _arc_mesh := ImmediateMesh.new()
var _arc_node: MeshInstance3D
var _ribs: Array[Node3D] = []
var _scroll_z := 0.0


func _ready() -> void:
	_build_env()
	_build_tunnel()
	_build_hit_plane()
	_build_reticles()
	_build_aim_dot()
	_build_arc_renderer()


func _build_env() -> void:
	var we := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.012, 0.016, 0.038)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.22, 0.28, 0.45)
	e.ambient_light_energy = 0.55
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.tonemap_exposure = 1.05
	e.glow_enabled = true
	e.glow_intensity = 0.85
	e.glow_strength = 1.0
	e.glow_bloom = 0.05
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	e.glow_hdr_threshold = 1.05
	e.set_glow_level(1, 1.0)
	e.set_glow_level(2, 0.9)
	e.set_glow_level(3, 0.65)
	e.fog_enabled = true
	e.fog_light_color = Color(0.02, 0.03, 0.08)
	e.fog_density = 0.024
	we.environment = e
	add_child(we)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-40, 20, 0)
	key.light_color = Color(0.65, 0.82, 1.0)
	key.light_energy = 0.85
	add_child(key)


func _emissive(c: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	m.roughness = 0.25
	return m


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _build_tunnel() -> void:
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.035, 0.042, 0.075)
	floor_mat.metallic = 0.55
	floor_mat.roughness = 0.22

	var dark_metal := StandardMaterial3D.new()
	dark_metal.albedo_color = Color(0.04, 0.045, 0.08)
	dark_metal.metallic = 0.7
	dark_metal.roughness = 0.35

	_rib_cyan_mat = _emissive(Color(0.15, 0.85, 1.0), 1.8)
	_rib_mag_mat = _emissive(Color(0.95, 0.18, 0.72), 1.6)
	_rail_mat = _emissive(Color(0.2, 0.78, 1.0), 2.2)

	# Highway walkway
	_box(self, Vector3(2.8, 0.12, 62.0), Vector3(0.0, -0.06, -28.0), floor_mat)
	# Glowing side rails along the walkway
	_box(self, Vector3(0.07, 0.05, 62.0), Vector3(-1.38, 0.03, -28.0), _rail_mat)
	_box(self, Vector3(0.07, 0.05, 62.0), Vector3(1.38, 0.03, -28.0), _rail_mat)
	# Subtle lane dividers on the floor
	var lane_mat := _emissive(Color(0.15, 0.35, 0.65), 0.7)
	for lx in [-0.6, -0.2, 0.2, 0.6]:
		_box(self, Vector3(0.015, 0.01, 56.0), Vector3(lx, 0.01, -26.0), lane_mat)

	# 18 neon arched tunnel ribs receding into -Z
	for i in 18:
		var rib := Node3D.new()
		rib.position.z = -2.0 - i * 3.0
		add_child(rib)
		_ribs.append(rib)
		var mat := _rib_cyan_mat if i % 2 == 0 else _rib_mag_mat
		# Structural outer arch
		_box(rib, Vector3(0.22, 4.6, 0.22), Vector3(-3.6, 2.3, 0.0), dark_metal)
		_box(rib, Vector3(0.22, 4.6, 0.22), Vector3(3.6, 2.3, 0.0), dark_metal)
		_box(rib, Vector3(7.4, 0.22, 0.22), Vector3(0.0, 4.6, 0.0), dark_metal)
		# Inner neon strips
		_box(rib, Vector3(0.06, 4.3, 0.06), Vector3(-3.45, 2.25, 0.0), mat)
		_box(rib, Vector3(0.06, 4.3, 0.06), Vector3(3.45, 2.25, 0.0), mat)
		_box(rib, Vector3(6.9, 0.06, 0.06), Vector3(0.0, 4.45, 0.0), mat)

	# Distant glowing horizon ring
	var hring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 2.8
	tm.outer_radius = 2.95
	tm.rings = 64
	hring.mesh = tm
	hring.material_override = _rib_mag_mat
	hring.rotation.x = PI * 0.5
	hring.position = Vector3(0.0, 2.3, -55.0)
	add_child(hring)


func _build_hit_plane() -> void:
	_plane_frame_mat = _emissive(Color(0.25, 0.92, 1.0), 0.7)
	_plane_frame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_plane_frame_mat.albedo_color = Color(0.25, 0.92, 1.0, 0.28)

	var half_w := GRID_W * 0.5
	var half_h := GRID_H * 0.5
	var t := 0.008
	# Thin glowing frame at Z = HIT_PLANE_Z
	_box(self, Vector3(GRID_W, t, t), Vector3(0.0, GRID_CENTER_Y + half_h, HIT_PLANE_Z), _plane_frame_mat)
	_box(self, Vector3(GRID_W, t, t), Vector3(0.0, GRID_CENTER_Y - half_h, HIT_PLANE_Z), _plane_frame_mat)
	_box(self, Vector3(t, GRID_H, t), Vector3(-half_w, GRID_CENTER_Y, HIT_PLANE_Z), _plane_frame_mat)
	_box(self, Vector3(t, GRID_H, t), Vector3(half_w, GRID_CENTER_Y, HIT_PLANE_Z), _plane_frame_mat)
	# Floor strike line directly under HIT_PLANE_Z
	var strike_mat := _emissive(Color(0.4, 0.95, 1.0), 3.0)
	_box(self, Vector3(2.7, 0.025, 0.07), Vector3(0.0, 0.02, HIT_PLANE_Z), strike_mat)


func _build_reticles() -> void:
	var tm := TorusMesh.new()
	tm.inner_radius = 0.145
	tm.outer_radius = 0.165
	tm.rings = 28
	for i in RETICLE_POOL:
		var m := StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(0.35, 0.95, 1.0, 0.0)
		var mi := MeshInstance3D.new()
		mi.mesh = tm
		mi.material_override = m
		mi.rotation.x = PI * 0.5
		mi.visible = false
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_reticles.append(mi)
		_reticle_mats.append(m)


func update_visuals(dt: float, beat_pulse: float, active_notes: Array, song_time: float, mult := 1) -> void:
	# Combo-escalating neon color shift (cyan/magenta -> electric gold/violet at x4..x8)
	var boost := clampf(float(mult - 1) / 7.0, 0.0, 1.0)
	var c1 := Color(0.15, 0.85, 1.0).lerp(Color(1.0, 0.78, 0.22), boost * 0.65)
	var c2 := Color(0.95, 0.18, 0.72).lerp(Color(0.35, 0.95, 1.0), boost * 0.5)
	_rib_cyan_mat.emission = c1
	_rib_cyan_mat.albedo_color = c1
	_rib_mag_mat.emission = c2
	_rib_mag_mat.albedo_color = c2
	_rib_cyan_mat.emission_energy_multiplier = 1.4 + beat_pulse * (2.4 + boost * 1.4)
	_rib_mag_mat.emission_energy_multiplier = 1.2 + beat_pulse * (2.0 + boost * 1.2)
	_rail_mat.emission_energy_multiplier = 1.8 + beat_pulse * 1.8
	_plane_frame_mat.emission_energy_multiplier = 0.55 + beat_pulse * 0.55

	# Smoothly scroll tunnel ribs toward the player (faster at higher combo)
	_scroll_z = fmod(_scroll_z + dt * (5.0 + boost * 3.5), 3.0)
	for i in _ribs.size():
		_ribs[i].position.z = -2.0 - i * 3.0 + _scroll_z

	# Update pooled arrival reticles on the hit plane for approaching blocks
	var used := 0
	for n in active_notes:
		if used >= RETICLE_POOL:
			break
		var time_left: float = n.note_time - song_time
		if time_left < -0.05 or time_left > 0.95:
			continue
		var k := clampf(time_left / 0.95, 0.0, 1.0)
		var r := _reticles[used]
		var rm := _reticle_mats[used]
		r.visible = true
		r.position = Vector3(n.lane_pos.x, n.lane_pos.y, HIT_PLANE_Z + 0.01)
		var sc := 0.85 + k * 1.35
		r.scale = Vector3(sc, sc, sc)
		var alpha := (1.0 - k) * 0.85
		var col := Color(1.0, 0.35, 0.85, alpha) if n.cut_dir == 8 else Color(0.35, 0.95, 1.0, alpha)
		rm.albedo_color = col
		used += 1
	for j in range(used, RETICLE_POOL):
		_reticles[j].visible = false


func _build_aim_dot() -> void:
	var sm := SphereMesh.new()
	sm.radius = 0.032
	sm.height = 0.064
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.55, 0.96, 1.0, 0.85)
	_aim_dot = MeshInstance3D.new()
	_aim_dot.mesh = sm
	_aim_dot.material_override = m
	_aim_dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_aim_dot.visible = false
	add_child(_aim_dot)

	var m2 := StandardMaterial3D.new()
	m2.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m2.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m2.albedo_color = Color(1.0, 0.3, 0.7, 0.85)
	_aim_dot_2 = MeshInstance3D.new()
	_aim_dot_2.mesh = sm
	_aim_dot_2.material_override = m2
	_aim_dot_2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_aim_dot_2.visible = false
	add_child(_aim_dot_2)


func _build_arc_renderer() -> void:
	_arc_node = MeshInstance3D.new()
	_arc_node.mesh = _arc_mesh
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	_arc_node.material_override = mat
	_arc_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_arc_node)


func update_arcs(arcs: Array) -> void:
	_arc_mesh.clear_surfaces()
	if arcs.is_empty():
		return
	_arc_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for a in arcs:
		var p0: Vector3 = a["p0"]
		var p1: Vector3 = a["p1"]
		var col: Color = a["color"]
		var mid := (p0 + p1) * 0.5 + Vector3(0.0, 0.14, 0.0)
		var segs := 8
		var prev := p0
		for s in range(1, segs + 1):
			var u := float(s) / float(segs)
			var cur := (1.0 - u) * (1.0 - u) * p0 + 2.0 * (1.0 - u) * u * mid + u * u * p1
			var w := Vector3(0.045, 0.0, 0.0)
			_arc_mesh.surface_set_color(col)
			_arc_mesh.surface_add_vertex(prev - w)
			_arc_mesh.surface_add_vertex(prev + w)
			_arc_mesh.surface_add_vertex(cur + w)
			_arc_mesh.surface_add_vertex(prev - w)
			_arc_mesh.surface_add_vertex(cur + w)
			_arc_mesh.surface_add_vertex(cur - w)
			prev = cur
	_arc_mesh.surface_end()


func set_aim_point(pt_xy: Variant, pt2_xy: Variant = null) -> void:
	if _aim_dot != null:
		if pt_xy is Vector2:
			_aim_dot.visible = true
			_aim_dot.position = Vector3(pt_xy.x, pt_xy.y, HIT_PLANE_Z + 0.02)
		else:
			_aim_dot.visible = false
	if _aim_dot_2 != null:
		if pt2_xy is Vector2:
			_aim_dot_2.visible = true
			_aim_dot_2.position = Vector3(pt2_xy.x, pt2_xy.y, HIT_PLANE_Z + 0.02)
		else:
			_aim_dot_2.visible = false
