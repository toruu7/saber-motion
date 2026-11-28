extends Node3D
## A blaster bolt: glowing capsule travelling along its velocity.

const CoreShader := preload("res://shaders/core.gdshader")
const GlowShader := preload("res://shaders/glow.gdshader")

var velocity := Vector3.ZERO
var prev_pos := Vector3.ZERO
var heavy := false
var deflected := false
var age := 0.0
var half_len := 0.2

var _glow_mat: ShaderMaterial
var _light: OmniLight3D


func setup(pos: Vector3, vel: Vector3, is_heavy: bool) -> void:
	heavy = is_heavy
	velocity = vel
	position = pos
	prev_pos = pos
	var col := Color(1.0, 0.45, 0.08) if heavy else Color(1.0, 0.1, 0.16)
	var core_r := 0.022 if heavy else 0.012
	var glow_r := 0.08 if heavy else 0.045
	half_len = 0.24 if heavy else 0.2

	var core_mat := ShaderMaterial.new()
	core_mat.shader = CoreShader
	core_mat.set_shader_parameter("glow_color", Color(1.0, 0.85, 0.82))
	core_mat.set_shader_parameter("intensity", 3.0)
	_add_capsule(core_r, half_len * 2.0, core_mat)

	_glow_mat = ShaderMaterial.new()
	_glow_mat.shader = GlowShader
	_glow_mat.set_shader_parameter("glow_color", col)
	_glow_mat.set_shader_parameter("intensity", 3.0)
	_glow_mat.set_shader_parameter("falloff", 1.3)
	_glow_mat.set_shader_parameter("alpha", 0.9)
	_add_capsule(glow_r, half_len * 2.0 + glow_r * 2.0, _glow_mat)

	_light = OmniLight3D.new()
	_light.light_color = col
	_light.light_energy = 1.0
	_light.omni_range = 1.6
	add_child(_light)
	_orient()


func _add_capsule(radius: float, height: float, mat: Material) -> void:
	var cm := CapsuleMesh.new()
	cm.radius = radius
	cm.height = height
	cm.radial_segments = 12
	cm.rings = 4
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.rotation.x = -PI * 0.5
	add_child(mi)


func step(dt: float) -> void:
	prev_pos = position
	position += velocity * dt
	age += dt
	_orient()


func direction() -> Vector3:
	return velocity.normalized()


func set_deflected_look() -> void:
	_glow_mat.set_shader_parameter("intensity", 4.5)
	_light.light_energy = 1.8


func _orient() -> void:
	if velocity.length_squared() < 0.0001:
		return
	var d := velocity.normalized()
	var up := Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT
	basis = Basis.looking_at(d, up)
