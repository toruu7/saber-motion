extends Node3D
## First-person lightsaber with strict Logical vs. Visual separation:
## - Root transform (position/quaternion) and base_now/tip_now/sweep_test are 100% rigid & 1:1
##   with player input so rhythm hit detection never suffers recoil lag.
## - Child _visual_rig carries critically damped impact recoil (< 75 ms recovery) and shader
##   blade flex driven by angular swing velocity for tactile physical weight.

const CoreShader := preload("res://shaders/core.gdshader")
const GlowShader := preload("res://shaders/glow.gdshader")
const TrailShader := preload("res://shaders/trail.gdshader")

const BLADE_LENGTH := 1.05
const BLADE_START := -0.075
const TRAIL_LEN := 10
const SWEEP_STEPS := 10

var blade_color := Color(0.2, 0.72, 1.0)
var active := true
var extension := 0.0
var swing_speed := 0.0 ## rad/s
var tip_velocity := Vector3.ZERO
var base_velocity := Vector3.ZERO
var base_prev := Vector3.ZERO
var tip_prev := Vector3.ZERO
var base_now := Vector3.ZERO
var tip_now := Vector3.ZERO

var _visual_rig: Node3D
var _blade: Node3D
var _core_mat: ShaderMaterial
var _mid_mat: ShaderMaterial
var _glow_mat: ShaderMaterial
var _light: OmniLight3D
var _trail_mesh := ImmediateMesh.new()
var _trail: MeshInstance3D
var _trail_pts: Array = []
var _prev_q := Quaternion.IDENTITY
var _target_ext := 1.0
var _flash := 0.0
var _first := true

# Render-only secondary motion (zero effect on collision)
var _recoil_pos := Vector3.ZERO
var _recoil_rot := Vector3.ZERO
var _bend_xy := Vector2.ZERO


func _ready() -> void:
	_visual_rig = Node3D.new()
	add_child(_visual_rig)
	_build_hilt()
	_build_blade()
	_trail = MeshInstance3D.new()
	_trail.top_level = true
	_trail.mesh = _trail_mesh
	var tm := ShaderMaterial.new()
	tm.shader = TrailShader
	_trail.material_override = tm
	_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_trail)


func _metal(c: Color, metallic: float, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metallic
	m.roughness = rough
	return m


func _add_cyl(parent: Node3D, r_front: float, r_back: float, z_back: float, z_front: float, mat: Material) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = r_front
	cm.bottom_radius = r_back
	cm.height = absf(z_back - z_front)
	cm.radial_segments = 28
	cm.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.material_override = mat
	mi.rotation.x = -PI * 0.5
	mi.position.z = (z_back + z_front) * 0.5
	parent.add_child(mi)
	return mi


func _build_hilt() -> void:
	var chrome := _metal(Color(0.74, 0.75, 0.78), 1.0, 0.16)
	var dark := _metal(Color(0.04, 0.04, 0.05), 0.2, 0.6)
	var gun := _metal(Color(0.2, 0.21, 0.24), 0.9, 0.32)
	_add_cyl(_visual_rig, 0.019, 0.022, 0.235, 0.205, chrome)
	_add_cyl(_visual_rig, 0.017, 0.017, 0.205, 0.055, dark)
	for i in 6:
		var z := 0.19 - i * 0.024
		_add_cyl(_visual_rig, 0.0188, 0.0188, z, z - 0.007, gun)
	_add_cyl(_visual_rig, 0.0195, 0.0195, 0.055, -0.035, chrome)
	_add_cyl(_visual_rig, 0.026, 0.02, -0.035, BLADE_START, gun)
	var btn := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.008, 0.006, 0.016)
	btn.mesh = bm
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.9, 0.1, 0.1)
	bmat.emission_enabled = true
	bmat.emission = Color(1.0, 0.1, 0.1)
	bmat.emission_energy_multiplier = 1.5
	btn.material_override = bmat
	btn.position = Vector3(0.0, 0.021, 0.015)
	_visual_rig.add_child(btn)


func _shader_mat(shader: Shader, color: Color, intensity: float, falloff := 1.0, alpha := 1.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter("glow_color", color)
	m.set_shader_parameter("intensity", intensity)
	if shader == GlowShader:
		m.set_shader_parameter("falloff", falloff)
		m.set_shader_parameter("alpha", alpha)
	return m


func _add_capsule(parent: Node3D, radius: float, height: float, mat: Material) -> void:
	var cm := CapsuleMesh.new()
	cm.radius = radius
	cm.height = height
	cm.radial_segments = 24
	cm.rings = 8
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.rotation.x = -PI * 0.5
	mi.position.z = -BLADE_LENGTH * 0.5
	parent.add_child(mi)


func _build_blade() -> void:
	_blade = Node3D.new()
	_blade.position.z = BLADE_START
	_visual_rig.add_child(_blade)
	_core_mat = _shader_mat(CoreShader, Color(0.9, 0.97, 1.0), 2.6)
	_mid_mat = _shader_mat(GlowShader, blade_color.lerp(Color.WHITE, 0.35), 2.4, 0.8, 0.9)
	_glow_mat = _shader_mat(GlowShader, blade_color, 2.0, 1.8, 0.75)
	_add_capsule(_blade, 0.0115, BLADE_LENGTH, _core_mat)
	_add_capsule(_blade, 0.022, BLADE_LENGTH + 0.02, _mid_mat)
	_add_capsule(_blade, 0.046, BLADE_LENGTH + 0.07, _glow_mat)
	_light = OmniLight3D.new()
	_light.light_color = blade_color
	_light.light_energy = 1.6
	_light.omni_range = 3.0
	_light.position.z = -BLADE_LENGTH * 0.45
	_blade.add_child(_light)
	_blade.scale = Vector3(1, 1, 0.001)
	_blade.visible = false


func update_pose(q: Quaternion, hand: Vector3, dt: float, gyro_speed: float) -> void:
	var d := maxf(dt, 0.0001)
	position = hand
	quaternion = q
	var rate := 4.5 if _target_ext > extension else 6.0
	extension = move_toward(extension, _target_ext, dt * rate)
	_blade.scale = Vector3(1.0, 1.0, maxf(extension, 0.001))
	_blade.visible = extension > 0.01

	base_prev = base_now
	tip_prev = tip_now
	base_now = hand + basis * Vector3(0.0, 0.0, BLADE_START)
	tip_now = hand + basis * Vector3(0.0, 0.0, BLADE_START - BLADE_LENGTH * extension)
	if _first:
		base_prev = base_now
		tip_prev = tip_now
		_prev_q = q
		_first = false

	var inst := _prev_q.angle_to(q) / d
	_prev_q = q
	swing_speed = lerpf(swing_speed, maxf(inst, gyro_speed), 1.0 - exp(-d * 30.0))
	tip_velocity = (tip_now - tip_prev) / d
	base_velocity = (base_now - base_prev) / d

	# Render-only secondary motion: fast recoil decay (< 75 ms, faster on rapid reverse swings)
	var decay := 36.0 + minf(swing_speed * 2.5, 25.0)
	var k_rec := 1.0 - exp(-d * decay)
	_recoil_pos = _recoil_pos.lerp(Vector3.ZERO, k_rec)
	_recoil_rot = _recoil_rot.lerp(Vector3.ZERO, k_rec)
	_visual_rig.position = _recoil_pos
	_visual_rig.rotation = _recoil_rot

	# Shader-driven blade tip whip/flex driven smoothly by damped angular velocity (zero dt-spike jitter)
	var local_vel := basis.inverse() * (tip_velocity - base_velocity)
	var target_bend := Vector2(-local_vel.x, local_vel.y) * 0.0038 * extension
	if target_bend.length() > 0.04:
		target_bend = target_bend.normalized() * 0.04
	_bend_xy = _bend_xy.lerp(target_bend, 1.0 - exp(-d * 18.0))
	_core_mat.set_shader_parameter("bend_xy", _bend_xy)
	_mid_mat.set_shader_parameter("bend_xy", _bend_xy)
	_glow_mat.set_shader_parameter("bend_xy", _bend_xy)

	_flash = maxf(0.0, _flash - dt * 6.0)
	var boost := 1.0 + _flash * 1.6
	_core_mat.set_shader_parameter("intensity", 2.6 * boost)
	_glow_mat.set_shader_parameter("intensity", 2.0 * boost)
	_light.light_energy = 1.6 * extension * boost
	_update_trail()


func _update_trail() -> void:
	_trail_pts.push_front([base_now.lerp(tip_now, 0.3), tip_now])
	if _trail_pts.size() > TRAIL_LEN:
		_trail_pts.pop_back()
	_trail_mesh.clear_surfaces()
	var strength := clampf((swing_speed - 3.0) / 9.0, 0.0, 1.0) * extension
	if strength < 0.02 or _trail_pts.size() < 2:
		return
	var n := _trail_pts.size()
	_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in n:
		var pair: Array = _trail_pts[i]
		var k := 1.0 - float(i) / float(n - 1)
		var a := k * k * 0.55 * strength
		_trail_mesh.surface_set_color(Color(blade_color.r, blade_color.g, blade_color.b, a * 0.25))
		_trail_mesh.surface_add_vertex(pair[0])
		_trail_mesh.surface_set_color(Color(blade_color.r, blade_color.g, blade_color.b, a))
		_trail_mesh.surface_add_vertex(pair[1])
	_trail_mesh.surface_end()


func is_blade_live() -> bool:
	return active and extension > 0.6


func current_length() -> float:
	return BLADE_LENGTH * extension


func set_blade_color(col: Color) -> void:
	blade_color = col
	if _mid_mat != null:
		_mid_mat.set_shader_parameter("glow_color", blade_color.lerp(Color.WHITE, 0.35))
	if _glow_mat != null:
		_glow_mat.set_shader_parameter("glow_color", blade_color)
	if _light != null:
		_light.light_color = blade_color


func set_ignited(on: bool) -> void:
	active = on
	_target_ext = 1.0 if on else 0.0


func flash() -> void:
	_flash = 1.0


## Render-only impact kick: crisp follow-through on clean slices, heavier bounce-back on bad cuts.
func trigger_impact(world_cut_dir: Vector3, strength: float, is_good: bool) -> void:
	_flash = 1.0 if is_good else 0.6
	var s := clampf(strength, 0.2, 1.2)
	var local_dir := basis.inverse() * world_cut_dir.normalized() if world_cut_dir.length_squared() > 0.001 else Vector3(0, 0, 1)
	if is_good:
		_recoil_pos = Vector3(0.0, 0.0, 0.028 * s)
		_recoil_rot = Vector3(clampf(-local_dir.y * 0.08 * s, -0.09, 0.09), clampf(local_dir.x * 0.08 * s, -0.09, 0.09), 0.0)
	else:
		_recoil_pos = Vector3(0.0, 0.0, 0.055 * s)
		_recoil_rot = Vector3(0.14 * s, randf_range(-0.08, 0.08) * s, 0.0)


func sweep_test(p0: Vector3, p1: Vector3, bolt_dir: Vector3, half_len: float, radius: float) -> Dictionary:
	for i in SWEEP_STEPS + 1:
		var t := float(i) / SWEEP_STEPS
		var hs := base_prev.lerp(base_now, t)
		var he := tip_prev.lerp(tip_now, t)
		var bp := p0.lerp(p1, t)
		var r := Geometry3D.get_closest_points_between_segments(hs, he, bp - bolt_dir * half_len, bp + bolt_dir * half_len)
		if r[0].distance_to(r[1]) < radius:
			return {"hit": true, "point": r[0], "t": t}
	return {"hit": false}
