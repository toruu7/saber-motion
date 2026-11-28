extends Node3D
## Directional Beat Saber-style note block with dark recessed faceplate, glowing neon border,
## and a bold, high-contrast 3D white arrow (or center dot) visible from across the tunnel.

const SIZE := 0.29

var note_time := 0.0
var cut_dir := 8 # 0=Up,1=Down,2=Left,3=Right,4=UL,5=UR,6=DL,7=DR,8=Any
var block_color := 1 # 0=Red (Left), 1=Blue (Right)
var lane_pos := Vector3.ZERO
var prev_pos := Vector3.ZERO
var judged := false

# Expected XY swipe direction (in Godot +X right, +Y up) for each Beat Saber cutDirection.
const CUT_VECS: Array[Vector2] = [
	Vector2(0.0, 1.0),    # 0 Up
	Vector2(0.0, -1.0),   # 1 Down
	Vector2(-1.0, 0.0),   # 2 Left
	Vector2(1.0, 0.0),    # 3 Right
	Vector2(-0.7071, 0.7071),  # 4 Up-Left
	Vector2(0.7071, 0.7071),   # 5 Up-Right
	Vector2(-0.7071, -0.7071), # 6 Down-Left
	Vector2(0.7071, -0.7071),  # 7 Down-Right
	Vector2(0.0, 0.0),         # 8 Any (Dot)
]

# Z-rotation of an upward-pointing chevron mesh to match each Beat Saber cutDirection.
const ARROW_ANGLES: Array[float] = [
	0.0,           # 0 Up
	PI,            # 1 Down
	PI * 0.5,      # 2 Left
	-PI * 0.5,     # 3 Right
	PI * 0.25,     # 4 Up-Left
	-PI * 0.25,    # 5 Up-Right
	PI * 0.75,     # 6 Down-Left
	-PI * 0.75,    # 7 Down-Right
	0.0,           # 8 Dot
]

static var _cube_mesh: BoxMesh
static var _face_mesh: BoxMesh
static var _arrow_mesh: ArrayMesh
static var _dot_mesh: CylinderMesh
static var _body_cyan: StandardMaterial3D
static var _body_red: StandardMaterial3D
static var _body_mag: StandardMaterial3D
static var _face_dark: StandardMaterial3D
static var _edge_cyan: StandardMaterial3D
static var _edge_red: StandardMaterial3D
static var _edge_mag: StandardMaterial3D
static var _white_glow: StandardMaterial3D


static func _ensure_assets() -> void:
	if _cube_mesh != null:
		return
	_cube_mesh = BoxMesh.new()
	_cube_mesh.size = Vector3(SIZE, SIZE, SIZE)

	_face_mesh = BoxMesh.new()
	_face_mesh.size = Vector3(SIZE * 0.84, SIZE * 0.84, 0.01)

	# Bold Beat Saber-style chevron arrow pointing +Y on the +Z face (CW front-facing winding + CULL_DISABLED)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3(0, 0, 1))
	# Main wide chevron (two triangles forming a thick V-arrow pointing up)
	var top := Vector3(0.0, 0.095, 0.0)
	var mid := Vector3(0.0, 0.005, 0.0)
	var left_out := Vector3(-0.098, -0.045, 0.0)
	var left_in := Vector3(-0.098, -0.092, 0.0)
	var right_out := Vector3(0.098, -0.045, 0.0)
	var right_in := Vector3(0.098, -0.092, 0.0)
	# Left wing (CW facing +Z)
	st.add_vertex(top)
	st.add_vertex(mid)
	st.add_vertex(left_in)
	st.add_vertex(top)
	st.add_vertex(left_in)
	st.add_vertex(left_out)
	# Right wing (CW facing +Z)
	st.add_vertex(top)
	st.add_vertex(right_out)
	st.add_vertex(right_in)
	st.add_vertex(top)
	st.add_vertex(right_in)
	st.add_vertex(mid)
	_arrow_mesh = st.commit()

	_dot_mesh = CylinderMesh.new()
	_dot_mesh.top_radius = 0.062
	_dot_mesh.bottom_radius = 0.062
	_dot_mesh.height = 0.018
	_dot_mesh.radial_segments = 24

	_body_cyan = _make_body_mat(Color(0.04, 0.28, 0.52), Color(0.10, 0.62, 1.0), 0.7)
	_body_red = _make_body_mat(Color(0.52, 0.05, 0.12), Color(1.0, 0.14, 0.24), 0.72)
	_body_mag = _make_body_mat(Color(0.36, 0.05, 0.34), Color(1.0, 0.18, 0.72), 0.65)
	_face_dark = StandardMaterial3D.new()
	_face_dark.albedo_color = Color(0.015, 0.02, 0.04)
	_face_dark.roughness = 0.85
	_edge_cyan = _make_emissive(Color(0.25, 0.92, 1.0), 2.4)
	_edge_red = _make_emissive(Color(1.0, 0.22, 0.32), 2.4)
	_edge_mag = _make_emissive(Color(1.0, 0.32, 0.82), 2.2)
	_white_glow = _make_emissive(Color(1.0, 1.0, 1.0), 3.4)
	_white_glow.cull_mode = BaseMaterial3D.CULL_DISABLED


static func _make_body_mat(albedo: Color, em: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.metallic = 0.45
	m.roughness = 0.22
	m.emission_enabled = true
	m.emission = em
	m.emission_energy_multiplier = energy
	return m


static func _make_emissive(c: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	return m


func setup(t: float, dir: int, lane: Vector3, col_type := 1) -> void:
	_ensure_assets()
	note_time = t
	cut_dir = clampi(dir, 0, 8)
	block_color = col_type
	lane_pos = lane
	judged = false

	var is_dot := cut_dir == 8
	var is_red := (block_color == 0)
	var body := MeshInstance3D.new()
	body.mesh = _cube_mesh
	body.material_override = _body_mag if is_dot else (_body_red if is_red else _body_cyan)
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(body)

	var half := SIZE * 0.5
	# Dark recessed front plate so the glowing white arrow pops with maximum contrast
	var face := MeshInstance3D.new()
	face.mesh = _face_mesh
	face.material_override = _face_dark
	face.position.z = half + 0.002
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(face)

	# Glowing border frame around the front face
	var edge_mat := _edge_mag if is_dot else (_edge_red if is_red else _edge_cyan)
	var zf := half + 0.006
	var b := 0.02
	for bar in [
		[Vector3(SIZE, b, b), Vector3(0, half - b * 0.5, zf)],
		[Vector3(SIZE, b, b), Vector3(0, -(half - b * 0.5), zf)],
		[Vector3(b, SIZE, b), Vector3(-(half - b * 0.5), 0, zf)],
		[Vector3(b, SIZE, b), Vector3(half - b * 0.5, 0, zf)],
	]:
		var em := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = bar[0]
		em.mesh = bm
		em.material_override = edge_mat
		em.position = bar[1]
		em.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(em)

	# Bold glowing white arrow or dot on the +Z face
	var sym := MeshInstance3D.new()
	sym.material_override = _white_glow
	sym.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if is_dot:
		sym.mesh = _dot_mesh
		sym.rotation.x = PI * 0.5
		sym.position.z = half + 0.012
	else:
		sym.mesh = _arrow_mesh
		sym.rotation.z = ARROW_ANGLES[cut_dir]
		sym.position.z = half + 0.014
	add_child(sym)


func expected_cut_vec() -> Vector2:
	return CUT_VECS[cut_dir]


func spawn_sliced_halves(parent: Node3D, cut_vec_xy: Vector2) -> void:
	var n2 := Vector2(-cut_vec_xy.y, cut_vec_xy.x)
	if n2.length_squared() < 0.01:
		n2 = Vector2(1.0, 0.0)
	n2 = n2.normalized()
	var mat := _body_mag if cut_dir == 8 else (_body_red if block_color == 0 else _body_cyan)
	for side in [-1.0, 1.0]:
		var half := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(SIZE * 0.95, SIZE * 0.48, SIZE * 0.95)
		half.mesh = bm
		half.material_override = mat
		half.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(half)
		half.global_position = global_position + Vector3(n2.x, n2.y, 0.0) * side * 0.07
		var vel := Vector3(n2.x * side * 1.4, n2.y * side * 1.4 + 0.6, 1.6)
		var tw := half.create_tween()
		tw.set_parallel(true)
		tw.tween_property(half, "global_position", half.global_position + vel * 0.42, 0.42)
		tw.tween_property(half, "rotation", Vector3(side * 2.4, side * 1.8, side * 3.1), 0.42)
		tw.tween_property(half, "scale", Vector3(0.05, 0.05, 0.05), 0.42)
		tw.chain().tween_callback(half.queue_free)
