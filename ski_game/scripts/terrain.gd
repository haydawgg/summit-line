class_name Terrain
extends RefCounted
## Analytic mountain: one height function drives both the rendered mesh and
## the skier physics, so the two always agree.

const Z_MIN := -900.0
const Z_MAX := 4800.0
const COURSE_LEN := 2500.0
const KICKERS := [470.0, 1040.0, 1690.0, 2180.0]
const KICK_H := 1.7
const KICK_LEN := 16.0
const LAT_COLS := 240
const LAT_A := 150.0
const LAT_EXTENT := 2600.0
const ROWS_PER_CHUNK := 48
const RING_CENTER := Vector2(0.0, 1900.0)
const PARK_GRADE := 0.17
const PARK_END := 1440.0
# kicker sizes for the terrain park: height, takeoff angle (deg), deck length
# height, takeoff angle (deg), deck length, furthest designed landing distance
const PARK_SIZES := {
	"S": [1.2, 18.0, 4.0, 17.0],
	"M": [1.9, 22.0, 7.0, 24.0],
	"L": [2.6, 25.0, 10.0, 30.0],
	"XL": [3.2, 27.0, 13.0, 36.0],
}
const LAND_REL := 0.42
const KNUCKLE := 3.0
const TRANS := 8.0
const RUNOUT := 0.12

var n_roll := FastNoiseLite.new()
var n_detail := FastNoiseLite.new()
var n_ridge := FastNoiseLite.new()
var n_peaks := FastNoiseLite.new()
var n_crag := FastNoiseLite.new()
var base_tab := PackedFloat32Array()

var park := false
## Snow features baked into the height field (park kickers, rail on-ramps).
var features: Array[Dictionary] = []
## Rails and boxes: {a, b (top-line endpoints), half_w, kind, name}
var rails: Array[Dictionary] = []

var _rows := PackedFloat32Array()
var _cols := PackedFloat32Array()
var _results := {}
var _mutex := Mutex.new()


func _init(park_mode := false) -> void:
	park = park_mode
	n_roll.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n_roll.seed = 11
	n_roll.frequency = 0.0075
	n_roll.fractal_octaves = 2

	n_detail.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n_detail.seed = 23
	n_detail.frequency = 0.028
	n_detail.fractal_octaves = 4

	n_ridge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n_ridge.seed = 5
	n_ridge.frequency = 0.0011
	n_ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	n_ridge.fractal_octaves = 5

	n_crag.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n_crag.seed = 31
	n_crag.frequency = 0.0028
	n_crag.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	n_crag.fractal_octaves = 3
	n_crag.fractal_gain = 0.4

	n_peaks.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n_peaks.seed = 77
	n_peaks.frequency = 0.00032
	n_peaks.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	n_peaks.fractal_octaves = 6
	_build_table()
	if park:
		_layout_park()


# ---------------------------------------------------------------- profile --

func grade(z: float) -> float:
	if z < -40.0:
		return lerpf(0.06, 0.8, clampf((-40.0 - z) / 140.0, 0.0, 1.0))
	if park:
		var gp := PARK_GRADE + 0.015 * sin(z * 0.004)
		gp = lerpf(0.06, gp, smoothstep(0.0, 50.0, z))
		gp = lerpf(gp, 0.3, smoothstep(PARK_END + 60.0, PARK_END + 200.0, z) * (1.0 - smoothstep(COURSE_LEN - 200.0, COURSE_LEN - 60.0, z)))
		gp = lerpf(gp, -0.015, smoothstep(COURSE_LEN - 60.0, COURSE_LEN + 160.0, z))
		return lerpf(gp, 0.0, smoothstep(COURSE_LEN + 300.0, COURSE_LEN + 500.0, z))
	var g := 0.30 + 0.11 * sin(z * 0.0031 + 0.4) + 0.06 * sin(z * 0.0087 + 2.1) + 0.025 * sin(z * 0.023)
	g += 0.16 * exp(-pow((z - 1330.0) / 80.0, 2.0))
	for k in KICKERS:
		g += 0.14 * exp(-pow((z - float(k) - 24.0) / 14.0, 2.0))
	g = lerpf(0.06, g, smoothstep(0.0, 90.0, z))
	g = lerpf(g, -0.015, smoothstep(COURSE_LEN - 60.0, COURSE_LEN + 160.0, z))
	g = lerpf(g, 0.0, smoothstep(COURSE_LEN + 300.0, COURSE_LEN + 500.0, z))
	return g


func _build_table() -> void:
	var n := int(Z_MAX - Z_MIN) + 2
	base_tab.resize(n)
	var i0 := int(-Z_MIN)
	base_tab[i0] = 0.0
	for i in range(i0 + 1, n):
		base_tab[i] = base_tab[i - 1] - grade(Z_MIN + float(i) - 0.5)
	for i in range(i0 - 1, -1, -1):
		base_tab[i] = base_tab[i + 1] + grade(Z_MIN + float(i) + 0.5)


func base_height(z: float) -> float:
	var f := clampf(z - Z_MIN, 0.0, float(base_tab.size()) - 1.001)
	var i := int(f)
	return lerpf(base_tab[i], base_tab[i + 1], f - float(i))


func center_x(z: float) -> float:
	var a := smoothstep(-250.0, 0.0, z) * (0.3 if park else 1.0)
	return a * (40.0 * sin(z * 0.0033) + 15.0 * sin(z * 0.0089 + 1.7) - 15.0 * sin(1.7))


func center_slope(z: float) -> float:
	return (center_x(z + 1.0) - center_x(z - 1.0)) * 0.5


func half_width(z: float) -> float:
	var w := 30.0 + 7.0 * sin(z * 0.0047 + 0.7)
	if park:
		w = 36.0 + 3.0 * sin(z * 0.006)
	w = lerpf(22.0, w, smoothstep(-40.0, 60.0, z))
	w = lerpf(w, 75.0, smoothstep(COURSE_LEN - 40.0, COURSE_LEN + 140.0, z))
	return w


## Direction of travel along the course (unit, horizontal).
func course_dir(z: float) -> Vector3:
	return Vector3(center_slope(z), 0.0, 1.0).normalized()


# ----------------------------------------------------------------- height --

func height(x: float, z: float) -> float:
	var h := raw_height(x, z)
	if park:
		var d := x - center_x(z)
		for f in features:
			if z > f.z0 and z < f.z1:
				h += _feature(f, d, z)
	return h


func _feature(f: Dictionary, d: float, z: float) -> float:
	var hw: float = f.w * 0.5
	var lat := 1.0 - smoothstep(hw, hw + float(f.fall), absf(d - float(f.d)))
	if lat <= 0.0:
		return 0.0
	var s: float = z - float(f.lip)
	var p := 0.0
	var t: float = f.t
	if s <= 0.0:
		var u: float = maxf(s + float(f.lr), 0.0)
		p = float(f.slope) * u * u / (2.0 * float(f.lr))
	elif s <= t:
		p = float(f.h) + float(f.deck) * s
	elif f.kind == "onramp":
		var u: float = (s - t) / float(f.ll)
		p = float(f.pt) * 0.5 * (1.0 + cos(PI * clampf(u, 0.0, 1.0)))
	else:
		var x := s - t
		var pt: float = f.pt
		var lin: float = f.lin
		if x <= KNUCKLE:
			p = pt - LAND_REL * x * x / (2.0 * KNUCKLE)
		else:
			x -= KNUCKLE
			var y0 := pt - LAND_REL * KNUCKLE * 0.5
			if x <= lin:
				p = y0 - LAND_REL * x
			else:
				x -= lin
				var y1 := y0 - LAND_REL * lin
				if x <= TRANS:
					p = y1 - LAND_REL * x + (LAND_REL + RUNOUT) * x * x / (2.0 * TRANS)
				else:
					x -= TRANS
					var y2 := y1 - LAND_REL * TRANS + (LAND_REL + RUNOUT) * TRANS * 0.5
					var dend := -y2 / RUNOUT
					if x <= dend - 3.0:
						p = y2 + RUNOUT * x
					elif x <= dend + 3.0:
						p = -RUNOUT * pow(dend + 3.0 - x, 2.0) / 12.0
	return p * lat


func raw_height(x: float, z: float) -> float:
	var c := center_x(z)
	var d := x - c
	var hw := half_width(z)
	var h := base_height(z)
	var tilt := 0.045 * sin(z * 0.0057 + 1.0) * smoothstep(0.0, 120.0, z) * (1.0 - smoothstep(COURSE_LEN - 120.0, COURSE_LEN, z))
	h += clampf(d, -hw, hw) * tilt
	var a := absf(d) - hw
	var e := 0.5 * (a + sqrt(a * a + 36.0))
	h += 0.06 * e + 0.00012 * e * e / (1.0 + e / 2500.0)
	var ridge := n_ridge.get_noise_2d(x, z) * 0.5 + 0.5
	var mtn := smoothstep(650.0, 2500.0, e)
	h += mtn * (500.0 + 850.0 * ridge)
	if e > 350.0:
		h += n_crag.get_noise_2d(x, z) * 110.0 * smoothstep(350.0, 1400.0, e)
	h += n_roll.get_noise_2d(x, z) * (1.4 + minf(e * 0.035, 9.0))
	if e > 1.0:
		h += n_detail.get_noise_2d(x, z) * clampf(e / 30.0, 0.0, 1.0) * (1.2 + minf(e * 0.006, 4.0))
	if z > 3400.0:
		var t := smoothstep(3400.0, 4800.0, z)
		h += t * t * (500.0 + 700.0 * ridge)
	for k in ([] if park else KICKERS):
		var s := z - float(k)
		if s > -KICK_LEN and s < 8.0:
			var lat := 1.0 - smoothstep(6.0, 10.0, absf(d))
			if lat > 0.0:
				var p := 0.0
				if s <= 0.0:
					var u := (s + KICK_LEN) / KICK_LEN
					p = KICK_H * u * u
				else:
					p = KICK_H * (1.0 - smoothstep(0.0, 8.0, s))
				h += p * lat
	return h


# ------------------------------------------------------------------- park --

func _add_kicker(lip: float, d: float, size: String) -> void:
	var spec: Array = PARK_SIZES[size]
	var h: float = spec[0]
	var takeoff: float = tan(deg_to_rad(spec[1]))
	var t: float = spec[2]
	var slope := PARK_GRADE + takeoff
	var lr := 2.0 * h / slope
	var deck := PARK_GRADE - 0.05
	var pt := h + deck * t
	var lin := maxf(2.0, float(spec[3]) - t - KNUCKLE)
	var y0 := pt - LAND_REL * KNUCKLE * 0.5
	var y2 := y0 - LAND_REL * lin - LAND_REL * TRANS + (LAND_REL + RUNOUT) * TRANS * 0.5
	var total := t + KNUCKLE + lin + TRANS + (-y2 / RUNOUT) + 3.0
	features.append({"kind": "kicker", "size": size, "lip": lip, "d": d, "w": 9.0 + h * 1.5,
		"fall": 7.0, "h": h, "slope": slope, "lr": lr, "t": t, "deck": deck, "pt": pt, "lin": lin,
		"ll": 0.0, "z0": lip - lr - 0.1, "z1": lip + total + 0.1})


func _add_onramp(lip: float, d: float, h: float, w: float) -> void:
	var slope := 0.24
	var lr := 2.0 * h / slope
	features.append({"kind": "onramp", "size": "", "lip": lip, "d": d, "w": w, "fall": 1.5,
		"h": h, "slope": slope, "lr": lr, "t": 0.0, "deck": 0.0, "pt": h, "ll": 2.2,
		"z0": lip - lr - 0.1, "z1": lip + 2.3})


## kind: "box" or "rail". Height is above the raw snow at each end.
func _add_rail(kind: String, z0: float, length: float, d: float, h0: float, h1: float, label: String) -> void:
	var hw := 0.3 if kind == "box" else 0.045
	_add_onramp(z0 - 0.1, d, h0 - (0.03 if kind == "box" else 0.45), hw * 2.0 + 1.6)
	var z1 := z0 + length
	var a := Vector3(center_x(z0) + d, raw_height(center_x(z0) + d, z0) + h0, z0)
	var b := Vector3(center_x(z1) + d, raw_height(center_x(z1) + d, z1) + h1, z1)
	rails.append({"a": a, "b": b, "half_w": hw, "kind": kind, "name": label})


func _add_kink(z0: float, l1: float, l2: float, d: float) -> void:
	_add_onramp(z0 - 0.2, d, 0.45, 1.7)
	var x0 := center_x(z0) + d
	var a := Vector3(x0, raw_height(x0, z0) + 0.85, z0)
	var zk := z0 + l1
	var xk := center_x(zk) + d
	var k := Vector3(xk, raw_height(xk, zk) + 0.95, zk)
	var z2 := zk + l2
	var x2 := center_x(z2) + d
	var b := Vector3(x2, raw_height(x2, z2) + 0.5, z2)
	rails.append({"a": a, "b": k, "half_w": 0.045, "kind": "rail", "name": "kink"})
	rails.append({"a": k, "b": b, "half_w": 0.045, "kind": "rail", "name": "kink"})


func _layout_park() -> void:
	_add_kicker(90.0, 0.0, "S")
	_add_rail("box", 165.0, 9.0, -11.0, 0.45, 0.45, "flat box")
	_add_rail("rail", 168.0, 10.0, 11.0, 0.8, 0.8, "flat rail")
	_add_kicker(250.0, 0.0, "M")
	_add_rail("rail", 335.0, 12.0, -10.0, 1.1, 0.55, "down rail")
	_add_rail("box", 333.0, 14.0, 11.0, 0.5, 0.5, "long box")
	_add_kicker(430.0, 0.0, "L")
	_add_kink(525.0, 6.0, 9.0, 0.0)
	_add_kicker(610.0, -11.0, "M")
	_add_kicker(605.0, 12.0, "S")
	_add_kicker(715.0, 0.0, "L")
	_add_rail("box", 808.0, 20.0, -11.0, 0.5, 0.5, "mega box")
	_add_rail("rail", 812.0, 14.0, 11.0, 0.85, 0.85, "flat rail")
	_add_kicker(905.0, 0.0, "XL")
	_add_rail("box", 1025.0, 12.0, 0.0, 0.7, 0.4, "down box")
	_add_kicker(1100.0, 0.0, "L")
	_add_kicker(1205.0, -11.0, "M")
	_add_rail("rail", 1200.0, 11.0, 11.0, 0.9, 0.9, "flat rail")
	_add_kicker(1310.0, 0.0, "XL")


func normal(x: float, z: float) -> Vector3:
	var e := 0.4
	var hl := height(x - e, z)
	var hr := height(x + e, z)
	var hd := height(x, z - e)
	var hu := height(x, z + e)
	return Vector3(hl - hr, 2.0 * e, hd - hu).normalized()


func point(x: float, z: float) -> Vector3:
	return Vector3(x, height(x, z), z)


## Point on the course at lateral offset d (metres from the centre line).
func course_point(z: float, d: float = 0.0) -> Vector3:
	var x := center_x(z) + d
	return Vector3(x, height(x, z), z)


# ------------------------------------------------------------------- mesh --

func _lateral_offset(t: float) -> float:
	var at := absf(t)
	return signf(t) * (LAT_A * at + (LAT_EXTENT - LAT_A) * pow(at, 4.0))


func _build_grid() -> void:
	_cols.resize(LAT_COLS + 1)
	for i in LAT_COLS + 1:
		_cols[i] = _lateral_offset(float(i) / LAT_COLS * 2.0 - 1.0)
	_rows.clear()
	var z := Z_MIN
	var lo := -120.0
	var hi := COURSE_LEN + 320.0
	while z < Z_MAX:
		_rows.append(z)
		var out := maxf(lo - z, z - hi)
		var fine := 1.0 if park and z < PARK_END + 40.0 else 1.8
		z += lerpf(fine, 9.0, clampf(out / 300.0, 0.0, 1.0))
	_rows.append(Z_MAX)


func _gen_chunk(ci: int) -> void:
	var r0 := ci * ROWS_PER_CHUNK
	var r1 := mini(r0 + ROWS_PER_CHUNK, _rows.size() - 1)
	var nr := r1 - r0 + 1
	var nc := LAT_COLS + 1
	var grid := PackedVector3Array()
	grid.resize((nr + 2) * nc)
	var hws := PackedFloat32Array()
	hws.resize(nr + 2)
	for rr in nr + 2:
		var r := clampi(r0 - 1 + rr, 0, _rows.size() - 1)
		var z := _rows[r]
		var c := center_x(z)
		hws[rr] = half_width(z)
		for i in nc:
			var x := c + _cols[i]
			grid[rr * nc + i] = Vector3(x, height(x, z), z)

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	verts.resize(nr * nc)
	norms.resize(nr * nc)
	uvs.resize(nr * nc)
	for rr in range(1, nr + 1):
		for i in nc:
			var il := maxi(i - 1, 0)
			var ir := mini(i + 1, nc - 1)
			var dxv := grid[rr * nc + ir] - grid[rr * nc + il]
			var dzv := grid[(rr + 1) * nc + i] - grid[(rr - 1) * nc + i]
			var o := (rr - 1) * nc + i
			verts[o] = grid[rr * nc + i]
			norms[o] = dzv.cross(dxv).normalized()
			uvs[o] = Vector2(_cols[i], hws[rr])

	var idx := PackedInt32Array()
	idx.resize((nr - 1) * (nc - 1) * 6)
	var k := 0
	for r in nr - 1:
		for i in nc - 1:
			var a := r * nc + i
			var b := a + 1
			var c2 := a + nc
			var d2 := c2 + 1
			idx[k] = a; idx[k + 1] = b; idx[k + 2] = c2
			idx[k + 3] = b; idx[k + 4] = d2; idx[k + 5] = c2
			k += 6

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	_mutex.lock()
	_results[ci] = arrays
	_mutex.unlock()


func build_terrain(parent: Node3D, material: Material) -> void:
	_build_grid()
	var nchunks := ceili(float(_rows.size() - 1) / ROWS_PER_CHUNK)
	var gid := WorkerThreadPool.add_group_task(_gen_chunk, nchunks, -1, true, "terrain")
	WorkerThreadPool.wait_for_group_task_completion(gid)
	for ci in nchunks:
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _results[ci])
		mesh.surface_set_material(0, material)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.name = "TerrainChunk%d" % ci
		parent.add_child(mi)
	_results.clear()


## Distant ring of high peaks surrounding the valley.
func ring_height(x: float, z: float, r: float) -> float:
	var env := smoothstep(3500.0, 6500.0, r) * (1.0 - 0.45 * smoothstep(11000.0, 18000.0, r))
	var p := n_peaks.get_noise_2d(x, z) * 0.5 + 0.5
	return -820.0 + env * (500.0 + 2300.0 * p * p)


func build_ring(parent: Node3D, material: Material) -> void:
	var rn := 70
	var an := 360
	var grid := PackedVector3Array()
	grid.resize(rn * an)
	for ri in rn:
		var r := lerpf(3500.0, 19000.0, pow(float(ri) / (rn - 1), 1.6))
		for ai in an:
			var ang := float(ai) / an * TAU
			var x := RING_CENTER.x + cos(ang) * r
			var z := RING_CENTER.y + sin(ang) * r
			grid[ri * an + ai] = Vector3(x, ring_height(x, z, r), z)
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	norms.resize(rn * an)
	uvs.resize(rn * an)
	for ri in rn:
		for ai in an:
			var a0 := grid[ri * an + (ai + an - 1) % an]
			var a1 := grid[ri * an + (ai + 1) % an]
			var r0 := grid[maxi(ri - 1, 0) * an + ai]
			var r1 := grid[mini(ri + 1, rn - 1) * an + ai]
			var n := (a1 - a0).cross(r1 - r0).normalized()
			if n.y < 0.0:
				n = -n
			norms[ri * an + ai] = n
			uvs[ri * an + ai] = Vector2(99999.0, 1.0)
	var idx := PackedInt32Array()
	for ri in rn - 1:
		for ai in an:
			var a := ri * an + ai
			var b := ri * an + (ai + 1) % an
			var c := a + an
			var d := b + an
			# winding chosen so faces point up (checked against normal)
			var tri1 := [a, c, b]
			var tri2 := [b, c, d]
			var pa := grid[a]
			var pb := grid[b]
			var pc := grid[c]
			if (pc - pa).cross(pb - pa).dot(Vector3.UP) > 0.0:
				tri1 = [a, b, c]
				tri2 = [b, d, c]
			idx.append_array(PackedInt32Array(tri1))
			idx.append_array(PackedInt32Array(tri2))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = grid
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.name = "DistantPeaks"
	parent.add_child(mi)
