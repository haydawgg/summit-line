class_name Forest
extends Node3D
## Procedural snow-covered conifers, instanced per spatial cell with four LODs.

const CELL := 200.0
const MAX_TREES := 22000


func build(terrain: Terrain, mat: Material) -> void:
	var hi := _make_spruce(8, 7)
	var mid := _make_spruce(5, 5)
	var lo := _make_distant_spruce(false)
	var far := _make_distant_spruce(true)
	var crown_bounds := hi.get_aabb().merge(mid.get_aabb()).merge(lo.get_aabb()).merge(far.get_aabb())
	for m in [hi, mid, lo, far]:
		m.surface_set_material(0, mat)

	var fnoise := FastNoiseLite.new()
	fnoise.seed = 99
	fnoise.frequency = 0.005
	fnoise.fractal_octaves = 3

	var cells := {}
	var finish := Terrain.PARK_END if terrain.park else Terrain.COURSE_LEN
	var count := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	for k in 120000:
		if count >= MAX_TREES:
			break
		var z := rng.randf_range(-500.0, Terrain.COURSE_LEN + 1400.0)
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var hw := terrain.half_width(z)
		var e := 8.0 + pow(rng.randf(), 1.7) * 900.0
		var x := terrain.center_x(z) + side * (hw + e)
		var fn := fnoise.get_noise_2d(x, z)
		var p := 0.55 + fn * 1.4 - e / 1500.0
		if e < 30.0:
			p += 0.25
		if rng.randf() > p:
			continue
		if z > -70.0 and z < 20.0 and e < 25.0:
			continue
		if z > finish - 150.0 and z < finish + 130.0 and e < 13.0:
			continue
		var y := terrain.height(x, z)
		if y - terrain.base_height(z) > 430.0:
			continue
		var n := terrain.normal(x, z)
		if n.y < 0.78:
			continue
		var s := rng.randf_range(0.65, 1.3) * (1.0 + clampf(e / 250.0, 0.0, 0.35))
		var sx := s * rng.randf_range(0.85, 1.12)
		var b := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3(sx, s, sx))
		# slight lean downhill like real trees on slopes
		b = Basis(Quaternion(Vector3.UP, Vector3.UP.slerp(n, 0.12))) * b
		var t := Transform3D(b, Vector3(x, y - 0.25, z))
		var key := Vector2i(floori(x / CELL), floori(z / CELL))
		if not cells.has(key):
			cells[key] = []
		cells[key].append([t, rng.randf()])
		count += 1

	for key in cells:
		var list: Array = cells[key]
		# Every LOD must measure distance from the same cell centre, even
		# though its crown mesh has different bounds. Allow for wind sway.
		var xf: Transform3D = list[0][0]
		var bounds := xf * crown_bounds
		for index in range(1, list.size()):
			xf = list[index][0]
			bounds = bounds.merge(xf * crown_bounds)
		bounds = bounds.grow(1.5)
		_add_lod(list, hi, 0.0, 280.0, bounds)
		_add_lod(list, mid, 280.0, 700.0, bounds)
		_add_lod(list, lo, 700.0, 1800.0, bounds)
		# Out to where fog is about 94% opaque, so the treeline never visibly ends.
		_add_lod(list, far, 1800.0, 9000.0, bounds)


func _add_lod(list: Array, mesh: Mesh, begin: float, end: float, bounds: AABB) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.custom_aabb = bounds
	mm.instance_count = list.size()
	for i in list.size():
		mm.set_instance_transform(i, list[i][0])
		mm.set_instance_custom_data(i, Color(list[i][1], 0.0, 0.0, 0.0))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.visibility_range_begin = begin
	mmi.visibility_range_end = end
	if begin > 0.0:
		mmi.visibility_range_begin_margin = 30.0
	mmi.visibility_range_end_margin = 30.0
	mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	if begin >= 700.0:
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


# ---------------------------------------------------------------- mesh ----

# All four detail levels share the same crown envelope. Only copies get
# rotated/scaled; the tree line is still submitted in the original cell draws.
const LEADER_Y := 10.4
# Vertex UV.x is snow load; UV.y is ambient exposure (negative for bark).
const BARK := Vector2(0.0, -0.62)
const SHADE := Vector2(0.0, 0.55)


# A slightly windswept stem, shared by the detailed whorls and the distant
# crown shells. Random instance yaw keeps it from leaning one way everywhere.
func _stem(y: float) -> Vector3:
	var crown := clampf(y / LEADER_Y, 0.0, 1.0)
	return Vector3(0.49 * crown * crown, y, -0.18 * crown * crown)


func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3,
		na: Vector3, nb: Vector3, nc: Vector3, ca: Vector2, cb: Vector2, cc: Vector2, outward: Vector3) -> void:
	# Godot front faces wind clockwise. Winding is independent of the soft
	# normals so the shadow caster still matches the silhouette.
	if (b - a).cross(c - a).dot(outward) > 0.0:
		var p := b; b = c; c = p
		var n := nb; nb = nc; nc = n
		var tint := cb; cb = cc; cc = tint
	st.set_uv(ca); st.set_normal(na); st.add_vertex(a)
	st.set_uv(cb); st.set_normal(nb); st.add_vertex(b)
	st.set_uv(cc); st.set_normal(nc); st.add_vertex(c)


func _radial(angle: float) -> Vector3:
	return Vector3(cos(angle), 0.0, sin(angle))


# A trunk and dark, narrow foliage cores keep the interior
# filled behind the gaps. Only the outer boughs need individually modelled tips.
func _trunk(st: SurfaceTool) -> void:
	for i in 5:
		var d0 := _radial(i * TAU / 5.0)
		var d1 := _radial((i + 1) * TAU / 5.0)
		var b0 := _stem(-0.55) + d0 * 0.20
		var b1 := _stem(-0.55) + d1 * 0.20
		var t0 := _stem(8.6) + d0 * 0.065
		var t1 := _stem(8.6) + d1 * 0.065
		var out := (d0 + d1).normalized()
		_tri(st, b0, b1, t0, d0, d1, d0, BARK, BARK, BARK, out)
		_tri(st, b1, t1, t0, d1, d1, d0, BARK, BARK, BARK, out)


# At piste-side distance the mountainside is made of overlapping snow-loaded
# boughs, not concentric star-shaped skirts. Each shoot has a
# raised spine, swept shoulders, a drooping green tip, and an opaque underside.
func _bough(st: SurfaceTool, y: float, angle: float, length: float, width: float,
		hang: float, twist: float, shelter: float, split_tip: bool) -> void:
	var d := _radial(angle)
	var t := Vector3(-d.z, 0.0, d.x)
	var origin := _stem(y)
	var root := origin + Vector3.UP * (length * 0.30) - d * 0.04
	var crest := origin + d * (length * 0.43) + Vector3.UP * (length * 0.22) + t * twist
	var shoulder := origin + d * (length * 0.54) - Vector3.UP * (length * 0.06)
	var left := shoulder - t * width
	var right := shoulder + t * (width * 0.88) + d * (length * 0.08)
	var tip := origin + d * length + t * (twist * 1.8) - Vector3.UP * hang
	var nl := (Vector3.UP * 0.72 + d * 0.25 - t * 0.72).normalized()
	var nr := (Vector3.UP * 0.72 + d * 0.25 + t * 0.72).normalized()
	var nt := (d + Vector3.UP * 0.26).normalized()
	var end_color := Vector2(0.13, 0.90)
	var side_color := Vector2(0.50, 0.86)
	var top_color := Vector2(shelter, 0.98)
	var root_color := Vector2(0.50, 0.65)
	var down := Vector3.DOWN
	_tri(st, root, left, crest, Vector3.UP, nl, Vector3.UP, root_color, side_color, top_color, Vector3.UP)
	_tri(st, root, crest, right, Vector3.UP, Vector3.UP, nr, root_color, top_color, side_color, Vector3.UP)
	# Occasionally a low, mature branch forks into two hanging sprays.
	# The wide, irregular breaks read at speed; no alpha-cutout needle cards.
	var fringe: Array[Vector3] = [left, tip, right]
	if split_tip:
		fringe = [left, tip - t * width * 0.56,
				tip - d * length * 0.22 + Vector3.UP * length * 0.135,
				tip + t * width * 0.61 - d * length * 0.09 + Vector3.UP * length * 0.055, right]
	for j in fringe.size() - 1:
		var a := fringe[j]
		var b := fringe[j + 1]
		var first := j == 0
		var last := j == fringe.size() - 2
		_tri(st, crest, a, b, Vector3.UP, nl if first else nt, nr if last else nt,
				top_color, side_color if first else end_color, side_color if last else end_color, Vector3.UP)
		_tri(st, root, b, a, down, down, down, SHADE, SHADE, SHADE, down)


# Angular, opaque shell; no transparency sorting, textures or extra surfaces.
# The short crowns share this with both skyline LODs. Undersides are separate
# only where they can be seen from the slope.
func _shell(st: SurfaceTool, bottom: float, top: float, radius: float, sides: int,
		phase: float, snow: float, closed: bool) -> void:
	var apex := _stem(top)
	var rim := PackedVector3Array()
	var norms := PackedVector3Array()
	for i in sides:
		var d := _radial(phase + TAU * i / sides)
		var tooth := 1.0 if i % 2 == 0 else 0.78
		rim.append(_stem(bottom) + d * radius * tooth - Vector3.UP * radius * (0.16 if i % 2 == 0 else 0.01))
		norms.append((d * 0.76 + Vector3.UP * 0.66).normalized())
	var high := Vector2(snow, 0.90)
	var low := Vector2(snow * 0.60, 0.70)
	for i in sides:
		var j := (i + 1) % sides
		_tri(st, apex, rim[i], rim[j], Vector3.UP, norms[i], norms[j], high, low, low, norms[i] + norms[j])
		if closed:
			_tri(st, _stem(bottom + 0.15), rim[i], rim[j], Vector3.DOWN, Vector3.DOWN, Vector3.DOWN,
					SHADE, SHADE, SHADE, Vector3.DOWN)


func _make_spruce(tiers: int, lower_boughs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_trunk(st)
	_shell(st, 1.62, 5.80, 1.52, 5, 0.13, 0.24, false)
	_shell(st, 4.12, 8.22, 1.16, 5, 1.12, 0.30, false)
	_shell(st, 7.10, LEADER_Y, 0.74, 6, 0.73, 0.60, true)
	for i in tiers:
		# The medium tree samples the same whorl heights and handedness.
		var whorl := roundi(7.0 * i / (tiers - 1))
		var f := whorl / 7.0
		var y := 1.84 + 7.58 * f
		var radius := lerpf(2.93, 0.48, pow(f, 1.45))
		var count := lower_boughs - roundi(f * 2.0)
		# Golden-angle offsets keep the outline from stacking into spokes.
		var phase := 2.39996 * whorl
		for arm in count:
			var phase_id := whorl * 1.89 + arm * 2.91
			var angle := phase + arm * TAU / count + 0.09 * sin(phase_id * 1.81)
			var length := radius * (0.96 + 0.13 * sin(phase_id + 1.1))
			var width := length * 0.63 * tan(PI / count)
			var hang := length * (0.27 + 0.075 * cos(phase_id))
			_bough(st, y + 0.12 * sin(phase_id), angle, length, width, hang,
					length * 0.06 * sin(phase_id * 1.35), 0.88 + 0.11 * cos(phase_id * 1.7),
					lower_boughs > 5 and whorl < 6 and (arm + whorl) % 5 == 0)
	st.index()
	return st.commit()


func _make_distant_spruce(far: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_shell(st, 1.29, 6.20, 2.84, 8, 0.21, 0.77, true)
	if not far:
		_shell(st, 3.77, 8.32, 2.16, 8, 0.86, 0.82, true)
	_shell(st, 5.10 if far else 5.92, LEADER_Y, 1.62, 8, 0.43, 0.87, true)
	st.index()
	return st.commit()
