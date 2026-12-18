extends SceneTree
## godot --headless --path ski_game --script res://tests/course_models.gd
## Check the generated meshes, not just the gameplay records they are based on.

var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _geometry(mesh: Mesh, title: String) -> void:
	_check(mesh.get_surface_count() == 1, title + " split across materials")
	var faces := mesh.get_faces()
	_check(not faces.is_empty(), title + " has no triangles")
	for i in range(0, faces.size(), 3):
		var n := (faces[i + 1] - faces[i]).cross(faces[i + 2] - faces[i])
		if not n.is_finite() or n.length_squared() < 1e-14:
			_check(false, title + " invalid face " + str(i / 3))
			break


func _contact(course: Course, rail: Dictionary) -> void:
	var a: Vector3 = rail.a
	var b: Vector3 = rail.b
	var title: String = rail.name
	var along := Vector3(b.x - a.x, 0, b.z - a.z)
	var across := Vector3.UP.cross(along).normalized()
	var found := false
	for n in course.find_children("*", "MeshInstance3D", true, false):
		if not n is MeshInstance3D or not n.position.is_equal_approx(a):
			continue
		found = true
		_geometry(n.mesh, title)
		var start := false
		var end := false
		var widest := 0.0
		for v: Vector3 in n.mesh.get_faces():
			var p: Vector3 = n.transform * v - a
			var u := p.dot(along) / along.length_squared()
			var gap := p.y - (b.y - a.y) * u
			widest = maxf(widest, absf(p.dot(across)))
			_check(gap <= 0.0002, title + " sticks above contact line")
			if absf(gap) < 0.0002:
				start = start or absf(u) < 0.0001
				end = end or absf(u - 1.0) < 0.0001
		_check(start and end, title + " crown missed an endpoint")
		_check(absf(widest - rail.half_w) < 0.0002, title + " exceeds or misses contact width")
	_check(found, title + " model missing")


func _run() -> void:
	var park := Course.new()
	root.add_child(park)
	var terrain := Terrain.new(true)
	var rails := terrain.rails.duplicate(true)
	park.build(terrain)
	_check(rails == terrain.rails, "Building scenery modified the contact lines")
	for rail in rails:
		_contact(park, rail)
	var board_count := 0
	for n in park.get_children():
		if n is MultiMeshInstance3D and n.multimesh.mesh.resource_name == "Approach board":
			var board: Mesh = n.multimesh.mesh
			board_count += n.multimesh.instance_count
			_check(board.get_aabb().end.z < 0.055, "Frame covers sign lettering")
			_geometry(board, "sign")
	_check(board_count == 19, "An approach sign is missing")
	var arches := 0
	var huts := 0
	for n in park.find_children("*", "MeshInstance3D", true, false):
		if n.mesh.resource_name == "Portal":
			arches += 1
			_geometry(n.mesh, "portal")
			for v: Vector3 in n.mesh.get_faces():
				if absf(v.x) < 5.5 and v.y > 5.75 and v.y < 7.25:
					_check(absf(v.z) < 0.27, "Portal occludes lettering")
		elif n.mesh.resource_name == "Start hut":
			huts += 1
			_geometry(n.mesh, "hut")
	_check(arches == 2 and huts == 1, "Start or finish hardware missing")
	park.free()

	var race := Course.new()
	root.add_child(race)
	race.build(Terrain.new(false))
	_check(race.gates.size() == 36, "Gate count changed")
	var trimmed := false
	var panels := false
	for n in race.get_children():
		if not n is MultiMeshInstance3D:
			continue
		var mm: MultiMesh = n.multimesh
		if mm.instance_count == race.gates.size() * 4 and mm.mesh.resource_name == "Gate trim":
			_geometry(mm.mesh, "gate hinge")
			trimmed = true
		if mm.mesh is QuadMesh and mm.instance_count == race.gates.size() * 2:
			panels = mm.use_custom_data and mm.mesh.size.is_equal_approx(Vector2(1, 0.75))
	_check(trimmed and panels, "Expected four trimmed poles and two coloured flags per gate")
	race.free()
	print("Course models: %d contact segments, 36 gates: %s" % [rails.size(), "FAILED" if failed else "passed"])
	quit(1 if failed else 0)
