extends RefCounted
## Race-kit meshes and bind-space garment mapping. Equipment finishes are
## cut into the geometry rather than stacked onto it with decal planes.

const INK := Color("11213b")
const SLATE := Color("384960")
const STEEL := Color("9cb3c7")
const ICE := Color("e0f2fb")
const GOLD := Color("ffbf0a")
const FLAME := Color("e7471e")
const TEAL := Color("008b9b")

var _st := SurfaceTool.new()


## Front and back share an original printed panel. The sign of bind-space Z
## orients the type; it stays attached when a skinned spine folds or twists.
## The side of the print is symmetric, so the flank needs no UV seam vertex.
static func add_shell_uvs(arrays: Array, center_y: float) -> void:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var print_uv := PackedVector2Array()
	var facing := PackedVector2Array()
	print_uv.resize(verts.size())
	facing.resize(verts.size())
	for i in verts.size():
		var p := verts[i]
		print_uv[i] = Vector2(0.5 + p.x / 0.466, 0.5 - (p.y - center_y) / 0.784)
		facing[i] = Vector2(p.z, 0.0)
	arrays[Mesh.ARRAY_TEX_UV] = print_uv
	arrays[Mesh.ARRAY_TEX_UV2] = facing


func _begin() -> void:
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_st.set_smooth_group(-1)


func _end() -> ArrayMesh:
	_st.generate_normals()
	_st.index()
	return _st.commit()


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, end := Color.TRANSPARENT) -> void:
	_st.set_color(col.srgb_to_linear())
	_st.add_vertex(a)
	_st.add_vertex(b)
	if end.a > 0.0:
		_st.set_color(end.srgb_to_linear())
	_st.add_vertex(c)
	_st.add_vertex(c)
	_st.add_vertex(d)
	_st.set_color(col.srgb_to_linear())
	_st.add_vertex(a)


## Chamfered sections of the binding or boot. Each row sets height, half
## width, rear and front limits, and the finish leading up to the next row.
func _shell(profile: Array) -> void:
	var prior := PackedVector3Array()
	for i in profile.size():
		var row: Array = profile[i]
		var y: float = row[0]
		var w: float = row[1]
		var back: float = row[2]
		var front: float = row[3]
		var cut := minf(w * 0.38, (front - back) * 0.27)
		var ring := PackedVector3Array([
			Vector3(-w + cut, y, back), Vector3(w - cut, y, back),
			Vector3(w, y, back + cut), Vector3(w, y, front - cut),
			Vector3(w - cut, y, front), Vector3(-w + cut, y, front),
			Vector3(-w, y, front - cut), Vector3(-w, y, back + cut),
		])
		if i > 0:
			for j in 8:
				var k := (j + 1) % 8
				_quad(prior[j], prior[k], ring[k], ring[j], profile[i - 1][4])
		if i == 0 or i == profile.size() - 1:
			if i == 0:
				ring.reverse()
			for j in [1, 3, 5]:
				_quad(ring[0], ring[j], ring[j + 1], ring[j + 2], row[4])
			if i == 0:
				ring.reverse()
		prior = ring


## +Z forward. First three columns describe length, rocker and sidecut;
## the last two set the topsheet and contrasting base for the next section.
## Keep the flat running surface at the height used by Skier._ski_follow.
const SKI := [
	[-0.910, 0.084, 0.016, INK, GOLD],
	[-0.902, 0.078, 0.035, INK, GOLD],
	[-0.878, 0.062, 0.048, GOLD, GOLD],
	[-0.829, 0.034, 0.051, GOLD, GOLD],
	[-0.776, 0.014, 0.052, GOLD, INK],
	[-0.721, 0.005, 0.052, GOLD, INK],
	[-0.660, 0.003, 0.051, INK, TEAL],
	[-0.597, 0.003, 0.049, ICE, TEAL],
	[-0.567, 0.003, 0.048, INK, TEAL],
	[-0.445, 0.003, 0.044, TEAL, GOLD],
	[-0.371, 0.003, 0.042, GOLD, INK],
	[0.000, 0.003, 0.038, GOLD, INK],
	[0.313, 0.003, 0.042, INK, INK],
	[0.414, 0.003, 0.045, TEAL, TEAL],
	[0.522, 0.003, 0.048, ICE, TEAL],
	[0.557, 0.003, 0.049, GOLD, GOLD],
	[0.665, 0.003, 0.052, GOLD, INK],
	[0.720, 0.005, 0.054, GOLD, INK],
	[0.773, 0.013, 0.055, GOLD, GOLD],
	[0.824, 0.029, 0.055, GOLD, GOLD],
	[0.875, 0.056, 0.053, FLAME, FLAME],
	[0.911, 0.083, 0.046, FLAME, FLAME],
	[0.931, 0.100, 0.031, FLAME, FLAME],
	[0.936, 0.105, 0.012, FLAME, FLAME],
]


func ski() -> ArrayMesh:
	_begin()
	var prior := PackedVector3Array()
	for i in SKI.size():
		var z: float = SKI[i][0]
		var y: float = SKI[i][1]
		var w: float = SKI[i][2]
		# Slant the livery only on the flat deck.
		var rake := 0.045 if absf(z) > 0.30 and absf(z) < 0.61 else 0.0
		var h := 0.018 - 0.006 * smoothstep(0.55, 0.93, absf(z))
		var ring := PackedVector3Array([
			Vector3(-w, y + h, z - rake), Vector3(w, y + h, z + rake),
			Vector3(w, y + 0.004, z + rake), Vector3(w, y, z + rake),
			Vector3(-w, y, z - rake), Vector3(-w, y + 0.004, z - rake),
		])
		if i > 0:
			var finish := [SKI[i - 1][3], INK, STEEL, SKI[i - 1][4], STEEL, INK]
			# Thin graphite rails frame the topsheet; on edge the bevel turns
			# to the light and separates the loaded ski from bright snow.
			var last_l := prior[0].lerp(prior[1], 0.125) + Vector3.UP * 0.002
			var last_r := prior[1].lerp(prior[0], 0.125) + Vector3.UP * 0.002
			var next_l := ring[0].lerp(ring[1], 0.125) + Vector3.UP * 0.002
			var next_r := ring[1].lerp(ring[0], 0.125) + Vector3.UP * 0.002
			_quad(prior[0], last_l, next_l, ring[0], INK)
			_quad(last_l, last_r, next_r, next_l, finish[0])
			_quad(last_r, prior[1], ring[1], next_r, INK)
			for j in range(1, 6):
				var k := (j + 1) % 6
				_quad(prior[j], prior[k], ring[k], ring[j], finish[j])
		if i == 0:
			_quad(ring[0], ring[4], ring[3], ring[1], INK)
		elif i == SKI.size() - 1:
			_quad(ring[0], ring[1], ring[3], ring[4], FLAME)
		prior = ring
	# The toe and heel pieces stay on the ski when the binding releases.
	_shell([[0.021, 0.039, -0.234, 0.199, INK], [0.042, 0.042, -0.224, 0.191, SLATE]])
	_shell([[0.041, 0.044, -0.232, -0.136, SLATE], [0.076, 0.043, -0.224, -0.137, INK],
			[0.108, 0.035, -0.200, -0.146, FLAME], [0.123, 0.033, -0.217, -0.154, FLAME]])
	_shell([[0.041, 0.045, 0.129, 0.202, STEEL], [0.073, 0.049, 0.138, 0.194, INK],
			[0.093, 0.032, 0.145, 0.177, INK]])
	return _end()


func boot() -> ArrayMesh:
	_begin()
	# Rubber sole, tapered toe, instep, forward-leaning cuff and power strap.
	_shell([[0.042, 0.052, -0.153, 0.154, INK], [0.066, 0.060, -0.152, 0.154, SLATE],
			[0.081, 0.060, -0.145, 0.150, ICE], [0.111, 0.059, -0.137, 0.137, ICE],
			[0.128, 0.057, -0.131, 0.088, STEEL], [0.163, 0.062, -0.120, 0.050, SLATE],
			[0.183, 0.068, -0.111, 0.042, INK], [0.218, 0.072, -0.102, 0.044, ICE],
			[0.256, 0.074, -0.097, 0.050, INK], [0.266, 0.076, -0.095, 0.053, FLAME],
			[0.291, 0.077, -0.091, 0.058, INK], [0.304, 0.068, -0.084, 0.054, INK]])
	_shell([[0.117, 0.061, 0.045, 0.085, INK], [0.141, 0.055, 0.047, 0.074, GOLD]])
	_shell([[0.199, 0.074, -0.019, 0.052, GOLD], [0.215, 0.074, -0.015, 0.052, GOLD]])
	return _end()


## Open-face helmet, not a sphere around the entire head. The brow clears
## the goggles while the same shell drops around each ear and the nape.
## Crown, vents and rear sight stripe cost one opaque surface.
func helmet() -> ArrayMesh:
	_begin()
	_st.set_smooth_group(0)
	const SIDES := 32
	var sections: Array[PackedVector3Array] = []
	for i in 9:
		var ring := PackedVector3Array()
		for j in SIDES:
			var a := TAU * j / float(SIDES)
			var x := cos(a)
			var z := sin(a)
			var ear := smoothstep(0.50, 0.94, absf(x)) * (1.0 - smoothstep(0.20, 0.75, z))
			var cut := lerpf(-0.061, 0.022, smoothstep(0.0, 0.78, z)) - 0.030 * ear
			var y: float
			var r: float
			match i:
				0: y = cut + 0.006; r = 0.103
				1: y = cut; r = 0.113
				2: y = lerpf(cut, 0.040, 0.40); r = 0.122
				3: y = 0.040; r = 0.126
				4: y = 0.061; r = 0.119
				5: y = 0.083; r = 0.103
				6: y = 0.102; r = 0.081
				7: y = 0.115; r = 0.051
				_: y = 0.121; r = 0.024
			if i == 4 and z < -0.45 and absf(x) > 0.25 and absf(x) < 0.77:
				r -= 0.004  # two recessed outlets at the back of the shell
			ring.append(Vector3(r * x, y, r * z))
		sections.append(ring)
	for i in sections.size() - 1:
		var row := sections[i]
		var next := sections[i + 1]
		for j in SIDES:
			var k := (j + 1) % SIDES
			var a := TAU * (j + 0.5) / float(SIDES)
			var x := cos(a)
			var z := sin(a)
			var finish := ICE
			if i == 0 or (i == 1 and z < 0.65):
				finish = INK
			elif i == 3 and z < -0.45 and absf(x) > 0.25 and absf(x) < 0.77:
				finish = SLATE
			elif absf(x) < 0.27 and (z < 0.0 or i >= 5):
				finish = TEAL
			elif x > 0.27 and x < 0.44 and (z < 0.0 or i >= 5):
				finish = INK
			_quad(row[j], row[k], next[k], next[j], finish)
	# A shallow dome, with no degenerate triangles at the apex.
	var top := sections[-1]
	for j in SIDES:
		var k := (j + 1) % SIDES
		_st.set_color(ICE.srgb_to_linear())
		_st.add_vertex(top[j])
		_st.add_vertex(top[k])
		_st.add_vertex(Vector3.UP * 0.123)
	return _end()


## Wrap around the helmet instead of burying a straight lens in its shell.
## Ease the corners and raise the lower edge over the nose.
func visor() -> ArrayMesh:
	_begin()
	var prior := PackedVector3Array()
	var lens := [Color("9e1532"), Color("ef4911"), GOLD, Color("fff09b")]
	for i in 21:
		var angle := (i - 10) * 0.108
		var h := 0.049 - 0.020 * smoothstep(0.76, 1.08, absf(angle))
		var low := -h + 0.017 * (1.0 - smoothstep(0.0, 0.27, absf(angle)))
		var d := Vector3(sin(angle), 0, cos(angle))
		var ring := PackedVector3Array([
			d * 0.125 + Vector3.UP * h,
			d * 0.140 + Vector3.UP * (h - 0.009),
			d * 0.144 + Vector3.UP * (h * 0.28),
			d * 0.144 + Vector3.UP * (low * 0.42),
			d * 0.139 + Vector3.UP * (low + 0.008),
			d * 0.124 + Vector3.UP * low,
		])
		if i > 0:
			for j in ring.size() - 1:
				var rim := i == 1 or i == 20 or j == 0 or j == ring.size() - 2
				_quad(prior[j], ring[j], ring[j + 1], prior[j + 1],
						INK if rim else lens[j - 1], INK if rim else lens[j])
		prior = ring
	return _end()


## Stripes on the upper sleeve are visible from the rear as well as in replay.
## Taper the ends back into the existing arm, which narrows toward the elbow.
func armband() -> ArrayMesh:
	_begin()
	var bands := [[-0.055, 0.061, INK], [-0.045, 0.066, INK], [-0.029, 0.065, ICE],
			[0.007, 0.064, TEAL], [0.031, 0.063, INK], [0.046, 0.062, INK], [0.054, 0.057]]
	var prior := PackedVector3Array()
	for i in bands.size():
		var ring := PackedVector3Array()
		for j in 16:
			var a := TAU * j / 16.0
			ring.append(Vector3(cos(a) * bands[i][1], bands[i][0], sin(a) * bands[i][1]))
		if i > 0:
			for j in 16:
				var k := (j + 1) % 16
				_quad(prior[j], prior[k], ring[k], ring[j], bands[i - 1][2])
		prior = ring
	return _end()


## +Y runs from hand to tip along Skier._seg. One tapered matte shaft, molded
## grip and bright ferrule per pole. The contrasting lower band stays legible
## against the snow on a pole plant, without full-shaft mirror highlights.
func pole(length: float) -> ArrayMesh:
	_begin()
	var half := length * 0.5
	var profile := [
		[-half, 0.014, INK], [-half + 0.008, 0.021, INK],
		[-half + 0.026, 0.020, SLATE], [-half + 0.044, 0.015, INK],
		[-half + 0.126, 0.015, INK], [-half + 0.135, 0.020, SLATE],
		[-half + 0.148, 0.018, TEAL], [-half + 0.160, 0.011, TEAL],
		[-half + 0.28, 0.010, ICE], [-half + 0.33, 0.010, INK],
		[half - 0.32, 0.008, GOLD], [half - 0.21, 0.008, FLAME],
		[half - 0.13, 0.009, INK], [half - 0.06, 0.009, STEEL],
		[half - 0.015, 0.005, SLATE], [half, 0.002, SLATE],
	]
	var prev := PackedVector3Array()
	for i in profile.size():
		var row: Array = profile[i]
		var ring := PackedVector3Array()
		for j in 8:
			var a := TAU * j / 8.0
			ring.append(Vector3(cos(a) * row[1], row[0], sin(a) * row[1]))
		for j in 8:
			var k := (j + 1) % 8
			if i > 0:
				_quad(prev[j], prev[k], ring[k], ring[j], profile[i - 1][2])
			if i == 0 or i == profile.size() - 1:
				_st.set_color((row[2] as Color).srgb_to_linear())
				_st.add_vertex(Vector3(0.0, row[0], 0.0))
				_st.add_vertex(ring[k] if i == 0 else ring[j])
				_st.add_vertex(ring[j] if i == 0 else ring[k])
		prev = ring
	return _end()
