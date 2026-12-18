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
# Lateral grid: 0.7 m columns on the piste centre widening to 45 m at the
# edge of the world, so the mountain faces are not built from slivers.
const LAT_COLS := 336
const LAT_A := 120.0
const LAT_POW := 3.0
const LAT_EXTENT := 2600.0
const ROWS_PER_CHUNK := 48
const COLS_PER_CHUNK := 48
const BANDS := LAT_COLS / COLS_PER_CHUNK
# Terrain detail levels: row stride, and the closest each level may be drawn.
# Column stride follows so that coarse quads stay roughly square.
const LOD_STRIDES := [1, 2, 4, 8, 16]
const LOD_MIN_DIST := [0.0, 90.0, 240.0, 600.0, 1500.0]
# Permitted height error as an angle (about one pixel at 1080p).
const LOD_ANGLE_ERROR := 0.002
const LOD_FAR := 30000.0
# How far a camera can stray beyond the piste edge (orbit and crash views).
const CAMERA_REACH := 25.0
# Leave both the fences and the full crash/orbit camera envelope untouched.
const SPUR_START := CAMERA_REACH + 7.0
const SPUR_END := 650.0
# Crest station, half-length, signed distance beyond the fence, relief (m).
# Park: a low shoulder on the warm-up, twin rock ribs behind the first fork,
# then two opposite-sided headwalls marking the XL landings.
const PARK_SPURS := [
	Vector4(215, 230, 165, 70),
	Vector4(565, 235, -148, 155),
	Vector4(655, 175, 115, 55),
	Vector4(950, 185, -125, 170),
	Vector4(1360, 255, 208, 113),
]
# Race: long staggered walls reveal one another at each jump. Leave a big
# opening at the steep rollover and widen out again on the finish straight.
const RACE_SPURS := [
	Vector4(505, 420, -180, 225),
	Vector4(1000, 340, 195, 102),
	Vector4(1710, 315, -145, 193),
	Vector4(2225, 305, 165, 85),
]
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
var n_massif := FastNoiseLite.new()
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
var _workers: Array[Terrain] = []
var _chunk_count := 0
# Park features overlapping each FEATURE_BIN metres of z, for quick lookup.
const FEATURE_BIN := 20.0
const NORMAL_STEP := 0.4
var _feature_bins: Array[PackedInt32Array] = []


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
	# Broad noise, folded once in raw_height(): continuous crests with rounded
	# tops. Folding finer octaves too would raise every small wiggle into a
	# full-height needle; the crag noise adds that detail at its own scale.
	n_ridge.fractal_type = FastNoiseLite.FRACTAL_FBM
	n_ridge.fractal_octaves = 2
	n_ridge.fractal_gain = 0.45
	# Bend the ridgelines so they branch and wander like eroded arêtes.
	n_ridge.domain_warp_enabled = true
	n_ridge.domain_warp_type = FastNoiseLite.DOMAIN_WARP_SIMPLEX
	n_ridge.domain_warp_amplitude = 260.0
	n_ridge.domain_warp_frequency = 0.0016
	n_ridge.domain_warp_fractal_type = FastNoiseLite.DOMAIN_WARP_FRACTAL_PROGRESSIVE
	n_ridge.domain_warp_fractal_octaves = 2

	# Rock buttresses and towers on the faces: broken, not a saw blade.
	n_crag.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n_crag.seed = 31
	n_crag.frequency = 0.0034
	n_crag.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	n_crag.fractal_octaves = 3
	n_crag.fractal_gain = 0.45
	n_crag.domain_warp_enabled = true
	n_crag.domain_warp_type = FastNoiseLite.DOMAIN_WARP_SIMPLEX
	n_crag.domain_warp_amplitude = 90.0
	n_crag.domain_warp_frequency = 0.004

	# Which stretches of ridge rise into summits and which sag into cols.
	n_massif.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n_massif.seed = 13
	n_massif.frequency = 0.0007
	n_massif.fractal_octaves = 2

	n_peaks.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n_peaks.seed = 77
	n_peaks.frequency = 0.00032
	n_peaks.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	n_peaks.fractal_octaves = 6
	_build_table()
	if park:
		_layout_park()
		_bin_features()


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
	# Linear joins change slope abruptly at every metre, creating tiny
	# artificial takeoffs on an otherwise smooth convex run.
	return cubic_interpolate(base_tab[i], base_tab[i + 1], base_tab[maxi(i - 1, 0)],
			base_tab[mini(i + 2, base_tab.size() - 1)], f - float(i))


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
		var bin := int((z - Z_MIN) / FEATURE_BIN)
		if bin >= 0 and bin < _feature_bins.size():
			var d := x - center_x(z)
			for i in _feature_bins[bin]:
				var f := features[i]
				if z > f.z0 and z < f.z1:
					h += _feature(f, d, z)
	return h


func _bin_features() -> void:
	_feature_bins.resize(ceili((Z_MAX - Z_MIN) / FEATURE_BIN) + 1)
	for b in _feature_bins.size():
		_feature_bins[b] = PackedInt32Array()
	for i in features.size():
		var f := features[i]
		# Both height and normal use this broad phase. Include the lip stencil
		# even for features narrower than it or right at a bin boundary.
		var z0 := minf(float(f.z0), float(f.lip) - NORMAL_STEP)
		var z1 := maxf(float(f.z1), float(f.lip) + NORMAL_STEP)
		var b0 := maxi(int((z0 - Z_MIN) / FEATURE_BIN), 0)
		var b1 := mini(int((z1 - Z_MIN) / FEATURE_BIN), _feature_bins.size() - 1)
		for b in range(b0, b1 + 1):
			_feature_bins[b].append(i)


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


## Ribs sweep uphill as they recede. Reuse the knoll sample to bend both
## the face and the crest without adding high-frequency noise that forces
## distant tiles to their finest LOD. Ease out at both edges of the apron.
func _spur_height(z: float, d: float, edge: float, roll: float) -> float:
	var rise := 0.0
	for spur: Vector4 in (PARK_SPURS if park else RACE_SPURS):
		if d * spur.z <= 0.0:
			continue
		var crest := absf(spur.z) + 11.0 * roll
		var along := absf(z - spur.x + 0.35 * (edge - crest) + 17.0 * roll)
		if along >= spur.y:
			continue
		var face := smoothstep(SPUR_START, crest, edge) * (1.0 - smoothstep(crest, SPUR_END, edge))
		rise += spur.w * face * (1.0 - smoothstep(0.0, spur.y, along))
	return rise * (1.0 + 0.12 * roll)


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
	var mtn := smoothstep(650.0, 2500.0, e)
	var ridge := 0.0
	if mtn > 0.0 or z > 3400.0:
		var fold := n_ridge.get_noise_2d(x, z) * 1.25
		ridge = clampf((1.0 - sqrt(fold * fold + 0.05)) / (1.0 - sqrt(0.05)), 0.0, 1.0)
		# Crests over broad valleys; summits where the massif rises.
		var massif := n_massif.get_noise_2d(x, z) * 0.5 + 0.5
		h += mtn * (430.0 + 1100.0 * pow(ridge, 1.25) * (0.45 + 0.8 * massif))
	if e > 350.0:
		h += n_crag.get_noise_2d(x, z) * 60.0 * smoothstep(350.0, 1400.0, e)
	var roll := 1.4
	if park:
		# The park is shaped flat, so the kickers keep their designed angles.
		roll = lerpf(0.3, 1.4, smoothstep(3.0, 30.0, e))
	var knolls := n_roll.get_noise_2d(x, z)
	h += knolls * (roll + minf(e * 0.035, 9.0))
	if a > SPUR_START and a < SPUR_END:
		h += _spur_height(z, d, a, knolls)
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
	var idx := rails.size()
	rails.append({"feature": idx, "next": idx + 1, "a": a, "b": k, "half_w": 0.045, "kind": "rail", "name": "kink"})
	rails.append({"feature": idx, "prev": idx, "a": k, "b": b, "half_w": 0.045, "kind": "rail", "name": "kink"})


func _layout_park() -> void:
	_add_kicker(90.0, 0.0, "S")
	_add_rail("box", 165.0, 9.0, -11.0, 0.45, 0.45, "flat box")
	_add_rail("rail", 168.0, 10.0, 11.0, 0.8, 0.8, "flat rail")
	_add_kicker(250.0, 0.0, "M")
	_add_rail("rail", 335.0, 12.0, -10.0, 1.1, 0.55, "down rail")
	var long_box := rails.size()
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
	_add_transfer_rail(long_box)


## One optional rail staggered downhill/right of the long box. Append it
## without an on-ramp so the old snowfield and feature indices are unchanged.
func _add_transfer_rail(box: int) -> void:
	var r := rails[box]
	var start: Vector3 = r.a
	var end: Vector3 = r.b
	var axis := Vector3(end.x - start.x, 0.0, end.z - start.z).normalized()
	var a := end + axis * 1.5 + axis.cross(Vector3.UP) * 2.2
	var b := a + axis * 8.5
	a.y = raw_height(a.x, a.z) + 0.64
	b.y = raw_height(b.x, b.z) + 0.52
	r["transfer_to"] = rails.size()
	rails.append({"a": a, "b": b, "half_w": 0.045, "kind": "rail",
		"name": "transfer rail", "transfer_from": box})


func normal(x: float, z: float) -> Vector3:
	var e := NORMAL_STEP
	var hl := height(x - e, z)
	var hr := height(x + e, z)
	var back := e
	var front := e
	# Never average the approach and deck across a sharp takeoff lip.
	if park:
		var bin := int((z - Z_MIN) / FEATURE_BIN)
		if bin >= 0 and bin < _feature_bins.size():
			for i in _feature_bins[bin]:
				var f := features[i]
				var dz := float(f.lip) - z
				if absf(dz) < e and absf(x - center_x(z) - float(f.d)) < float(f.w) * 0.5 + float(f.fall):
					if dz >= 0.0:
						front = dz
					else:
						back = -dz
	var hd := height(x, z - back)
	var hu := height(x, z + front)
	return Vector3((hl - hr) / (2.0 * e), 1.0, (hd - hu) / (front + back)).normalized()


func point(x: float, z: float) -> Vector3:
	return Vector3(x, height(x, z), z)


## Point on the course at lateral offset d (metres from the centre line).
func course_point(z: float, d: float = 0.0) -> Vector3:
	var x := center_x(z) + d
	return Vector3(x, height(x, z), z)


# ------------------------------------------------------------------- mesh --

func _lateral_offset(t: float) -> float:
	var at := absf(t)
	return signf(t) * (LAT_A * at + (LAT_EXTENT - LAT_A) * pow(at, LAT_POW))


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
	if park:
		for f in features:
			_pin_row(f.lip)
			if f.kind == "kicker":
				_pin_row(f.lip + f.t)
				_pin_row(f.lip + f.t + KNUCKLE)
	else:
		for lip in KICKERS:
			_pin_row(lip)


func _pin_row(z: float) -> void:
	var i := _rows.bsearch(z)
	if absf(_rows[i - 1] - z) < 0.25:
		_rows[i - 1] = z
	elif absf(_rows[i] - z) < 0.25:
		_rows[i] = z
	else:
		_rows.insert(i, z)


func _gen_chunk(ci: int) -> void:
	var r0 := (ci / BANDS) * ROWS_PER_CHUNK
	var r1 := mini(r0 + ROWS_PER_CHUNK, _rows.size() - 1)
	var nr := r1 - r0 + 1
	var col0 := (ci % BANDS) * COLS_PER_CHUNK
	var nc := COLS_PER_CHUNK + 1
	# Sample one row/column beyond each tile for identical seam normals.
	var stride := nc + 2
	var grid := PackedVector3Array()
	grid.resize((nr + 2) * stride)
	var hws := PackedFloat32Array()
	hws.resize(nr + 2)
	for rr in nr + 2:
		var r := clampi(r0 - 1 + rr, 0, _rows.size() - 1)
		var z := _rows[r]
		var c := center_x(z)
		hws[rr] = half_width(z)
		for i in stride:
			var x := c + _cols[clampi(col0 + i - 1, 0, LAT_COLS)]
			grid[rr * stride + i] = Vector3(x, height(x, z), z)

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	verts.resize(nr * nc)
	norms.resize(nr * nc)
	uvs.resize(nr * nc)
	var lo := Vector3.INF
	var hi := -Vector3.INF
	for rr in range(1, nr + 1):
		for i in nc:
			var sample := rr * stride + i + 1
			var dxv := grid[sample + 1] - grid[sample - 1]
			var dzv := grid[sample + stride] - grid[sample - stride]
			var o := (rr - 1) * nc + i
			verts[o] = grid[sample]
			norms[o] = dzv.cross(dxv).normalized()
			uvs[o] = Vector2(_cols[col0 + i], hws[rr])
			lo = lo.min(grid[sample])
			hi = hi.max(grid[sample])

	# Coarser copies of the tile share its border samples. Each is scored by
	# its worst height error against the full grid.
	var row_len := (_rows[r1] - _rows[r0]) / float(nr - 1)
	var col_len := (_cols[col0 + nc - 1] - _cols[col0]) / float(nc - 1)
	var lines := [[_lod_lines(nr, 1), _lod_lines(nc, 1)]]
	var steps := [Vector2i(1, 1)]
	var errors := [0.0]
	for k in range(1, LOD_STRIDES.size()):
		var s: int = LOD_STRIDES[k]
		var sc := 1
		while sc * 2 <= mini(s, 8) and sc * 2 * col_len <= s * row_len * 1.5:
			sc *= 2
		lines.append([_lod_lines(nr, s), _lod_lines(nc, sc)])
		steps.append(Vector2i(s, sc))
		errors.append(_lod_error(verts, nc, lines[k][0], lines[k][1]))
	# The cameras stay near the piste, so a tile far out on the mountainside is
	# never seen up close. Skip detail it cannot show: finer than its error
	# allows at that range, or rows far denser than even its closest columns.
	var inner := 0.0
	if _cols[col0] * _cols[col0 + nc - 1] > 0.0:
		inner = minf(absf(_cols[col0]), absf(_cols[col0 + nc - 1]))
	var nearest := maxf(inner - _max_of(hws) - CAMERA_REACH, 0.0)
	var col_min := INF
	for i in nc - 1:
		col_min = minf(col_min, _cols[col0 + i + 1] - _cols[col0 + i])
	var base := 0
	for k in range(LOD_STRIDES.size() - 1, 0, -1):
		var fine_enough := maxf(float(LOD_MIN_DIST[k]), float(errors[k]) / LOD_ANGLE_ERROR) <= nearest
		var isotropic := nearest > 150.0 and float(LOD_STRIDES[k]) * row_len <= 0.5 * col_min
		if fine_enough or isotropic:
			base = k
			break
	# A skirt deeper than the coarsest error hides every crack along a seam,
	# whichever detail level the neighbouring tile is showing.
	var skirt: float = errors.max() + 0.15
	var lods := []
	for k in LOD_STRIDES.size():
		if k < base:
			lods.append([])
			continue
		# Coarse levels shade with normals taken at their own vertex spacing;
		# full-grid normals would carry metre-scale bumps they cannot show.
		var ln := norms if k == 0 else _lod_normals(verts, r0, col0, nr, nc, lines[k][0], lines[k][1], steps[k])
		lods.append(_lod_arrays(verts, ln, uvs, nc, lines[k][0], lines[k][1], skirt))
	lo.y -= skirt
	_mutex.lock()
	_results[ci] = {"lods": lods, "errors": errors, "base": base, "bounds": AABB(lo, hi - lo)}
	_mutex.unlock()


func _max_of(values: PackedFloat32Array) -> float:
	var m := 0.0
	for v in values:
		m = maxf(m, v)
	return m


## Normals for a coarse level from global grid samples at its own stride.
## Neighbouring tiles at the same level read the same samples, so seams match.
func _lod_normals(verts: PackedVector3Array, r0: int, col0: int, nr: int, nc: int,
		rows: PackedInt32Array, cols: PackedInt32Array, step: Vector2i) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(nr * nc)
	for r in rows:
		for c in cols:
			var gr := r0 + r
			var gc := col0 + c
			var dz := _grid_point(gr + step.x, gc, r0, col0, nr, nc, verts) - _grid_point(gr - step.x, gc, r0, col0, nr, nc, verts)
			var dx := _grid_point(gr, gc + step.y, r0, col0, nr, nc, verts) - _grid_point(gr, gc - step.y, r0, col0, nr, nc, verts)
			out[r * nc + c] = dz.cross(dx).normalized()
	return out


func _grid_point(gr: int, gc: int, r0: int, col0: int, nr: int, nc: int, verts: PackedVector3Array) -> Vector3:
	gr = clampi(gr, 0, _rows.size() - 1)
	gc = clampi(gc, 0, LAT_COLS)
	var lr := gr - r0
	var lc := gc - col0
	if lr >= 0 and lr < nr and lc >= 0 and lc < nc:
		return verts[lr * nc + lc]
	var z := _rows[gr]
	var x := center_x(z) + _cols[gc]
	return Vector3(x, height(x, z), z)


## Grid lines kept at a stride, always including both tile edges.
func _lod_lines(n: int, s: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in range(0, n, s):
		out.append(i)
	if out[out.size() - 1] != n - 1:
		out.append(n - 1)
	return out


## Largest vertical gap between the full grid and a coarser triangulation.
func _lod_error(verts: PackedVector3Array, nc: int, rows: PackedInt32Array, cols: PackedInt32Array) -> float:
	var worst := 0.0
	for a in rows.size() - 1:
		var r0 := rows[a]
		var r1 := rows[a + 1]
		for b in cols.size() - 1:
			var c0 := cols[b]
			var c1 := cols[b + 1]
			var p00 := verts[r0 * nc + c0]
			var p01 := verts[r0 * nc + c1]
			var p10 := verts[r1 * nc + c0]
			var p11 := verts[r1 * nc + c1]
			# Same diagonal as the index buffer: (r0, c1) to (r1, c0).
			var n1 := (p01 - p00).cross(p10 - p00)
			var n2 := (p11 - p01).cross(p10 - p01)
			for r in range(r0, r1 + 1):
				var v := float(r - r0) / float(r1 - r0)
				for c in range(c0, c1 + 1):
					var u := float(c - c0) / float(c1 - c0)
					var p := verts[r * nc + c]
					var o := p00 if u + v <= 1.0 else p01
					var n := n1 if u + v <= 1.0 else n2
					var h := o.y - (n.x * (p.x - o.x) + n.z * (p.z - o.z)) / n.y
					worst = maxf(worst, absf(p.y - h))
	return worst


func _lod_arrays(verts: PackedVector3Array, norms: PackedVector3Array, uvs: PackedVector2Array, nc: int,
		rows: PackedInt32Array, cols: PackedInt32Array, skirt: float) -> Array:
	var w := cols.size()
	var h := rows.size()
	var lv := PackedVector3Array()
	var ln := PackedVector3Array()
	var lu := PackedVector2Array()
	for r in rows:
		for c in cols:
			lv.append(verts[r * nc + c])
			ln.append(norms[r * nc + c])
			lu.append(uvs[r * nc + c])
	# Perimeter loop, then a curtain hanging below it (visible from both sides).
	var ring := PackedInt32Array()
	for i in w:
		ring.append(i)
	for r in range(1, h):
		ring.append(r * w + w - 1)
	for i in range(w - 2, -1, -1):
		ring.append((h - 1) * w + i)
	for r in range(h - 2, 0, -1):
		ring.append(r * w)
	var n := ring.size()
	var idx := PackedInt32Array()
	idx.resize((h - 1) * (w - 1) * 6 + n * 12)
	var k := 0
	for r in h - 1:
		for i in w - 1:
			var a := r * w + i
			idx[k] = a; idx[k + 1] = a + 1; idx[k + 2] = a + w
			idx[k + 3] = a + 1; idx[k + 4] = a + w + 1; idx[k + 5] = a + w
			k += 6
	var base := lv.size()
	for i in ring:
		lv.append(lv[i] - Vector3(0.0, skirt, 0.0))
		ln.append(ln[i])
		lu.append(lu[i])
	for j in n:
		var t0 := ring[j]
		var t1 := ring[(j + 1) % n]
		var b0 := base + j
		var b1 := base + (j + 1) % n
		idx[k] = t0; idx[k + 1] = t1; idx[k + 2] = b0
		idx[k + 3] = t1; idx[k + 4] = b1; idx[k + 5] = b0
		idx[k + 6] = t0; idx[k + 7] = b0; idx[k + 8] = t1
		idx[k + 9] = t1; idx[k + 10] = b0; idx[k + 11] = b1
		k += 12
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = lv
	arrays[Mesh.ARRAY_NORMAL] = ln
	arrays[Mesh.ARRAY_TEX_UV] = lu
	arrays[Mesh.ARRAY_INDEX] = idx
	return arrays


func _gen_worker(i: int) -> void:
	var w := _workers[i]
	for ci in range(i, _chunk_count, _workers.size()):
		w._gen_chunk(ci)


func build_terrain(parent: Node3D, material: Material) -> void:
	_build_grid()
	var nchunks := ceili(float(_rows.size() - 1) / ROWS_PER_CHUNK) * BANDS
	# Each worker builds with a private copy of the terrain, so no hot data
	# is shared. Object calls (every noise sample) still take a global lock,
	# so beyond about six threads the build gets slower, not faster.
	_workers.clear()
	for i in clampi(OS.get_processor_count(), 1, 6):
		var w := Terrain.new(park)
		w._rows = _rows.duplicate()
		w._cols = _cols.duplicate()
		_workers.append(w)
	_chunk_count = nchunks
	var gid := WorkerThreadPool.add_group_task(_gen_worker, _workers.size(), -1, true, "terrain")
	WorkerThreadPool.wait_for_group_task_completion(gid)
	for w: Terrain in _workers:
		_results.merge(w._results)
	_workers.clear()
	for ci in nchunks:
		var res: Dictionary = _results[ci]
		var errors: Array = res.errors
		var bounds: AABB = res.bounds
		var radius := bounds.size.length() * 0.5
		# Nearest-point distance at which each level may take over. Godot
		# measures visibility ranges to the tile centre, so add its radius.
		var base: int = res.base
		var starts := {base: 0.0}
		var last := base
		for k in range(base + 1, errors.size()):
			var d := maxf(maxf(float(LOD_MIN_DIST[k]), float(errors[k]) / LOD_ANGLE_ERROR), float(starts[last]))
			if d > LOD_FAR:
				break
			starts[k] = d
			last = k
		for k in range(base, last + 1):
			var begin := 0.0 if k == base else float(starts[k]) + radius
			var end := 0.0 if k == last else float(starts[k + 1]) + radius
			if end > 0.0 and end <= begin:
				continue
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, res.lods[k])
			mesh.surface_set_material(0, material)
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			# A coarse grid can miss the crest. Use one full-grid bounding box
			# (including the skirt) so all LODs measure from the same centre
			# and never leave a gap or double-draw during a handoff.
			mi.custom_aabb = bounds
			mi.name = "TerrainChunk%d_LOD%d" % [ci, k]
			mi.visibility_range_begin = begin
			mi.visibility_range_end = end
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
