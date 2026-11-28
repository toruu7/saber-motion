extends RefCounted
## Per-hand 3-DOF biomechanical SwingArmModel + smooth, glitch-free linear-acceleration
## thrust and side-reach integrator.
## - Uses singularity-free shortest-arc Quaternion(FORWARD, fwd) so raising the blade
##   overhead never flips or snaps the elbow.
## - Low-pass filters linear acceleration, strongly gates out rotational swings, and uses
##   smooth soft-clamping so normal cuts have zero jitter while real thrusts glide smoothly.

const ACCEL_DEADZONE := 2.6 # m/s^2 noise & gravity-leakage floor
const MAX_ACCEL_CLAMP := 18.0 # m/s^2
const SPRING_K := 28.0 # smooth critically damped return
const DAMP_C := 11.2 # ~2.1 * sqrt(K) (slightly overdamped = zero bounce)
const IMPULSE_GAIN := 0.22
const MAX_XY := 0.14 # m lateral/vertical reach envelope
const MAX_FWD_Z := 0.18 # m forward thrust (-Z)
const MAX_BACK_Z := 0.10 # m pullback (+Z)

var reach_offset := Vector3.ZERO
var _vel := Vector3.ZERO
var _smooth_accel := Vector3.ZERO
var last_world_accel := Vector3.ZERO


func reset() -> void:
	reach_offset = Vector3.ZERO
	_vel = Vector3.ZERO
	_smooth_accel = Vector3.ZERO
	last_world_accel = Vector3.ZERO


## Singularity-free roll-free swing quaternion (never flips when pointing straight up/down).
func _swing_without_roll(q: Quaternion) -> Quaternion:
	var fwd := (q * Vector3.FORWARD).normalized()
	if fwd.length_squared() < 0.0001:
		return Quaternion.IDENTITY
	# Shortest-arc rotation from Vector3.FORWARD to fwd
	var dot := Vector3.FORWARD.dot(fwd)
	if dot > 0.9999:
		return Quaternion.IDENTITY
	if dot < -0.9999:
		return Quaternion(Vector3.UP, PI)
	var axis := Vector3.FORWARD.cross(fwd).normalized()
	return Quaternion(axis, acos(clampf(dot, -1.0, 1.0)))


func compute_hand_pos(cam_pos: Vector3, q: Quaternion, gyro: Vector3, lin_accel_local: Vector3, dt: float, side: float, thrusts_enabled: bool) -> Vector3:
	var d := clampf(dt, 0.001, 0.033)

	# 1. Smooth biomechanical shoulder -> elbow -> wrist chain (zero roll orbit, zero flip)
	var q_swing := _swing_without_roll(q)
	var shoulder := cam_pos + Vector3(side * 0.15, -0.24, -0.14)
	var q_sh := Quaternion.IDENTITY.slerp(q_swing, 0.24)
	var elbow := shoulder + q_sh * Vector3(0.0, -0.10, -0.20)
	var q_el := Quaternion.IDENTITY.slerp(q_swing, 0.58)
	var base_hand := elbow + q_el * Vector3(0.0, 0.04, -0.22)

	# 2. Heavily filtered, centripetal-rejected spring-damped thrust & reach
	var target_a := Vector3.ZERO
	if thrusts_enabled and lin_accel_local.is_finite() and lin_accel_local.length_squared() > 0.001:
		var a_raw := q * lin_accel_local
		var mag := a_raw.length()
		if mag > ACCEL_DEADZONE:
			var excess := minf(mag, MAX_ACCEL_CLAMP) - ACCEL_DEADZONE
			# Strong centripetal rejection: fast wrist swings stay 100% rock-solid
			var w := gyro.length()
			var gate := 1.0 / (1.0 + w * w * 0.55)
			target_a = a_raw.normalized() * excess * gate

	# Low-pass filter acceleration (~35 ms) to remove sensor spike chatter
	_smooth_accel = _smooth_accel.lerp(target_a, 1.0 - exp(-d / 0.035))
	last_world_accel = _smooth_accel

	if thrusts_enabled:
		var spring_acc := _smooth_accel * IMPULSE_GAIN - reach_offset * SPRING_K - _vel * DAMP_C
		_vel += spring_acc * d
		reach_offset += _vel * d
		# Smooth soft-clamp so hilt never slams/bounces off a hard wall
		reach_offset.x = tanh(reach_offset.x / MAX_XY) * MAX_XY
		reach_offset.y = tanh(reach_offset.y / MAX_XY) * MAX_XY
		if reach_offset.z < 0.0:
			reach_offset.z = tanh(reach_offset.z / MAX_FWD_Z) * MAX_FWD_Z
		else:
			reach_offset.z = tanh(reach_offset.z / MAX_BACK_Z) * MAX_BACK_Z
	else:
		_vel = Vector3.ZERO
		reach_offset = reach_offset.lerp(Vector3.ZERO, 1.0 - exp(-d * 18.0))

	return base_hand + reach_offset
