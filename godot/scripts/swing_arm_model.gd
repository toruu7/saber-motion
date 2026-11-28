extends RefCounted
## Per-hand 3-DOF biomechanical SwingArmModel + bounded spring-damped linear-acceleration
## thrust and side-reach integrator.
## - Strips wrist roll (swing-twist decomposition) before shoulder/elbow slerp so twisting
##   the hilt never orbits the hand sideways.
## - Attenuates linear acceleration during fast rotational swings to reject centripetal spikes.
## - Clamps forward thrust so hilt base stays safely behind HIT_PLANE_Z (-1.05).

const ACCEL_DEADZONE := 1.4 # m/s^2 noise floor
const MAX_ACCEL_CLAMP := 32.0 # m/s^2
const SPRING_K := 38.0 # critically damped return stiffness
const DAMP_C := 12.5 # ~2*sqrt(K)
const IMPULSE_GAIN := 0.015 # maps m/s^2 -> compact natural reach
const MAX_XY := 0.18 # m lateral/vertical reach envelope
const MAX_FWD_Z := 0.22 # m forward thrust (-Z)
const MAX_BACK_Z := 0.14 # m pullback (+Z)

var reach_offset := Vector3.ZERO
var _vel := Vector3.ZERO
var last_world_accel := Vector3.ZERO


func reset() -> void:
	reach_offset = Vector3.ZERO
	_vel = Vector3.ZERO
	last_world_accel = Vector3.ZERO


## Strips roll around local -Z (the blade axis) so shoulder/elbow only follow aiming pitch/yaw.
func _swing_without_roll(q: Quaternion) -> Quaternion:
	var fwd := q * Vector3.FORWARD
	if fwd.length_squared() < 0.0001:
		return Quaternion.IDENTITY
	var up := Vector3.UP if absf(fwd.y) < 0.94 else Vector3.BACK
	return Basis.looking_at(fwd.normalized(), up).get_rotation_quaternion()


func compute_hand_pos(cam_pos: Vector3, q: Quaternion, gyro: Vector3, lin_accel_local: Vector3, dt: float, side: float, thrusts_enabled: bool) -> Vector3:
	var d := clampf(dt, 0.0001, 0.05)
	# 1. Biomechanical shoulder -> elbow -> wrist chain driven by roll-free swing rotation
	var q_swing := _swing_without_roll(q)
	var shoulder := cam_pos + Vector3(side * 0.15, -0.24, -0.14)
	var q_sh := Quaternion.IDENTITY.slerp(q_swing, 0.26)
	var elbow := shoulder + q_sh * Vector3(0.0, -0.10, -0.20)
	var q_el := Quaternion.IDENTITY.slerp(q_swing, 0.64)
	var base_hand := elbow + q_el * Vector3(0.0, 0.04, -0.22)

	# 2. Bounded spring-damped thrust & side-reach from TYPE_LINEAR_ACCELERATION
	var a_world := Vector3.ZERO
	if thrusts_enabled and lin_accel_local.is_finite() and lin_accel_local.length_squared() > 0.001:
		var a_raw := q * lin_accel_local
		var mag := a_raw.length()
		if mag > ACCEL_DEADZONE:
			var clamped_mag := minf(mag, MAX_ACCEL_CLAMP)
			a_raw = a_raw.normalized() * (clamped_mag - ACCEL_DEADZONE)
			# Strong centripetal rejection: attenuate linear accel during fast rotational swings
			var w := gyro.length()
			var gate := 1.0 / (1.0 + w * w * 0.14)
			a_world = a_raw * gate
	last_world_accel = a_world

	# Spring-damper integration back to zero offset (zero drift!)
	var spring_acc := a_world * IMPULSE_GAIN * 60.0 - reach_offset * SPRING_K - _vel * DAMP_C
	_vel += spring_acc * d
	reach_offset += _vel * d
	reach_offset.x = clampf(reach_offset.x, -MAX_XY, MAX_XY)
	reach_offset.y = clampf(reach_offset.y, -MAX_XY, MAX_XY)
	reach_offset.z = clampf(reach_offset.z, -MAX_FWD_Z, MAX_BACK_Z)
	if not thrusts_enabled:
		reach_offset = reach_offset.lerp(Vector3.ZERO, 1.0 - exp(-d * 18.0))

	return base_hand + reach_offset
