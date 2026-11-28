extends Node
## Phone <-> PC motion link over UDP.
## Receives 36-byte state packets (see android MotionStreamer.kt), broadcasts a
## discovery beacon, handles re-centering and sends haptic feedback packets back.

signal phone_connected(ip: String)
signal phone_disconnected
signal recenter_pressed
signal blade_toggled(on: bool)

const GAME_PORT := 47810
const DISCOVERY_PORT := 47811
const MAGIC := 0x53
const TYPE_STATE := 1
const TYPE_FEEDBACK := 2
const STATE_SIZE := 36
const TIMEOUT_S := 1.0
const SMOOTH_TAU := 0.010 # seconds; light tremor filter

enum Haptic { HEARTBEAT = 0, IGNITE = 1, BLOCK = 2, DEFLECT = 3, PLAYER_HIT = 4, SLASH = 5 }

var connected := false
var phone_ip := ""
var phone_port := 0
var bound_ok := false
var blade_on := true
var ability_held := false
var gyro := Vector3.ZERO ## rad/s in Godot-space device axes
var packet_rate := 0.0
var local_ips := PackedStringArray()

var _sock := PacketPeerUDP.new()
var _beacon := PacketPeerUDP.new()
var _raw := Quaternion.IDENTITY
var _smoothed := Quaternion.IDENTITY
var _yaw_offset := Quaternion.IDENTITY
var _last_seq := -1
var _last_recv := -100.0
var _recenter_count := -1
var _have_orientation := false
var _beacon_t := 0.0
var _hb_t := 0.0
var _rate_n := 0
var _rate_t := 0.0


func _ready() -> void:
	bound_ok = _sock.bind(GAME_PORT) == OK
	if not bound_ok:
		push_warning("MotionLink: could not bind UDP port %d" % GAME_PORT)
	_beacon.set_broadcast_enabled(true)
	for a in IP.get_local_addresses():
		if a.count(".") == 3 and not a.begins_with("127.") and not a.begins_with("169.254."):
			local_ips.append(a)


func _now() -> float:
	return Time.get_ticks_usec() / 1000000.0


func _process(delta: float) -> void:
	var real_dt := delta / maxf(Engine.time_scale, 0.0001)
	var now := _now()
	while _sock.get_available_packet_count() > 0:
		var pkt := _sock.get_packet()
		_handle_packet(pkt, _sock.get_packet_ip(), _sock.get_packet_port(), now)

	if connected and now - _last_recv > TIMEOUT_S:
		connected = false
		gyro = Vector3.ZERO
		phone_disconnected.emit()

	var a := 1.0 - exp(-real_dt / SMOOTH_TAU)
	_smoothed = _smoothed.slerp(_raw, a).normalized()

	_rate_t += real_dt
	if _rate_t >= 0.5:
		packet_rate = _rate_n / _rate_t
		_rate_n = 0
		_rate_t = 0.0

	_beacon_t -= real_dt
	if _beacon_t <= 0.0:
		_beacon_t = 1.0
		_send_beacon()

	_hb_t -= real_dt
	if connected and _hb_t <= 0.0:
		_hb_t = 0.4
		send_haptic(Haptic.HEARTBEAT, 0, 0)


func _handle_packet(pkt: PackedByteArray, ip: String, port: int, now: float) -> void:
	if pkt.size() < STATE_SIZE or pkt[0] != MAGIC or pkt[1] != TYPE_STATE:
		return
	var seq := pkt.decode_u32(4)
	var new_source := ip != phone_ip or port != phone_port
	if not new_source and connected and now - _last_recv < 0.5:
		var diff := (seq - _last_seq) & 0xFFFFFFFF
		if diff == 0 or diff >= 0x80000000:
			return # duplicate or out-of-order
	_last_seq = seq
	_last_recv = now
	_rate_n += 1

	# Android sensor world: X east, Y north, Z up. Godot: X right, Y up, -Z forward.
	# Conjugating by that axis remap maps device +Y (top edge = blade) to local -Z.
	var q := Quaternion(pkt.decode_float(8), pkt.decode_float(16), -pkt.decode_float(12), pkt.decode_float(20))
	if q.length_squared() < 0.5:
		return
	_raw = q.normalized()
	gyro = Vector3(pkt.decode_float(24), pkt.decode_float(32), -pkt.decode_float(28))

	var buttons: int = pkt[3]
	var rc: int = pkt[2]
	var first := not connected or new_source
	if first:
		phone_ip = ip
		phone_port = port
		connected = true
		_recenter_count = rc
		blade_on = (buttons & 1) != 0
		if not _have_orientation:
			_smoothed = _raw
			_have_orientation = true
		_smoothed = _raw
		recenter()
		phone_connected.emit(ip)

	var new_blade := (buttons & 1) != 0
	if new_blade != blade_on:
		blade_on = new_blade
		blade_toggled.emit(blade_on)
	ability_held = (buttons & 2) != 0

	if rc != _recenter_count:
		_recenter_count = rc
		_smoothed = _raw
		recenter()
		recenter_pressed.emit()


## Stores a yaw offset so the current pointing direction becomes "forward" (-Z).
func recenter() -> void:
	var d := _smoothed * Vector3.FORWARD
	var h := Vector2(d.x, d.z)
	if h.length() < 0.25:
		# Blade nearly vertical: use the screen normal (faces the player) instead.
		var u := _smoothed * Vector3.UP
		h = Vector2(-u.x, -u.z)
	if h.length() < 0.001:
		return
	var phi := atan2(h.x, h.y)
	_yaw_offset = Quaternion(Vector3.UP, PI - phi)


func get_orientation() -> Quaternion:
	return (_yaw_offset * _smoothed).normalized()


func send_haptic(event: int, intensity: int, duration_ms: int) -> void:
	if not connected:
		return
	var b := PackedByteArray([MAGIC, TYPE_FEEDBACK, event, clampi(intensity, 0, 255), clampi(duration_ms, 0, 255), 0, 0, 0])
	_sock.set_dest_address(phone_ip, phone_port)
	_sock.put_packet(b)


func _send_beacon() -> void:
	var msg := "SABERPC1".to_ascii_buffer()
	msg.append(GAME_PORT & 0xFF)
	msg.append((GAME_PORT >> 8) & 0xFF)
	var targets := PackedStringArray(["255.255.255.255"])
	for a in local_ips:
		var parts := a.split(".")
		targets.append("%s.%s.%s.255" % [parts[0], parts[1], parts[2]])
	for t in targets:
		_beacon.set_dest_address(t, DISCOVERY_PORT)
		_beacon.put_packet(msg)
