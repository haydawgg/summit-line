extends RefCounted
## Rigid, shared race equipment. Colours are cut into the meshes, not stacked
## decal planes; each of the ski/binding, boot and lens is a single surface.

const INK := Color("11213b")
const SLATE := Color("384960")
const STEEL := Color("9cb3c7")
const ICE := Color("e0f2fb")
const GOLD := Color("ffbf0a")
const FLAME := Color("e7471e")
const TEAL := Color("008b9b")

var _st := SurfaceTool.new()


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
			for j in 6:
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
