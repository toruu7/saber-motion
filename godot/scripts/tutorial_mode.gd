extends Node3D
## Short, skippable sci-fi drone training bay tutorial.
## Wraps room.gd + drone.gd + bolt.gd in its own container so its WorldEnvironment
## cleanly unloads when switching to the dark Neon Tunnel.

signal tutorial_completed
signal progress_changed(blocks_done: int, target_blocks: int)
signal feedback(text: String, color: Color)

const RoomScript := preload("res://scripts/room.gd")
const DroneScript := preload("res://scripts/drone.gd")
const BoltScript := preload("res://scripts/bolt.gd")
const MotionLinkScript := preload("res://scripts/motion_link.gd")
const SparkShader := preload("res://shaders/spark.gdshader")

const CAM_POS := Vector3(0.0, 1.6, 0.0)
const HIT_RADIUS := 0.14
const TARGET_BLOCKS := 4

var drone: DroneScript
var bolts: Array = []
var blocks_done := 0
var _done := false
var _spark_mat: ShaderMaterial
var _spark_mesh: BoxMesh
var _spark_ramp: Gradient


func _ready() -> void:
	RoomScript.build(self)
	_make_spark_assets()
	drone = DroneScript.new()
	add_child(drone)
	drone.player_pos = CAM_POS
	drone.reset_for_wave(1)
	drone.paused = false
	drone.fire_bolt.connect(_on_drone_fire)
	drone.charge_started.connect(_on_drone_charge)


func step(dt: float, saber: Node3D, link: Node, sfx: Node) -> void:
	if _done:
		return
	drone.update(dt)
	for i in range(bolts.size() - 1, -1, -1):
		var b: BoltScript = bolts[i]
		b.step(dt)
		if not b.deflected:
			if saber.is_blade_live():
				var hit: Dictionary = saber.sweep_test(b.prev_pos, b.position, b.direction(), b.half_len, HIT_RADIUS)
				if hit["hit"]:
					_on_bolt_blocked(b, hit["point"], saber, link, sfx)
					continue
			if b.position.z > CAM_POS.z + 0.35:
				sfx.play("hit", null, -4.0)
				link.send_haptic(MotionLinkScript.Haptic.PLAYER_HIT, 140, 80)
				feedback.emit("BLOCK WITH THE BLADE", Color(1.0, 0.6, 0.25))
				bolts.remove_at(i)
				b.queue_free()
		else:
			if b.age > 2.0:
				bolts.remove_at(i)
				b.queue_free()


func _on_drone_fire(origin: Vector3, target: Vector3, _heavy: bool) -> void:
	if _done:
		return
	var b := BoltScript.new()
	add_child(b)
	b.setup(origin, (target - origin).normalized() * 7.5, false)
	bolts.append(b)
	var sfx := get_parent().get_node_or_null("Sfx")
	if sfx:
		sfx.play("fire", origin, -2.0, randf_range(0.92, 1.08))


func _on_drone_charge() -> void:
	if _done:
		return
	var sfx := get_parent().get_node_or_null("Sfx")
	if sfx:
		sfx.play("charge", drone.global_position, -4.0)


func _on_bolt_blocked(b: BoltScript, point: Vector3, saber: Node3D, link: Node, sfx: Node) -> void:
	saber.trigger_impact(Vector3(0, 0, 1), 0.9, true)
	b.deflected = true
	b.position = point
	b.prev_pos = point
	b.velocity = (drone.eye_position() - point).normalized() * 14.0
	b.set_deflected_look()
	blocks_done += 1
	_spawn_sparks(point, Color(0.5, 0.95, 1.0), 28)
	sfx.play("deflect", point, 0.0)
	link.send_haptic(MotionLinkScript.Haptic.DEFLECT, 220, 35)
	progress_changed.emit(blocks_done, TARGET_BLOCKS)
	feedback.emit("DEFLECT %d / %d" % [blocks_done, TARGET_BLOCKS], Color(0.45, 0.92, 1.0))
	if blocks_done >= TARGET_BLOCKS:
		_done = true
		drone.paused = true
		get_tree().create_timer(0.8).timeout.connect(func(): tutorial_completed.emit())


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
	p.lifetime = 0.4
	p.mesh = _spark_mesh
	p.particle_flag_align_y = true
	p.direction = Vector3(0, 0, 1)
	p.spread = 65.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 5.5
	p.gravity = Vector3(0.0, -7.0, 0.0)
	p.color = color
	p.color_ramp = _spark_ramp
	add_child(p)
	p.global_position = pos
	p.emitting = true
	get_tree().create_timer(0.9).timeout.connect(p.queue_free)
