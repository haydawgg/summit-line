extends SceneTree
## godot --headless --path ski_game --script res://tests/course_wayfinding.gd

var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, reason: String) -> void:
	if not ok:
		push_error(reason)
		failed = true


func _run() -> void:
	var park := Course.new()
	root.add_child(park)
	park.build(Terrain.new(true))
	var boards: Array[Label3D] = []
	var corridors: Array[Decal] = []
	var edges: Array[Decal] = []
	for node in park.get_children():
		if node is Label3D:
			boards.append(node)
			var width: float = node.font.get_string_size(node.text, HORIZONTAL_ALIGNMENT_LEFT,
					-1, node.font_size).x * node.pixel_size
			_check(width < 2.3, "Board overflow: " + node.text)
			_check(node.basis.z.dot(park.terrain.course_dir(node.position.z)) < -0.99,
					"Board faces away from approaching skier")
		if node is Decal:
			_check(node.cull_mask == Course.SNOW_LAYERS, "Dye spills onto rider")
			if node.size.z > 1.0:
				corridors.append(node)
			else:
				edges.append(node)
	var count := 0
	for f in park.terrain.features:
		if f.kind != "kicker":
			continue
		count += 1
		for z: float in [f.lip, float(f.lip) + float(f.t)]:
			_check(edges.any(func(edge: Decal):
				return is_equal_approx(edge.position.z, z) and edge.basis == Basis.IDENTITY),
					"Jump stripe must span the constant-z edge at %.1f" % z)
		var start: float = f.lip + f.t + Terrain.KNUCKLE
		var a := park.terrain.course_point(start, f.d)
		var b := park.terrain.course_point(start + float(f.lin), f.d)
		_check(corridors.any(func(c: Decal):
			var half_span := c.basis.z * c.size.z * 0.5
			return (c.position - half_span).distance_to(a) < 0.01 \
					and (c.position + half_span).distance_to(b) < 0.01),
				"Landing markers outside the designed downslope")
	for rail in park.terrain.rails:
		if rail.has("prev"):
			continue
		count += 1
		var a: Vector3 = rail.a
		var b: Vector3 = rail.b
		var axis := Vector2(b.x - a.x, b.z - a.z).normalized()
		_check(corridors.any(func(c: Decal):
			var to_mount := Vector2(a.x - c.position.x, a.z - c.position.z)
			return to_mount.length() < 16.0 and to_mount.normalized().dot(axis) > 0.9999 \
					and Vector2(c.basis.z.x, c.basis.z.z).normalized().dot(axis) > 0.9999),
				"Entry dye should aim straight at the first segment of " + String(rail.name))
		var action := "RIDE ON" if rail.kind == "box" else "OLLIE"
		_check(boards.any(func(label: Label3D):
			return label.text == action and a.z - label.position.z > 10.0 \
					and a.z - label.position.z < 22.0 and absf(label.position.x - a.x) < 6.0),
				"Missing approach cue: " + String(rail.name))
	_check(boards.size() == 2 * count and corridors.size() == count, "Expect one sign and corridor per feature")
	park.free()

	var race := Course.new()
	root.add_child(race)
	race.build(Terrain.new(false))
	_check(race.gates.size() == 36, "Gate layout changed")
	for gate in race.gates:
		_check(race.get_children().any(func(n: Node):
			return n is Decal and n.position.is_equal_approx(gate.center) \
					and n.basis.z.is_equal_approx(gate.forward) and is_equal_approx(n.size.x, Course.GATE_HALF * 2.0)),
				"Gate dye drifted from pole line at %.1f" % gate.z)
	print("Wayfinding: %d park features, %d race gates: %s" % [count, race.gates.size(), "FAILED" if failed else "passed"])
	race.free()
	quit(1 if failed else 0)
