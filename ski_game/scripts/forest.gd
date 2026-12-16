class_name Forest
extends Node3D
## Procedural snow-covered conifers, instanced per spatial cell with two LODs.

const CELL := 200.0
const MAX_TREES := 22000

var _rng := RandomNumberGenerator.new()


func build(terrain: Terrain, mat: Material) -> void:
	_rng.seed = 4242
	var hi := _make_pine(8, 11, 1)
	var mid := _make_pine(5, 7, 2)
	var lo := _make_pine(3, 5, 3)
	var far := _make_far_pine()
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
		_add_lod(list, hi, 0.0, 280.0)
		_add_lod(list, mid, 280.0, 700.0)
		_add_lod(list, lo, 700.0, 1800.0)
		# Out to where fog is about 94% opaque, so the treeline never visibly ends.
		_add_lod(list, far, 1800.0, 9000.0)


func _add_lod(list: Array, mesh: Mesh, begin: float, end: float) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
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

## Two stacked cones for distant trees (32 triangles). Normals are tilted
## up so the shader dusts them with roughly the snow cover of the near trees.
func _make_far_pine() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 8
	for tier in [[0.6, 6.4, 2.8], [4.6, 10.6, 1.7]]:
		var y0: float = tier[0]
		var apex := Vector3(0, tier[1], 0)
		var r: float = tier[2]
		var c_apex := Color(1.0, 1.0, 1.0)
		var c_rim := Color(1.0, 1.0, 0.6)
		for i in sides:
			var d0 := Vector3(cos(float(i) / sides * TAU), 0, sin(float(i) / sides * TAU))
			var d1 := Vector3(cos(float(i + 1) / sides * TAU), 0, sin(float(i + 1) / sides * TAU))
			var n0 := (d0 * 0.75 + Vector3.UP * 0.66).normalized()
			var n1 := (d1 * 0.75 + Vector3.UP * 0.66).normalized()
			var p0 := d0 * r + Vector3(0, y0, 0)
			var p1 := d1 * r + Vector3(0, y0, 0)
			_tri(st, apex, p0, p1, Vector3.UP, n0, n1, c_apex, c_rim, c_rim, (n0 + n1).normalized())
			var under := Color(1.0, 0.0, 0.3)
			_tri(st, Vector3(0, y0 + 0.8, 0), p0, p1, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN, under, under, under, Vector3.DOWN)
	st.index()
	return st.commit()


func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3,
		ca: Color, cb: Color, cc: Color, outward: Vector3) -> void:
	# Godot front faces are clockwise; make sure the face points "outward".
	if (b - a).cross(c - a).dot(outward) > 0.0:
		var t := b; b = c; c = t
		var tn := nb; nb = nc; nc = tn
		var tc := cb; cb = cc; cc = tc
	st.set_color(ca); st.set_normal(na); st.add_vertex(a)
	st.set_color(cb); st.set_normal(nb); st.add_vertex(b)
	st.set_color(cc); st.set_normal(nc); st.add_vertex(c)


func _make_pine(tiers: int, pts: int, seed_v: int) -> ArrayMesh:
	_rng.seed = 777 + seed_v
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var height := 10.0
	var base_y := 1.3
	var bark_c := Color(0.0, 0.0, 0.55)

	# trunk
	var sides := 6
	for i in sides:
		var a0 := float(i) / sides * TAU
		var a1 := float(i + 1) / sides * TAU
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var b0 := d0 * 0.24 + Vector3(0, -0.5, 0)
		var b1 := d1 * 0.24 + Vector3(0, -0.5, 0)
		var t0 := d0 * 0.08 + Vector3(0, height * 0.7, 0)
		var t1 := d1 * 0.08 + Vector3(0, height * 0.7, 0)
		var out := (d0 + d1).normalized()
		_tri(st, b0, b1, t0, d0, d1, d0, bark_c, bark_c, bark_c, out)
		_tri(st, b1, t1, t0, d1, d1, d0, bark_c, bark_c, bark_c, out)

	for t in tiers:
		var f := float(t) / tiers
		var y0 := base_y + pow(f, 0.85) * (height - base_y) * 0.86
		var tier_h := (height - base_y) / tiers * 2.1
		var r := lerpf(2.9, 0.55, pow(f, 0.8)) * _rng.randf_range(0.92, 1.08)
		var apex := Vector3(_rng.randf_range(-0.05, 0.05), y0 + tier_h, _rng.randf_range(-0.05, 0.05))
		var n_ring := pts * 2
		var ring: Array[Vector3] = []
		var rnorm: Array[Vector3] = []
		var a_off := _rng.randf() * TAU
		for i in n_ring:
			var a := a_off + float(i) / n_ring * TAU + _rng.randf_range(-0.08, 0.08)
			var tip := i % 2 == 0
			var rr := r * (1.0 if tip else 0.62) * _rng.randf_range(0.88, 1.1)
			var droop := (0.42 if tip else 0.12) * (r / 2.9) + _rng.randf_range(-0.05, 0.05)
			var dir := Vector3(cos(a), 0, sin(a))
			ring.append(dir * rr + Vector3(0, y0 - droop, 0))
			rnorm.append((dir * tier_h + Vector3.UP * r * 1.2).normalized())
		var ao_top := lerpf(0.75, 1.0, f)
		var ao_rim := lerpf(0.55, 0.9, f)
		var c_apex := Color(1.0, 1.0, ao_top)
		var c_rim := Color(1.0, 1.0, ao_rim)
		var under_c := Color(1.0, 0.0, ao_rim * 0.45)
		var under_center := Vector3(0, y0 + tier_h * 0.28, 0)
		for i in n_ring:
			var p0 := ring[i]
			var p1 := ring[(i + 1) % n_ring]
			var n0 := rnorm[i]
			var n1 := rnorm[(i + 1) % n_ring]
			var out := (n0 + n1).normalized()
			_tri(st, apex, p0, p1, Vector3.UP, n0, n1, c_apex, c_rim, c_rim, out)
			var dn := Vector3(out.x, -0.6, out.z).normalized()
			_tri(st, under_center, p0, p1, Vector3.DOWN, dn, dn, under_c, under_c, under_c, Vector3.DOWN)
	st.index()
	return st.commit()
