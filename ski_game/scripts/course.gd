class_name Course
extends Node3D
## Race furniture: giant-slalom gates, safety nets, start/finish arches,
## kicker dye lines and finish-area flags.

const GATE_HALF := 3.2
# Dye lines paint the snow (render layer 1) only, never the rider passing over.
const SNOW_LAYERS := 1
const FIRST_LINE_TEAL := Color("007a77")
const RED := Color(0.88, 0.08, 0.06)
const BLUE := Color(0.05, 0.22, 0.88)

var terrain: Terrain
var gates: Array[Dictionary] = []
## Seeds the gate rhythm and offsets. 2026 is the Classic course.
var gate_seed := 2026
var _flag_shader: Shader
var _pole_red: StandardMaterial3D
var _pole_blue: StandardMaterial3D
var _sign_font: SystemFont
var _first_line: Node3D
var _transfer_line: Node3D
var _first_line_boards: Array[Transform3D] = []
var _models := preload("res://scripts/course_models.gd").new()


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


func _flag_mat(panel: QuadMesh, flutter: float) -> ShaderMaterial:
	var fm := ShaderMaterial.new()
	fm.shader = _flag_shader
	fm.set_shader_parameter("instance_color", true)
	fm.set_shader_parameter("flutter", flutter)
	fm.set_shader_parameter("aspect", panel.size.y / panel.size.x)
	return fm


func _frame(z: float) -> Basis:
	var dir := terrain.course_dir(z)
	return Basis(Vector3.UP.cross(dir).normalized(), Vector3.UP, dir)


# ------------------------------------------------------------------ gates --

func _build_gates() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = gate_seed
	var z := 75.0
	var side := 1.0
	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.022
	pole_mesh.bottom_radius = 0.022
	pole_mesh.height = 1.9
	pole_mesh.radial_segments = 8
	pole_mesh.rings = 0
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
	_batch(panel, _flag_mat(panel, 1.0), panels, colors)
	var trim: Array[Transform3D] = []
	trim.append_array(poles[true])
	trim.append_array(poles[false])
	_batch(_models.gate_trim(), null, trim)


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
	var foot := Vector2.ZERO
	for i in 2:
		var p := c + b.x * (-hw if i == 0 else hw)
		foot[i] = terrain.height(p.x, p.z) - c.y
	var portal := MeshInstance3D.new()
	portal.mesh = _models.portal(hw, foot, col, z > 0)
	root.add_child(portal)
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
	var hut := MeshInstance3D.new()
	hut.mesh = _models.hut()
	root.add_child(hut)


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
	pole.radial_segments = 12
	pole.rings = 0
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
	_batch(banner, _flag_mat(banner, 2.5), banners, colors)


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


func _paint(mask: Texture2D, color: Color, frame: Transform3D, width: float, length: float,
		parent: Node = self) -> void:
	var dye := Decal.new()
	dye.cull_mask = SNOW_LAYERS
	dye.size = Vector3(width, 3.0, length)
	dye.texture_albedo = mask
	dye.modulate = Color(color, 0.85)
	dye.transform = frame
	dye.distance_fade_enabled = true
	dye.distance_fade_begin = 95.0
	dye.distance_fade_length = 25.0
	parent.add_child(dye)


# Tilt the projector down the pitch, including steep landing faces.
func _corridor(mask: Texture2D, color: Color, a: Vector3, b: Vector3, width: float,
		parent: Node = self) -> void:
	var along := a.direction_to(b)
	var across := Vector3.UP.cross(along).normalized()
	var slope := Basis(across, along.cross(across), along)
	_paint(mask, color, Transform3D(slope, (a + b) * 0.5), width, a.distance_to(b), parent)


# Face uphill and keep the boards outside a fork so the gap between lines
# stays open. The headline identifies the feature; the second line tells
# you what to prepare for. Neither reading depends on colour.
func _approach_board(z: float, d: float, clearance: float, title: String, detail: String,
		accent: Color, parent: Node = self) -> Transform3D:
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
		parent.add_child(label)
	return frame


# ------------------------------------------------------------------- park --

func _build_park() -> void:
	var line := _solid_tex(Color.WHITE)
	var landing := _edge_mask(3, 5)
	var box_entry := _edge_mask(2, 12)
	var rail_entry := _edge_mask(3, 12)
	var jump := Color(1.0, 0.82, 0.2)
	var ride_on := Color(0.24, 1.0, 0.8)
	var ollie := Color(1.0, 0.52, 0.2)
	var boards := {jump: [] as Array[Transform3D], ride_on: [] as Array[Transform3D],
			ollie: [] as Array[Transform3D]}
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
		boards[jump].append(_approach_board(lip - 16.0, d, w * 0.5 + 2.0,
				String(f.size), "%d m DECK" % int(f.t), jump))

	for r in terrain.rails:
		if r.has("prev") or r.has("transfer_from"):
			continue  # No independent approach for a kink tail or a transfer.
		var a: Vector3 = r.a
		var b: Vector3 = r.b
		var box: bool = r.kind == "box"
		var title := "BOX" if box else ("KINK" if r.has("next") else "RAIL")
		var accent := ride_on if box else ollie
		boards[accent].append(_approach_board(a.z - 16.0, a.x - terrain.center_x(a.z), 3.6,
				title, "RIDE ON" if box else "OLLIE", accent))
		# Extend the actual top line uphill: a clean approach should be
		# parallel to the first rail segment, not the bend in the piste.
		var axis := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
		var start := a - axis * 15.0
		var end := a - axis * 1.0
		_corridor(box_entry if box else rail_entry,
				Color(0.02, 0.55, 0.48) if box else Color(0.96, 0.32, 0.05),
				terrain.point(start.x, start.z), terrain.point(end.x, end.z), 2.2)

	# Retain the exact board frames, not a second copy of their placement math.
	if boards[jump].size() >= 2 and not boards[ride_on].is_empty():
		_first_line_boards.assign([boards[jump][0], boards[ride_on][0], boards[jump][1]])
	for accent: Color in boards:
		_batch(_models.board(accent), null, boards[accent])
	_build_rails()


func _build_rails() -> void:
	for r in terrain.rails:
		var a: Vector3 = r.a
		var b: Vector3 = r.b
		var axis := Vector3(b.x - a.x, 0, b.z - a.z).normalized()
		var feature := MeshInstance3D.new()
		feature.mesh = _models.feature(r, terrain)
		feature.transform = Transform3D(Basis(Vector3.UP.cross(axis), Vector3.UP, axis), a)
		if r.has("transfer_from"):
			_build_transfer(r, feature)
		else:
			add_child(feature)


func _build_transfer(r: Dictionary, rail: MeshInstance3D) -> void:
	_transfer_line = Node3D.new()
	_transfer_line.name = "BoxTransfer"
	add_child(_transfer_line)
	_transfer_line.add_child(rail)
	var box := terrain.rails[int(r.transfer_from)]
	var a: Vector3 = box.a
	var b: Vector3 = box.b
	var z := a.z - 9.0
	var gold := Color(1.0, 0.77, 0.23)
	var sign_frame := _approach_board(z, a.x - terrain.center_x(z), 2.4,
			"TRANSFER", "POP RIGHT AT GOLD", gold, _transfer_line)
	var board := MeshInstance3D.new()
	board.mesh = _models.board(gold)
	board.transform = sign_frame
	_transfer_line.add_child(board)
	# Gold dashes just beside the box, not on the original ride-on lane.
	var side := (b - a).cross(Vector3.UP).normalized() * 0.82
	var start := a.lerp(b, Skier.TRANSFER_WINDOW_START) + side
	var end := a.lerp(b, Skier.TRANSFER_WINDOW_END) + side
	_corridor(_edge_mask(3, 12), gold, terrain.point(start.x, start.z),
			terrain.point(end.x, end.z), 0.6, _transfer_line)


func set_transfer_visible(on: bool) -> void:
	if _transfer_line != null:
		_transfer_line.visible = on


# ----------------------------------------------------- first line practice --

# Build only on the first attempt. Retries reuse one visibility group; regular
# Park, Race and the underlying height field / rail contacts never change.
func set_first_line_visible(active: bool) -> void:
	if _first_line_boards.is_empty():
		return
	if _first_line == null:
		if not active:
			return
		_first_line = Node3D.new()
		_first_line.name = "FirstLine"
		add_child(_first_line)
		_mark_first_line()
	_first_line.visible = active


# In decal space, increasing texture Y points down the run (+local Z).
# Leave a channel between the wings for ski tracks, even at the apex.
func _chevron_mask() -> ImageTexture:
	var image := Image.create(128, 96, false, Image.FORMAT_RGBA8)
	image.fill(Color(1, 1, 1, 0))
	for x in range(19, 61):
		var y := 70 - roundi((x - 19) * 1.6)
		for side: int in [63 - x, 64 + x]:
			image.fill_rect(Rect2i(side, y, 1, 22), Color.WHITE)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


# Work in world XZ: the neutral drop-in is straight, not a carve following
# the meandering centreline. Exclude the endpoint, so a turn ends at the
# next straight or entry dye, never an angled arrow through the mount.
func _guide(mask: Texture2D, start: Vector2, end: Vector2, count: int) -> void:
	var half := start.direction_to(end) * 2.4
	for i in count:
		var at := start.lerp(end, float(i) / count)
		_corridor(mask, FIRST_LINE_TEAL, terrain.point(at.x - half.x, at.y - half.y),
				terrain.point(at.x + half.x, at.y + half.y), 3.8, _first_line)


func _mark_first_line() -> void:
	# Match the tested drop-in: S → skier's right to the flat box → back to M.
	# Wait for the S touchdown; hand off to the existing straight entry dye
	# before the mount. Let the rider settle after the box before turning back.
	var mask := _chevron_mask()
	var x := terrain.center_x(-12.0)  # Park drop-in (Game.START_Z)
	var box := terrain.rails[0]
	var a: Vector3 = box.a
	var b: Vector3 = box.b
	var mid := terrain.features[3]
	var m := terrain.course_point(mid.lip, mid.d)
	var run_in := Vector2(m.x, m.z - 13.0)
	_guide(mask, Vector2(x, 13.0), Vector2(x, terrain.features[0].lip), 4)
	_guide(mask, Vector2(x, 120.0), Vector2(a.x, a.z - 10.0), 4)
	_guide(mask, Vector2(b.x, b.z + 13.0), run_in, 4)
	_guide(mask, run_in, Vector2(m.x, m.z), 1)

	# Number the actual targets, not the other rail at the fork. The same
	# teal and sequence tie the route together without a screen overlay.
	var tab := BoxMesh.new()
	tab.size = Vector3(1.32, 0.84, 0.1)
	tab.material = _mat(FIRST_LINE_TEAL, 0.65)
	for i in _first_line_boards.size():
		var badge := MeshInstance3D.new()
		badge.mesh = tab
		badge.transform = _first_line_boards[i].translated_local(Vector3.UP * 1.2)
		badge.visibility_range_end = 95.0
		badge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_first_line.add_child(badge)
		var number := _label("%02d" % (i + 1), 74, Color.WHITE)
		number.position.z = 0.06
		number.visibility_range_end = 95.0
		badge.add_child(number)
