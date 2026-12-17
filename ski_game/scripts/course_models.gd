extends RefCounted
## Static alpine hardware. One indexed vertex-coloured surface per model,
## independent of the timing data and of the skier's analytic contact lines.
## Model axes: X across the piste, Y up, Z along the feature.

const INK := Color("10213a")
const SLATE := Color("354964")
const STEEL := Color("91a9bf")
const ICE := Color("e8f5ff")
const GOLD := Color("ffbb19")
const ORANGE := Color("f16a21")
const TEAL := Color("008d88")

var _st := SurfaceTool.new()
var _finish := StandardMaterial3D.new()
var _fall := 0.0


func _init() -> void:
	_finish.vertex_color_use_as_albedo = true
	_finish.roughness = 0.52


func _begin() -> void:
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_st.set_material(_finish)
	_st.set_smooth_group(-1)
	_fall = 0.0


func _end(title: String) -> ArrayMesh:
	_st.generate_normals()
	_st.index()
	var mesh := _st.commit()
	mesh.resource_name = title
	return mesh


# Sweep a convex counter-clockwise XY outline. A slope shears the mesh
# vertically: posts stay plumb and the running surface meets both endpoints.
func _sweep(outline: Array[Vector2], z0: float, z1: float, paint: Color,
		sides: Array[Color] = []) -> void:
	var a := PackedVector3Array()
	var b := PackedVector3Array()
	for v in outline:
		a.append(Vector3(v.x, v.y + _fall * z0, z0))
		b.append(Vector3(v.x, v.y + _fall * z1, z1))
	var base := paint.srgb_to_linear()
	for i in outline.size():
		var j := (i + 1) % outline.size()
		_st.set_color(base if sides.is_empty() else sides[i].srgb_to_linear())
		for v: Vector3 in [a[i], b[i], b[j], a[i], b[j], a[j]]:
			_st.add_vertex(v)
	_st.set_color(base)
	for i in range(1, outline.size() - 1):
		for v: Vector3 in [a[0], a[i], a[i + 1], b[0], b[i + 1], b[i]]:
			_st.add_vertex(v)


func _block(x: float, y: float, z: float, w: float, h: float, d: float, paint: Color) -> void:
	var l := x - w * 0.5
	var r := x + w * 0.5
	var low := y - h * 0.5
	var high := y + h * 0.5
	_sweep([Vector2(l, low), Vector2(r, low), Vector2(r, high), Vector2(l, high)], z - d * 0.5, z + d * 0.5, paint)


func _beam(a: Vector2, b: Vector2, w: float, z: float, depth: float, paint: Color) -> void:
	var along := a.direction_to(b)
	var n := Vector2(-along.y, along.x) * w * 0.5
	_sweep([a - n, b - n, b + n, a + n], z - depth * 0.5, z + depth * 0.5, paint)


# Foam-jacketed towers and an open Warren truss instead of a solid wall
# across the valley. The untouched timing stripe and title are in Course.
func portal(half_span: float, foot: Vector2, tint: Color, finish: bool) -> ArrayMesh:
	_begin()
	var accent := ICE if finish else GOLD
	var half := 8.2
	_sweep([Vector2(-half + 0.6, 5.55), Vector2(half - 0.6, 5.55), Vector2(half, 6.5),
			Vector2(half - 0.6, 7.45), Vector2(-half + 0.6, 7.45), Vector2(-half, 6.5)], -0.22, 0.22, tint)
	_block(0, 7.52, 0, half * 2.0 - 1.1, 0.14, 0.55, ICE)
	for side in 2:
		var s := -1.0 if side == 0 else 1.0
		var x := half_span * s
		var floor_y := foot[side]
		_block(x, floor_y + 0.63, 0, 1.14, 2.7, 1.24, tint)
		_block(x, floor_y + 1.72, 0, 1.17, 0.19, 1.27, accent)
		_block(x, floor_y + 0.24, 0, 1.17, 0.17, 1.27, INK)
		var post_base := floor_y + 1.79
		for u: float in [-0.35, 0.35]:
			_block(x + u, (post_base + 7.21) * 0.5, 0, 0.22, 7.21 - post_base, 0.8, SLATE)
		_block(x, 3.15, 0, 0.91, 0.2, 0.73, SLATE)
		_block(x, 7.21, 0, 1.08, 0.54, 1.08, tint)
		_block(x, 7.52, 0, 1.14, 0.13, 1.12, ICE)
		_beam(Vector2(x, 3.15), Vector2(x - s * 2.85, 5.94), 0.22, 0, 0.47, SLATE)
		var span := half_span - half + 0.6
		for y: float in [5.92, 7.10]:
			_block(x - s * span * 0.5, y, 0, span, 0.18, 0.36, SLATE)
		var bays := ceili(span / 1.75)
		for i in bays:
			var a := x - s * span * float(i) / bays
			var b := x - s * span * float(i + 1) / bays
			var offset := 0.58 if i % 2 else -0.58
			_beam(Vector2(a, 6.51 - offset), Vector2(b, 6.51 + offset), 0.14, 0, 0.22, STEEL)
		# Both faces carry a finish checker or a pair of inward-facing arrows.
		for facing: float in [-1.0, 1.0]:
			var z := 0.231 * facing
			if finish:
				for i in 6:
					_block(s * (6.19 + 0.4 * (i % 3)), 6.3 + 0.4 * floori(i / 3.0), z,
							0.4, 0.4, 0.025, ICE if i % 2 else INK)
			else:
				for u: float in [6.3, 6.95]:
					for v: float in [-0.5, 0.5]:
						_beam(Vector2(u * s, 6.5 + v), Vector2((u - 0.42) * s, 6.5), 0.2, z, 0.025, accent)
	return _end("Portal")


func hut() -> ArrayMesh:
	_begin()
	var timber := Color("9b5232")
	var oak := Color("552e21")
	var glass := Color("346184")
	# Timber ribs and a pitched gable, seen from the drop-in and the orbit camera.
	_sweep([Vector2(-4.5, -0.65), Vector2(4.5, -0.65), Vector2(4.5, 2.93), Vector2(0, 4.32),
			Vector2(-4.5, 2.93)], -4.0, 0.0, timber)
	for i in 15:
		_block(0, 0.23 * i - 0.36, -2, 9.02, 0.027, 4.026, oak)
	for s: float in [-1.0, 1.0]:
		# Cut the two slopes vertically so their snow caps share a ridge.
		var eave := Vector2(5.1 * s, 2.66)
		var ridge := Vector2(0, 4.24)
		var start := ridge if s > 0.0 else eave
		var end := eave if s > 0.0 else ridge
		var roof := Vector2(0, 0.32)
		var snow := Vector2(0, 0.81)
		_sweep([start, end, end + roof, start + roof], -4.59, 0.69, SLATE)
		_sweep([start + roof, end + roof, end + snow, start + snow], -4.62, 0.72, ICE)
		_beam(Vector2(3.65 * s, 3.03), Vector2(0, 4.14), 0.16, 0.115, 0.25, oak)
		_block(s * 4.35, 1.25, -2.0, 0.28, 3.66, 4.38, oak)
		_block(s * 3.93, 1.50, 0.53, 0.19, 3.26, 0.19, timber)
		_beam(Vector2(s * 3.93, 2.28), Vector2(s * 3.24, 3.0), 0.12, 0.53, 0.14, oak)
		_block(s * 2.43, 1.84, 0.09, 2.98, 1.49, 0.20, INK)
		for i in 3:
			var x := s * (1.52 + 0.915 * i)
			_block(x, 1.84, 0.19, 0.84, 1.29, 0.08, glass)
			_block(x, 2.29, 0.227, 0.84, 0.39, 0.02, Color("5d8ca8"))
		_block(s * 2.43, 1.10, 0.2, 3.15, 0.12, 0.35, ICE)
	_block(0, 3.0, 0.20, 8.85, 0.16, 0.75, oak)
	_block(0, 3.61, 0.09, 0.18, 1.15, 0.22, oak)
	_block(0, 1.10, 0.10, 1.64, 2.97, 0.20, INK)
	_block(0, 1.04, 0.20, 1.36, 2.80, 0.09, ORANGE)
	_block(0, 1.83, 0.253, 1.03, 0.74, 0.05, glass)
	_block(0.48, 0.95, 0.315, 0.067, 0.32, 0.09, ICE)
	_block(0, 2.78, 0.24, 0.5, 0.15, 0.28, GOLD)
	_block(2.52, 4.24, -2.65, 0.52, 1.99, 0.61, SLATE)
	_block(2.52, 5.30, -2.65, 0.70, 0.16, 0.81, INK)
	_block(2.52, 5.44, -2.65, 0.73, 0.12, 0.83, ICE)
	return _end("Start hut")


# Text sits on a separate plane at z=0.055. Keep the frame clear of it.
func board(accent: Color) -> ArrayMesh:
	_begin()
	_sweep([Vector2(-1.04, -0.73), Vector2(1.04, -0.73), Vector2(1.15, -0.62),
			Vector2(1.15, 0.62), Vector2(1.04, 0.73), Vector2(-1.04, 0.73),
			Vector2(-1.15, 0.62), Vector2(-1.15, -0.62)], -0.068, 0.038, INK)
	_block(0, 0.695, 0, 2.10, 0.072, 0.092, accent)
	_block(0, 0.756, -0.007, 2.12, 0.052, 0.112, ICE)
	_block(0, -0.68, 0, 2.10, 0.043, 0.092, accent)
	for s: float in [-1.0, 1.0]:
		_block(0.73 * s, -0.89, -0.108, 0.116, 1.96, 0.104, SLATE)
		_block(0.73 * s, -1.05, -0.108, 0.13, 0.14, 0.12, accent)
		_block(1.11 * s, 0.0, 0, 0.058, 1.16, 0.09, accent)
	return _end("Approach board")


# Flexible gate hinge, ferrules where the fabric meets the pole and cap.
# Reused by every pole via a single MultiMesh.
func gate_trim() -> ArrayMesh:
	_begin()
	_block(0, -0.83, 0, 0.109, 0.26, 0.109, INK)
	_block(0, -0.70, 0, 0.090, 0.08, 0.090, GOLD)
	for y: float in [-0.085, 0.686, 0.958]:
		_block(0, y, 0, 0.06, 0.055, 0.06, SLATE)
	return _end("Gate trim")


# Endpoints are in world space. The contact line is y=0 in the un-sheared
# profile; both kink sections meet exactly at their shared top coordinate.
func feature(r: Dictionary, terrain: Terrain) -> ArrayMesh:
	_begin()
	var a: Vector3 = r.a
	var b: Vector3 = r.b
	var length := Vector2(b.x - a.x, b.z - a.z).length()
	_fall = (b.y - a.y) / length
	var w: float = r.half_w
	if r.kind == "box":
		var depth := maxf(a.y - terrain.raw_height(a.x, a.z), b.y - terrain.raw_height(b.x, b.z)) + 0.4
		_block(0, -depth * 0.5 - 0.025, length * 0.5, w * 2 - 0.045, depth, length - 0.024, INK)
		# Brushed edge, polymer running surface and recessed colour fascia.
		_sweep([Vector2(-w, -0.052), Vector2(w, -0.052), Vector2(w, -0.014),
				Vector2(w - 0.014, 0), Vector2(-w + 0.014, 0), Vector2(-w, -0.014)], 0, length,
				STEEL, [SLATE, STEEL, ICE, ICE, ICE, STEEL])
		_block(0, -0.16, length * 0.5, w * 2 - 0.018, 0.186, length - 0.012, TEAL)
		for z: float in [0.19, length - 0.19]:
			_block(0, -0.19, z, w * 2 - 0.012, 0.24, 0.21, ICE)
		for i in range(1, ceili(length / 2.0)):
			_block(0, -0.16, i * 2.0, w * 2 - 0.011, 0.192, 0.037, SLATE)
	else:
		# Steel coping. Its twelve-sided crown touches the analytic line.
		var profile: Array[Vector2] = []
		for i in 12:
			profile.append(Vector2(cos(i * TAU / 12), sin(i * TAU / 12) - 1.0) * w)
		_sweep(profile, 0, length, STEEL,
				[STEEL, ICE, ICE, ICE, ICE, STEEL, SLATE, SLATE, SLATE, SLATE, SLATE, SLATE])
		_block(0, -0.155, length * 0.5, w * 1.6, 0.16, length - 0.012, ORANGE)
		_block(0, -0.239, length * 0.5, w * 1.84, 0.033, length - 0.024, INK)
		var bays := ceili(length / 3.0)
		for i in bays + 1:
			# A kink has one common end post, not two close neighbours.
			if i == 0 and r.has("prev"):
				continue
			var z := lerpf(0.21, length - 0.21 if not r.has("next") else length, float(i) / bays)
			var pt := a.lerp(b, z / length)
			var h := pt.y - terrain.raw_height(pt.x, pt.z) + 0.25
			_block(0, -0.5 * (h + 0.22), z, 0.086, h - 0.22, 0.10, SLATE)
			_block(0, -0.29, z, 0.09, 0.12, 0.27, INK)
			_block(0, -0.355, z, 0.088, 0.044, 0.11, GOLD)
	return _end(r.name)
