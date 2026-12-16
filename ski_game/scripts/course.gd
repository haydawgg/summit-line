class_name Course
extends Node3D
## Race furniture: giant-slalom gates, safety nets, start/finish arches,
## kicker dye lines and finish-area flags.

const GATE_HALF := 3.2
# Dye lines paint the snow (render layer 1) only, never the rider passing over.
const SNOW_LAYERS := 1
const RED := Color(0.88, 0.08, 0.06)
const BLUE := Color(0.05, 0.22, 0.88)

var terrain: Terrain
var gates: Array[Dictionary] = []
var _flag_shader: Shader
var _pole_red: StandardMaterial3D
var _pole_blue: StandardMaterial3D
var _sign_font: SystemFont


func build(t: Terrain) -> void:
	terrain = t
	_flag_shader = load("res://shaders/flag.gdshader")
	_pole_red = _mat(Color(0.85, 0.08, 0.06), 0.4)
	_pole_blue = _mat(Color(0.06, 0.22, 0.85), 0.4)
	_build_nets()
	_build_start_hut()
	if terrain.park:
		_build_arch(-17.0, "TERRAIN PARK", Color(0.1, 0.12, 0.2))
		_build_arch(Terrain.PARK_END, "PARK END", Color(0.82, 0.07, 0.05))
		_build_park()
		_build_finish_flags(Terrain.PARK_END)
	else:
		_build_gates()
		_build_arch(-17.0, "START", Color(0.08, 0.1, 0.16))
		_build_arch(Terrain.COURSE_LEN, "FINISH", Color(0.82, 0.07, 0.05))
		_build_kicker_marks()
		_build_finish_flags(Terrain.COURSE_LEN)


func _mat(c: Color, rough: float, metal := 0.0) -> StandardMaterial3D:
	var mt := StandardMaterial3D.new()
	mt.albedo_color = c
	mt.roughness = rough
	mt.metallic = metal
	return mt


## One draw call for many copies of a mesh. Colours go to INSTANCE_CUSTOM
## (linear), for materials that read them.
func _batch(mesh: Mesh, mat: Material, xforms: Array[Transform3D], colors: Array[Color] = []) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = not colors.is_empty()
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		if mm.use_custom_data:
			mm.set_instance_custom_data(i, colors[i].srgb_to_linear())
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	add_child(mmi)


func _flag_mat(flutter: float) -> ShaderMaterial:
	var fm := ShaderMaterial.new()
	fm.shader = _flag_shader
	fm.set_shader_parameter("instance_color", true)
	fm.set_shader_parameter("flutter", flutter)
	return fm


func _frame(z: float) -> Basis:
	var dir := terrain.course_dir(z)
	return Basis(Vector3.UP.cross(dir).normalized(), Vector3.UP, dir)


# ------------------------------------------------------------------ gates --

func _build_gates() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	var z := 75.0
	var side := 1.0
	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.022
	pole_mesh.bottom_radius = 0.022
	pole_mesh.height = 1.9
	pole_mesh.radial_segments = 8
	var panel := QuadMesh.new()
	panel.size = Vector2(1.0, 0.75)
	panel.subdivide_width = 10
	panel.subdivide_depth = 4
	var poles := {true: [] as Array[Transform3D], false: [] as Array[Transform3D]}
	var panels: Array[Transform3D] = []
	var colors: Array[Color] = []
	var gate_ends := _edge_mask(1, 22)
	while z < Terrain.COURSE_LEN - 70.0:
		var near_kicker := false
		for k in Terrain.KICKERS:
			if z > float(k) - 50.0 and z < float(k) + 60.0:
				near_kicker = true
		if not near_kicker:
			var hw := terrain.half_width(z)
			var d := clampf(side * rng.randf_range(5.0, 9.5), -hw + 6.0, hw - 6.0)
			var red := gates.size() % 2 == 0
			_make_gate(z, d, red, poles[red], panels, colors)
			var center := terrain.course_point(z, d)
			# Paint just the two ends of the actual timing line inside the poles.
			_paint(gate_ends, RED if red else BLUE, Transform3D(_frame(z), center), GATE_HALF * 2.0, 1.05)
			gates.append({"z": z, "d": d, "red": red, "center": center, "forward": terrain.course_dir(z)})
			side = -side
		z += rng.randf_range(46.0, 60.0)
	_batch(pole_mesh, _pole_red, poles[true])
	_batch(pole_mesh, _pole_blue, poles[false])
	_batch(panel, _flag_mat(1.0), panels, colors)


func _make_gate(z: float, d: float, red: bool, poles: Array[Transform3D], panels: Array[Transform3D],
		colors: Array[Color]) -> void:
	var b := _frame(z)
	var lat := b.x
	var center := terrain.course_point(z, d)
	for s: float in [-1.0, 1.0]:
		var p_in := center + lat * (s * GATE_HALF)
		var p_out := center + lat * (s * (GATE_HALF + 1.0))
		p_in.y = terrain.height(p_in.x, p_in.z)
		p_out.y = terrain.height(p_out.x, p_out.z)
		for p: Vector3 in [p_in, p_out]:
			poles.append(Transform3D(Basis(), p + Vector3.UP * 0.9))
		var mid := (p_in + p_out) * 0.5
		panels.append(Transform3D(b, mid + Vector3.UP * 1.2))
		colors.append(RED if red else BLUE)


# ------------------------------------------------------------------- nets --

func _build_nets() -> void:
	var net_mat := ShaderMaterial.new()
	net_mat.shader = load("res://shaders/net.gdshader")
	var pole_mat := _mat(Color(0.12, 0.12, 0.13), 0.5)
	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.03
	pole_mesh.bottom_radius = 0.03
	pole_mesh.height = 1.5
	pole_mesh.radial_segments = 6
	var pole_xforms: Array[Transform3D] = []
	var net_h := 1.3
	for side: float in [-1.0, 1.0]:
		var z := -45.0
		var zend := Terrain.COURSE_LEN + 150.0
		var verts := PackedVector3Array()
		var uvs := PackedVector2Array()
		var norms := PackedVector3Array()
		var along := 0.0
		var prev := Vector3.ZERO
		var k := 0
		while z <= zend:
			var p := terrain.course_point(z, side * (terrain.half_width(z) + 2.0))
			if k > 0:
				along += prev.distance_to(p)
			var nrm := Vector3(1.0, 0.0, -terrain.center_slope(z)).normalized() * -side
			verts.append(p + Vector3(0, -0.1, 0))
			verts.append(p + Vector3(0, net_h, 0))
			uvs.append(Vector2(along, -0.1))
			uvs.append(Vector2(along, net_h))
			norms.append(nrm)
			norms.append(nrm)
			if k % 3 == 0:
				pole_xforms.append(Transform3D(Basis(), p + Vector3.UP * 0.7))
			prev = p
			k += 1
			z += 2.0
		var idx := PackedInt32Array()
		for i in k - 1:
			var a := i * 2
			idx.append_array(PackedInt32Array([a, a + 1, a + 2, a + 1, a + 3, a + 2]))
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts
		arr[Mesh.ARRAY_NORMAL] = norms
		arr[Mesh.ARRAY_TEX_UV] = uvs
		arr[Mesh.ARRAY_INDEX] = idx
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = net_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = pole_mesh
	mm.instance_count = pole_xforms.size()
	for i in pole_xforms.size():
		mm.set_instance_transform(i, pole_xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = pole_mat
	add_child(mmi)


# ---------------------------------------------------------------- arches --

func _label(text: String, size: int, col: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = 0.01
	l.modulate = col
	l.outline_size = 0
	l.double_sided = false
	if _sign_font == null:
		_sign_font = SystemFont.new()
		_sign_font.font_names = PackedStringArray(["Segoe UI Black", "Segoe UI", "Arial Black", "Arial", "DejaVu Sans"])
		_sign_font.font_weight = 900
	l.font = _sign_font
	return l


func _build_arch(z: float, text: String, col: Color) -> void:
	var hw := terrain.half_width(z) + 2.6
	var b := _frame(z)
	var c := terrain.course_point(z, 0.0)
	var root := Node3D.new()
	root.transform = Transform3D(b, c)
	add_child(root)
	var pillar_mat := _mat(Color(0.92, 0.93, 0.95), 0.4)
	var banner_mat := _mat(col, 0.5)
	for s: float in [-1.0, 1.0]:
		var px := float(s) * hw
		var ground := terrain.height(c.x + b.x.x * px, c.z + b.x.z * px) - c.y
		var pm := BoxMesh.new()
		pm.size = Vector3(0.7, 6.5 - ground + 1.0, 0.7)
		var pmi := MeshInstance3D.new()
		pmi.mesh = pm
		pmi.material_override = pillar_mat
		pmi.position = Vector3(px, ground + (6.5 - ground + 1.0) * 0.5 - 1.0, 0)
		root.add_child(pmi)
	var bm := BoxMesh.new()
	bm.size = Vector3(hw * 2.0 + 0.7, 1.7, 0.5)
	var bmi := MeshInstance3D.new()
	bmi.mesh = bm
	bmi.material_override = banner_mat
	bmi.position = Vector3(0, 6.5, 0)
	root.add_child(bmi)
	for facing: float in [-1.0, 1.0]:
		var l := _label(text, 150 if text.length() < 8 else 110, Color(1, 1, 1))
		l.position = Vector3(0, 6.5, 0.27 * facing)
		if facing < 0.0:
			l.rotation = Vector3(0, PI, 0)
		root.add_child(l)
	# timing beam line on the snow
	var line := Decal.new()
	line.cull_mask = SNOW_LAYERS
	line.size = Vector3(hw * 2.0, 4.0, 0.35)
	line.texture_albedo = _solid_tex(Color(0.85, 0.08, 0.05, 0.9) if text == "FINISH" else Color(0.1, 0.3, 0.9, 0.85))
	line.position = Vector3(0, 1.0, 0)
	root.add_child(line)


func _solid_tex(c: Color) -> ImageTexture:
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(c)
	return ImageTexture.create_from_image(img)


func _build_start_hut() -> void:
	var z := -48.0
	var c := terrain.course_point(z, 0.0)
	var root := Node3D.new()
	root.transform = Transform3D(_frame(z), c)
	add_child(root)
	var wood := _mat(Color(0.36, 0.22, 0.13), 0.8)
	var roof_m := _mat(Color(0.2, 0.21, 0.23), 0.6)
	var glass := _mat(Color(0.1, 0.14, 0.2), 0.05, 0.6)
	var hut := BoxMesh.new()
	hut.size = Vector3(9.0, 3.4, 4.0)
	var hmi := MeshInstance3D.new()
	hmi.mesh = hut
	hmi.material_override = wood
	hmi.position = Vector3(0, 1.3, -2.0)
	root.add_child(hmi)
	var roof := PrismMesh.new()
	roof.size = Vector3(9.8, 1.4, 4.8)
	var rmi := MeshInstance3D.new()
	rmi.mesh = roof
	rmi.material_override = roof_m
	rmi.position = Vector3(0, 3.7, -2.0)
	root.add_child(rmi)
	var win := BoxMesh.new()
	win.size = Vector3(6.0, 1.0, 0.05)
	var wmi := MeshInstance3D.new()
	wmi.mesh = win
	wmi.material_override = glass
	wmi.position = Vector3(0, 2.0, 0.01)
	root.add_child(wmi)


func _build_kicker_marks() -> void:
	var tex := _solid_tex(Color(0.1, 0.32, 0.95, 0.85))
	for k in Terrain.KICKERS:
		var z := float(k)
		for off in [0.0, -Terrain.KICK_LEN]:
			var p := terrain.course_point(z + off - 0.3, 0.0)
			var dcl := Decal.new()
			dcl.cull_mask = SNOW_LAYERS
			dcl.size = Vector3(13.0, 5.0, 0.3)
			dcl.texture_albedo = tex
			dcl.transform = Transform3D(_frame(z), p + Vector3.UP * 1.0)
			add_child(dcl)


func _build_finish_flags(end_z: float) -> void:
	var cols := [Color(0.9, 0.1, 0.07), Color(0.06, 0.25, 0.9), Color(0.98, 0.75, 0.05), Color(0.1, 0.65, 0.3)]
	var pole_mat := _mat(Color(0.85, 0.86, 0.88), 0.3, 0.8)
	var pole := CylinderMesh.new()
	pole.top_radius = 0.05
	pole.bottom_radius = 0.06
	pole.height = 7.0
	var banner := QuadMesh.new()
	banner.size = Vector2(1.1, 3.2)
	banner.subdivide_width = 6
	banner.subdivide_depth = 8
	var poles: Array[Transform3D] = []
	var banners: Array[Transform3D] = []
	var colors: Array[Color] = []
	var i := 0
	for zz in range(int(end_z) - 140, int(end_z) + 120, 22):
		for s: float in [-1.0, 1.0]:
			var z := float(zz)
			var p := terrain.course_point(z, s * (terrain.half_width(z) + 4.5))
			poles.append(Transform3D(Basis(), p + Vector3.UP * 3.3))
			banners.append(Transform3D(_frame(z) * Basis(Vector3.UP, PI * 0.5), p + Vector3.UP * 5.0 + _frame(z).z * 0.6))
			colors.append(cols[i % cols.size()])
			i += 1
	_batch(pole, pole_mat, poles)
	_batch(banner, _flag_mat(2.5), banners, colors)


# -------------------------------------------------------------- wayfinding --

# A single projector per feature, not a decal for every dash. The centre
# stays clear for the skier, tracks and shadows. Reuse each mask downhill.
func _edge_mask(pairs: int, stroke: int) -> ImageTexture:
	var image := Image.create(128, 96, false, Image.FORMAT_RGBA8)
	image.fill(Color(1, 1, 1, 0))
	var step := 96 / pairs
	for i in pairs:
		for x: int in [0, 128 - stroke]:
			image.fill_rect(Rect2i(x, i * step + step / 4, stroke, step / 2), Color.WHITE)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


func _paint(mask: Texture2D, color: Color, frame: Transform3D, width: float, length: float) -> void:
	var dye := Decal.new()
	dye.cull_mask = SNOW_LAYERS
	dye.size = Vector3(width, 3.0, length)
	dye.texture_albedo = mask
	dye.modulate = Color(color, 0.85)
	dye.transform = frame
	dye.distance_fade_enabled = true
	dye.distance_fade_begin = 95.0
	dye.distance_fade_length = 25.0
	add_child(dye)


# Tilt the projector down the pitch, including steep landing faces.
func _corridor(mask: Texture2D, color: Color, a: Vector3, b: Vector3, width: float) -> void:
	var along := a.direction_to(b)
	var across := Vector3.UP.cross(along).normalized()
	var slope := Basis(across, along.cross(across), along)
	_paint(mask, color, Transform3D(slope, (a + b) * 0.5), width, a.distance_to(b))


# Face uphill and keep the boards outside a fork so the gap between lines
# stays open. The headline identifies the feature; the second line tells
# you what to prepare for. Neither reading depends on colour.
func _approach_board(z: float, d: float, clearance: float, title: String, detail: String,
		accent: Color) -> Transform3D:
	var side := -1.0 if d < -0.1 else 1.0
	var ground := terrain.course_point(z, d + side * clearance)
	var frame := Transform3D(_frame(z) * Basis(Vector3.UP, PI), ground + Vector3.UP * 1.55)
	var heading := _label(title, 76, accent)
	var caption := _label(detail, 40, Color.WHITE)
	for label: Label3D in [heading, caption]:
		# The system fallback font may be wider than the preferred face.
		var width := label.font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.font_size).x
		label.pixel_size = minf(label.pixel_size, 2.06 / maxf(width, 1.0))
		label.transform = frame.translated_local(Vector3(0, 0.21 if label == heading else -0.39, 0.055))
		label.visibility_range_end = 115.0
		add_child(label)
	return frame


# ------------------------------------------------------------------- park --

func _build_park() -> void:
	var line := _solid_tex(Color.WHITE)
	var landing := _edge_mask(3, 5)
	var box_entry := _edge_mask(2, 12)
	var rail_entry := _edge_mask(3, 12)
	var boards: Array[Transform3D] = []
	for f in terrain.features:
		if f.kind != "kicker":
			continue
		var lip: float = f.lip
		var d: float = f.d
		var w: float = f.w
		var deck_end := lip + float(f.t)
		# The takeoff and deck edges are constant-z cuts in the height field,
		# not perpendicular to the winding course centreline.
		for z: float in [lip, deck_end]:
			_paint(line, BLUE, Transform3D(Basis.IDENTITY, terrain.course_point(z, d)), w, 0.3)
		# Frame only the pitched landing, not the table, knuckle or runout.
		var start := deck_end + Terrain.KNUCKLE
		_corridor(landing, BLUE, terrain.course_point(start, d),
				terrain.course_point(start + float(f.lin), d), w * 0.94)
		boards.append(_approach_board(lip - 16.0, d, w * 0.5 + 2.0,
				String(f.size), "%d m DECK" % int(f.t), Color(1.0, 0.82, 0.2)))

	for r in terrain.rails:
		if r.has("prev"):
			continue  # The second half of a kink has no separate mount.
		var a: Vector3 = r.a
		var b: Vector3 = r.b
		var box: bool = r.kind == "box"
		var title := "BOX" if box else ("KINK" if r.has("next") else "RAIL")
		var accent := Color(0.24, 1.0, 0.8) if box else Color(1.0, 0.52, 0.2)
		boards.append(_approach_board(a.z - 16.0, a.x - terrain.center_x(a.z), 3.6,
				title, "RIDE ON" if box else "OLLIE", accent))
		# Extend the actual top line uphill: a clean approach should be
		# parallel to the first rail segment, not the bend in the piste.
		var axis := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
		var start := a - axis * 15.0
		var end := a - axis * 1.0
		_corridor(box_entry if box else rail_entry,
				Color(0.02, 0.55, 0.48) if box else Color(0.96, 0.32, 0.05),
				terrain.point(start.x, start.z), terrain.point(end.x, end.z), 2.2)

	var board_mesh := BoxMesh.new()
	board_mesh.size = Vector3(2.3, 1.46, 0.08)
	var posts: Array[Transform3D] = []
	for frame in boards:
		posts.append(frame.translated_local(Vector3.DOWN * 1.2))
	var pole := CylinderMesh.new()
	pole.top_radius = 0.045
	pole.bottom_radius = 0.045
	pole.height = 1.3
	pole.radial_segments = 8
	var sign_mat := _mat(Color(0.055, 0.085, 0.15), 0.65)
	_batch(board_mesh, sign_mat, boards)
	_batch(pole, sign_mat, posts)
	_build_rails()


func _build_rails() -> void:
	var metal := _mat(Color(0.78, 0.8, 0.84), 0.22, 1.0)
	var post_mat := _mat(Color(0.12, 0.12, 0.14), 0.5, 0.3)
	var box_cols := [Color(0.98, 0.75, 0.05), Color(0.05, 0.6, 0.95), Color(0.9, 0.15, 0.4)]
	var bi := 0
	for r in terrain.rails:
		var a: Vector3 = r.a
		var b: Vector3 = r.b
		var d := b - a
		var length := d.length()
		var dir := d / length
		var x := Vector3.UP.cross(dir).normalized()
		var y := dir.cross(x)
		var basis := Basis(x, y, dir)
		var mid := (a + b) * 0.5
		if r.kind == "box":
			var side_mat := _mat(box_cols[bi % box_cols.size()], 0.45)
			bi += 1
			var top := MeshInstance3D.new()
			var tm := BoxMesh.new()
			tm.size = Vector3(float(r.half_w) * 2.0, 0.04, length)
			top.mesh = tm
			top.material_override = metal
			top.transform = Transform3D(basis, mid - y * 0.02)
			add_child(top)
			# one block along the slope, buried in the snow beneath
			var ground_a := terrain.raw_height(a.x, a.z)
			var ground_b := terrain.raw_height(b.x, b.z)
			var depth := maxf(a.y - ground_a, b.y - ground_b) + 0.4
			var blk := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(float(r.half_w) * 2.0 - 0.03, depth, length)
			blk.mesh = bm
			blk.material_override = side_mat
			blk.transform = Transform3D(basis, mid - y * (0.04 + depth * 0.5))
			add_child(blk)
		else:
			var tube := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.04
			cm.bottom_radius = 0.04
			cm.height = length
			cm.radial_segments = 12
			tube.mesh = cm
			tube.material_override = metal
			# cylinder axis is Y; point it along the rail, centre just below the top line
			tube.transform = Transform3D(Basis(x, dir, -y), mid - Vector3.UP * 0.04)
			add_child(tube)
			var posts := maxi(2, int(length / 3.0) + 1)
			for k in posts:
				var pt := a + d * (float(k) / (posts - 1)) * 0.94 + d * 0.03
				var ground := terrain.raw_height(pt.x, pt.z)
				var ph := pt.y - 0.08 - ground + 0.2
				var post := MeshInstance3D.new()
				var pmesh := CylinderMesh.new()
				pmesh.top_radius = 0.035
				pmesh.bottom_radius = 0.045
				pmesh.height = ph
				post.mesh = pmesh
				post.material_override = post_mat
				post.position = Vector3(pt.x, ground - 0.2 + ph * 0.5, pt.z)
				add_child(post)
