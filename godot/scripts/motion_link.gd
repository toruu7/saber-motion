extends Node
## Phone <-> PC motion link over UDP (supports 1 phone for single-saber or 2 phones for Dual-Saber!).
## Backward-compatible with the 36-byte Android MotionStreamer.kt protocol.

signal phone_connected(ip: String)
signal phone_disconnected
signal phone2_connected(ip: String)
signal phone2_disconnected
signal recenter_pressed
signal blade_toggled(on: bool)

const GAME_PORT := 47810
const DISCOVERY_PORT := 47811
const MAGIC := 0x53
const TYPE_STATE := 1
const TYPE_FEEDBACK := 2
const STATE_SIZE := 36
const STATE_SIZE_V2 := 48
const TIMEOUT_S := 1.0
const SMOOTH_TAU := 0.010

enum Haptic { HEARTBEAT = 0, IGNITE = 1, BLOCK = 2, DEFLECT = 3, PLAYER_HIT = 4, SLASH = 5, ARC_TICK = 6 }

# Primary phone (Right saber)
var connected := false
var phone_ip := ""
var phone_port := 0
var bound_ok := false
var blade_on := true
var ability_held := false
var gyro := Vector3.ZERO
var lin_accel := Vector3.ZERO
var pkt_size := 0
var packet_rate := 0.0
var local_ips := PackedStringArray()

# Secondary phone (Left saber — optional dual-phone mode)
var connected_2 := false
var phone2_ip := ""
var phone2_port := 0
var blade_on_2 := true
var gyro_2 := Vector3.ZERO
var lin_accel_2 := Vector3.ZERO
var pkt_size_2 := 0

var _sock := PacketPeerUDP.new()
var _beacon := PacketPeerUDP.new()
var _p1 := {"raw": Quaternion.IDENTITY, "sm": Quaternion.IDENTITY, "yaw": Quaternion.IDENTITY, "seq": -1, "recv": -100.0, "rc": -1, "have": false}
var _p2 := {"raw": Quaternion.IDENTITY, "sm": Quaternion.IDENTITY, "yaw": Quaternion.IDENTITY, "seq": -1, "recv": -100.0, "rc": -1, "have": false}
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

	if connected and now - float(_p1["recv"]) > TIMEOUT_S:
		connected = false
		gyro = Vector3.ZERO
		lin_accel = Vector3.ZERO
		pkt_size = 0
		phone_disconnected.emit()
	if connected_2 and now - float(_p2["recv"]) > TIMEOUT_S:
		connected_2 = false
		gyro_2 = Vector3.ZERO
		lin_accel_2 = Vector3.ZERO
		pkt_size_2 = 0
		phone2_disconnected.emit()

	var a := 1.0 - exp(-real_dt / SMOOTH_TAU)
	_p1["sm"] = (_p1["sm"] as Quaternion).slerp(_p1["raw"] as Quaternion, a).normalized()
	_p2["sm"] = (_p2["sm"] as Quaternion).slerp(_p2["raw"] as Quaternion, a).normalized()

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
	if _hb_t <= 0.0:
		_hb_t = 0.4
		if connected:
			send_haptic(Haptic.HEARTBEAT, 0, 0)
		if connected_2:
			send_haptic_2(Haptic.HEARTBEAT, 0, 0)


func _handle_packet(pkt: PackedByteArray, ip: String, port: int, now: float) -> void:
	if pkt.size() < STATE_SIZE or pkt[0] != MAGIC or pkt[1] != TYPE_STATE:
		return
	var is_p1 := (not connected) or (ip == phone_ip and port == phone_port)
	if not is_p1 and connected and ip == phone_ip:
		is_p1 = true # same phone restarted on new ephemeral port
	if is_p1:
		_apply_slot(_p1, pkt, ip, port, now, true)
	else:
		_apply_slot(_p2, pkt, ip, port, now, false)


func _apply_slot(slot: Dictionary, pkt: PackedByteArray, ip: String, port: int, now: float, primary: bool) -> void:
	var seq := pkt.decode_u32(4)
	var cur_conn := connected if primary else connected_2
	var cur_ip := phone_ip if primary else phone2_ip
	var cur_port := phone_port if primary else phone2_port
	var new_source := ip != cur_ip or port != cur_port
	if not new_source and cur_conn and now - float(slot["recv"]) < 0.5:
		var diff := (seq - int(slot["seq"])) & 0xFFFFFFFF
		if diff == 0 or diff >= 0x80000000:
			return
	slot["seq"] = seq
	slot["recv"] = now
	if primary:
		_rate_n += 1

	var q := Quaternion(pkt.decode_float(8), pkt.decode_float(16), -pkt.decode_float(12), pkt.decode_float(20))
	if q.length_squared() < 0.5:
		return
	slot["raw"] = q.normalized()
	var g := Vector3(pkt.decode_float(24), pkt.decode_float(32), -pkt.decode_float(28))
	if not g.is_finite():
		g = Vector3.ZERO
	var a := Vector3.ZERO
	if pkt.size() >= STATE_SIZE_V2:
		var raw_a := Vector3(pkt.decode_float(36), pkt.decode_float(44), -pkt.decode_float(40))
		if raw_a.is_finite():
			a = raw_a
	var buttons: int = pkt[3]
	var rc: int = pkt[2]
	var first := not cur_conn or new_source

	if primary:
		gyro = g
		lin_accel = a
		pkt_size = pkt.size()
		if first:
			phone_ip = ip
			phone_port = port
			connected = true
			slot["rc"] = rc
			blade_on = (buttons & 1) != 0
			slot["sm"] = slot["raw"]
			slot["have"] = true
			_recenter_slot(slot)
			phone_connected.emit(ip)
		var nb := (buttons & 1) != 0
		if nb != blade_on:
			blade_on = nb
			blade_toggled.emit(blade_on)
		ability_held = (buttons & 2) != 0
		if rc != int(slot["rc"]):
			slot["rc"] = rc
			slot["sm"] = slot["raw"]
			_recenter_slot(slot)
			recenter_pressed.emit()
	else:
		gyro_2 = g
		lin_accel_2 = a
		pkt_size_2 = pkt.size()
		if first:
			phone2_ip = ip
			phone2_port = port
			connected_2 = true
			slot["rc"] = rc
			blade_on_2 = (buttons & 1) != 0
			slot["sm"] = slot["raw"]
			slot["have"] = true
			_recenter_slot(slot)
			phone2_connected.emit(ip)
		blade_on_2 = (buttons & 1) != 0
		if rc != int(slot["rc"]):
			slot["rc"] = rc
			slot["sm"] = slot["raw"]
			_recenter_slot(slot)


func _recenter_slot(slot: Dictionary) -> void:
	var sm: Quaternion = slot["sm"]
	var d := sm * Vector3.FORWARD
	var h := Vector2(d.x, d.z)
	if h.length() < 0.25:
		var u := sm * Vector3.UP
		h = Vector2(-u.x, -u.z)
	if h.length() < 0.001:
		return
	slot["yaw"] = Quaternion(Vector3.UP, PI - atan2(h.x, h.y))


func recenter() -> void:
	_recenter_slot(_p1)
	if connected_2:
		_recenter_slot(_p2)


func get_orientation() -> Quaternion:
	return ((_p1["yaw"] as Quaternion) * (_p1["sm"] as Quaternion)).normalized()


func get_orientation_2() -> Quaternion:
	return ((_p2["yaw"] as Quaternion) * (_p2["sm"] as Quaternion)).normalized()


func _send_pkt(ip: String, port: int, event: int, intensity: int, duration_ms: int) -> void:
	var b := PackedByteArray([MAGIC, TYPE_FEEDBACK, event, clampi(intensity, 0, 255), clampi(duration_ms, 0, 255), 0, 0, 0])
	_sock.set_dest_address(ip, port)
	_sock.put_packet(b)


func send_haptic(event: int, intensity: int, duration_ms: int) -> void:
	if connected:
		_send_pkt(phone_ip, phone_port, event, intensity, duration_ms)


func send_haptic_2(event: int, intensity: int, duration_ms: int) -> void:
	if connected_2:
		_send_pkt(phone2_ip, phone2_port, event, intensity, duration_ms)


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
