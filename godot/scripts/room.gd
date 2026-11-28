extends RefCounted
## Builds the bright sci-fi training bay procedurally.

const PanelShader := preload("res://shaders/panel.gdshader")
const StarShader := preload("res://shaders/starfield.gdshader")

const X := 6.0
const H := 5.0
const ZF := -18.0
const ZB := 4.0


static func _box(root: Node3D, size: Vector3, pos: Vector3, mat: Material, shadows := true) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	return mi


static func _panel(base: Color, seam: Color, size: float, rough: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = PanelShader
	m.set_shader_parameter("base_color", base)
	m.set_shader_parameter("seam_color", seam)
	m.set_shader_parameter("panel_size", size)
	m.set_shader_parameter("roughness_v", rough)
	return m


static func _emissive(c: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	return m


static func _make_env() -> Environment:
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.005, 0.006, 0.012)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.78, 0.82, 0.9)
	e.ambient_light_energy = 0.45
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.tonemap_exposure = 1.0
	e.glow_enabled = true
	e.glow_intensity = 0.75
	e.glow_strength = 1.0
	e.glow_bloom = 0.0
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	e.glow_hdr_threshold = 1.1
	e.set_glow_level(1, 1.0)
	e.set_glow_level(2, 1.0)
	e.set_glow_level(3, 0.8)
	e.set_glow_level(4, 0.5)
	e.ssao_enabled = true
	e.ssao_radius = 1.0
	e.ssao_intensity = 1.6
	e.ssr_enabled = true
	e.ssr_max_steps = 48
	return e


static func build(root: Node3D) -> void:
	var we := WorldEnvironment.new()
	we.environment = _make_env()
	root.add_child(we)

	var depth := ZB - ZF
	var zc := (ZB + ZF) * 0.5
	var wall := _panel(Color(0.87, 0.88, 0.91), Color(0.5, 0.52, 0.57), 1.25, 0.4)
	var floor_m := _panel(Color(0.72, 0.74, 0.78), Color(0.33, 0.35, 0.4), 1.5, 0.16)
	var ceil_m := _panel(Color(0.8, 0.81, 0.84), Color(0.45, 0.47, 0.52), 1.0, 0.6)
	var rib := _panel(Color(0.66, 0.68, 0.72), Color(0.4, 0.42, 0.47), 0.6, 0.35)
	var trim := StandardMaterial3D.new()
	trim.albedo_color = Color(0.16, 0.17, 0.2)
	trim.metallic = 0.7
	trim.roughness = 0.35
	var white_light := _emissive(Color(1.0, 0.98, 0.95), 1.8)
	var cyan_light := _emissive(Color(0.3, 0.8, 1.0), 2.2)

	# Shell
	_box(root, Vector3(2 * X, 0.2, depth), Vector3(0, -0.1, zc), floor_m)
	_box(root, Vector3(2 * X, 0.2, depth), Vector3(0, H + 0.1, zc), ceil_m)
	_box(root, Vector3(0.2, H, depth), Vector3(-(X + 0.1), H * 0.5, zc), wall)
	_box(root, Vector3(0.2, H, depth), Vector3(X + 0.1, H * 0.5, zc), wall)
	_box(root, Vector3(2 * X, H, 0.2), Vector3(0, H * 0.5, ZB + 0.1), wall)

	# Front wall with a wide viewport window (x +-4.5, y 1.0..4.2)
	var wx := 4.5
	var wy0 := 1.0
	var wy1 := 4.2
	_box(root, Vector3(2 * X, wy0, 0.3), Vector3(0, wy0 * 0.5, ZF), wall)
	_box(root, Vector3(2 * X, H - wy1, 0.3), Vector3(0, (wy1 + H) * 0.5, ZF), wall)
	_box(root, Vector3(X - wx, wy1 - wy0, 0.3), Vector3(-(wx + X) * 0.5, (wy0 + wy1) * 0.5, ZF), wall)
	_box(root, Vector3(X - wx, wy1 - wy0, 0.3), Vector3((wx + X) * 0.5, (wy0 + wy1) * 0.5, ZF), wall)
	for mx in [-1.5, 1.5]:
		_box(root, Vector3(0.16, wy1 - wy0, 0.36), Vector3(mx, (wy0 + wy1) * 0.5, ZF), trim)
	_box(root, Vector3(2 * wx + 0.3, 0.15, 0.42), Vector3(0, wy0, ZF), trim)
	_box(root, Vector3(2 * wx + 0.3, 0.15, 0.42), Vector3(0, wy1, ZF), trim)
	_box(root, Vector3(0.15, wy1 - wy0 + 0.15, 0.42), Vector3(-wx - 0.07, (wy0 + wy1) * 0.5, ZF), trim)
	_box(root, Vector3(0.15, wy1 - wy0 + 0.15, 0.42), Vector3(wx + 0.07, (wy0 + wy1) * 0.5, ZF), trim)
	_box(root, Vector3(2 * wx, 0.03, 0.05), Vector3(0, wy0 + 0.09, ZF + 0.22), cyan_light, false)

	# Structural ribs + ceiling beams + recessed light strips
	for i in 7:
		var z := -15.0 + i * 3.0
		_box(root, Vector3(0.35, H, 0.45), Vector3(-(X - 0.17), H * 0.5, z), rib)
		_box(root, Vector3(0.35, H, 0.45), Vector3(X - 0.17, H * 0.5, z), rib)
		_box(root, Vector3(2 * X, 0.28, 0.45), Vector3(0, H - 0.14, z), rib)
		_box(root, Vector3(0.05, H - 0.6, 0.06), Vector3(-(X - 0.36), H * 0.5, z), cyan_light, false)
		_box(root, Vector3(0.05, H - 0.6, 0.06), Vector3(X - 0.36, H * 0.5, z), cyan_light, false)
	for i in 6:
		var z := -13.5 + i * 3.0
		_box(root, Vector3(7.0, 0.04, 0.5), Vector3(0, H - 0.02, z), white_light, false)
		var l := OmniLight3D.new()
		l.position = Vector3(0, H - 0.7, z)
		l.omni_range = 7.5
		l.light_energy = 0.9
		l.light_color = Color(1.0, 0.98, 0.95)
		root.add_child(l)

	# Floor accents
	_box(root, Vector3(0.06, 0.02, depth - 1.0), Vector3(-(X - 0.7), 0.01, zc), cyan_light, false)
	_box(root, Vector3(0.06, 0.02, depth - 1.0), Vector3(X - 0.7, 0.01, zc), cyan_light, false)
	var pad := MeshInstance3D.new()
	var pc := CylinderMesh.new()
	pc.top_radius = 2.2
	pc.bottom_radius = 2.2
	pc.height = 0.03
	pc.radial_segments = 64
	pad.mesh = pc
	pad.material_override = trim
	pad.position = Vector3(0, 0.015, -7.0)
	root.add_child(pad)
	for r in [[2.2, Vector3(0, 0.035, -7.0)], [0.75, Vector3(0, 0.02, 0.0)]]:
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		var rr: float = r[0]
		tm.inner_radius = rr - 0.04
		tm.outer_radius = rr + 0.04
		tm.rings = 96
		ring.mesh = tm
		ring.material_override = cyan_light
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.position = r[1]
		ring.scale = Vector3(1.0, 0.25, 1.0)
		root.add_child(ring)

	# Space outside the viewport
	var space := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(110, 55)
	space.mesh = q
	var sm := ShaderMaterial.new()
	sm.shader = StarShader
	space.material_override = sm
	space.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	space.position = Vector3(0, 4, -60)
	root.add_child(space)

	# Cool key light through the window
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 180, 0)
	sun.light_energy = 0.7
	sun.light_color = Color(0.85, 0.9, 1.0)
	sun.shadow_enabled = true
	root.add_child(sun)
