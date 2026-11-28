extends Node3D
## Hovering training remote: wanders, telegraphs (eye charge + beep), fires bursts.

signal fire_bolt(origin: Vector3, target: Vector3, heavy: bool)
signal charge_started

const CoreShader := preload("res://shaders/core.gdshader")

enum Phase { MOVE, CHARGE, FIRE }

var player_pos := Vector3(0.0, 1.6, 0.0)
var paused := true
var alive := true
var wave := 1
var health := 3
var radius := 0.34

var _rng := RandomNumberGenerator.new()
var _phase: int = Phase.MOVE
var _t := 1.5
var _charge_total := 0.8
var _burst_left := 0
var _goal := Vector3(0.0, 2.2, -7.0)
var _bob_t := 0.0
var _spin: Node3D
var _eye: MeshInstance3D
var _eye_mat: ShaderMaterial
var _eye_light: OmniLight3D
var _body_mat: StandardMaterial3D
var _hit_flash := 0.0
var _respawn_t := -1.0


func _ready() -> void:
	_rng.randomize()
	_body_mat = StandardMaterial3D.new()
	_body_mat.albedo_color = Color(0.9, 0.91, 0.94)
	_body_mat.metallic = 0.55
	_body_mat.roughness = 0.2
	_body_mat.emission_enabled = true
	_body_mat.emission = Color(1.0, 0.85, 0.7)
	_body_mat.emission_energy_multiplier = 0.0
	var gun := StandardMaterial3D.new()
	gun.albedo_color = Color(0.13, 0.14, 0.17)
	gun.metallic = 0.85
	gun.roughness = 0.3

	var body := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.3
	sm.height = 0.6
	body.mesh = sm
	body.material_override = _body_mat
	add_child(body)

	_spin = Node3D.new()
	add_child(_spin)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.285
	tm.outer_radius = 0.345
	ring.mesh = tm
	ring.material_override = gun
	_spin.add_child(ring)
	for i in 4:
		var nub := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.035
		cm.bottom_radius = 0.045
		cm.height = 0.08
		nub.mesh = cm
		nub.material_override = gun
		var ang := TAU * i / 4.0
		nub.position = Vector3(cos(ang), 0.0, sin(ang)) * 0.33
		nub.rotation = Vector3(0.0, -ang, PI * 0.5)
		_spin.add_child(nub)

	var socket := MeshInstance3D.new()
	var sc := CylinderMesh.new()
	sc.top_radius = 0.1
	sc.bottom_radius = 0.1
	sc.height = 0.06
	socket.mesh = sc
	socket.material_override = gun
	socket.rotation.x = PI * 0.5
	socket.position.z = -0.265
	add_child(socket)

	_eye = MeshInstance3D.new()
	var em := SphereMesh.new()
	em.radius = 0.07
	em.height = 0.14
	_eye.mesh = em
	_eye_mat = ShaderMaterial.new()
	_eye_mat.shader = CoreShader
	_eye_mat.set_shader_parameter("glow_color", Color(1.0, 0.12, 0.15))
	_eye_mat.set_shader_parameter("intensity", 2.0)
	_eye.material_override = _eye_mat
	_eye.position.z = -0.29
	add_child(_eye)

	var antenna := MeshInstance3D.new()
	var ac := CylinderMesh.new()
	ac.top_radius = 0.006
	ac.bottom_radius = 0.01
	ac.height = 0.22
	antenna.mesh = ac
	antenna.material_override = gun
	antenna.position = Vector3(0.08, 0.36, 0.05)
	add_child(antenna)

	_eye_light = OmniLight3D.new()
	_eye_light.light_color = Color(1.0, 0.15, 0.15)
	_eye_light.light_energy = 0.6
	_eye_light.omni_range = 3.0
	_eye_light.position.z = -0.5
	add_child(_eye_light)
	position = _goal


func eye_position() -> Vector3:
	return _eye.global_position


func reset_for_wave(w: int) -> void:
	wave = w
	health = 2 + w
	alive = true
	visible = true
	_phase = Phase.MOVE
	_t = 1.5
	_respawn_t = -1.0


func schedule_respawn(new_wave: int) -> void:
	wave = new_wave
	_respawn_t = 1.8


func take_hit() -> bool:
	if not alive:
		return false
	health -= 1
	_hit_flash = 1.0
	position += global_transform.basis.z * 0.45 # knock back, away from player
	if health <= 0:
		alive = false
		visible = false
		return true
	return false


func update(dt: float) -> void:
	if _respawn_t >= 0.0:
		_respawn_t -= dt
		if _respawn_t < 0.0:
			reset_for_wave(wave)
			position = Vector3(_rng.randf_range(-4.0, 4.0), 4.4, -13.0)
			_pick_goal()
		return
	if not alive:
		return

	_bob_t += dt
	var bob := Vector3(sin(_bob_t * 1.3) * 0.08, sin(_bob_t * 2.1) * 0.06, 0.0)
	position = position.lerp(_goal + bob, 1.0 - exp(-dt * (1.6 + wave * 0.2)))
	look_at(player_pos, Vector3.UP)
	_spin.rotate_y(dt * 1.5)

	var eye_i := 2.0
	if paused:
		_phase = Phase.MOVE
		_t = 1.2
	else:
		match _phase:
			Phase.MOVE:
				_t -= dt
				if _t <= 0.0:
					_phase = Phase.CHARGE
					_charge_total = maxf(0.35, 0.85 - wave * 0.06)
					_t = _charge_total
					charge_started.emit()
			Phase.CHARGE:
				_t -= dt
				var k := clampf(1.0 - _t / _charge_total, 0.0, 1.0)
				eye_i = 2.0 + 10.0 * k + sin(_bob_t * 60.0) * 1.5 * k
				if _t <= 0.0:
					_phase = Phase.FIRE
					_burst_left = _burst_count()
					_t = 0.0
			Phase.FIRE:
				eye_i = 6.0
				_t -= dt
				if _t <= 0.0:
					_fire()
					_burst_left -= 1
					_t = 0.2
					if _burst_left <= 0:
						_phase = Phase.MOVE
						_t = maxf(0.45, 1.9 - wave * 0.17) + _rng.randf() * 0.5
						_pick_goal()

	_hit_flash = maxf(0.0, _hit_flash - dt * 4.0)
	_body_mat.emission_energy_multiplier = _hit_flash * 4.0
	_eye_mat.set_shader_parameter("intensity", eye_i)
	_eye_light.light_energy = eye_i * 0.3


func _burst_count() -> int:
	if wave < 3:
		return 1
	return _rng.randi_range(1, mini(1 + int(wave / 2.0), 4))


func _fire() -> void:
	var target := player_pos + Vector3(_rng.randf_range(-0.45, 0.45), _rng.randf_range(-0.55, 0.1), 0.0)
	var heavy := wave >= 4 and _rng.randf() < 0.22
	fire_bolt.emit(_eye.global_position, target, heavy)


func _pick_goal() -> void:
	_goal = Vector3(_rng.randf_range(-3.0, 3.0), _rng.randf_range(1.3, 3.0), _rng.randf_range(-9.5, -5.5))
