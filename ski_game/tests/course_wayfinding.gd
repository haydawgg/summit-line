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
		if rail.has("prev") or rail.has("transfer_from"):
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
	_test_first_line(park, boards)
	_test_box_transfer(park)
	park.free()

	var race := Course.new()
	root.add_child(race)
	race.build(Terrain.new(false))
	race.set_first_line_visible(true)
	_check(not race.has_node("FirstLine"), "Practice route leaked into Race")
	_check(race.gates.size() == 36, "Gate layout changed")
	for gate in race.gates:
		_check(race.get_children().any(func(n: Node):
			return n is Decal and n.position.is_equal_approx(gate.center) \
					and n.basis.z.is_equal_approx(gate.forward) and is_equal_approx(n.size.x, Course.GATE_HALF * 2.0)),
				"Gate dye drifted from pole line at %.1f" % gate.z)
	print("Wayfinding: %d park features, %d race gates: %s" % [count, race.gates.size(), "FAILED" if failed else "passed"])
	race.free()
	quit(1 if failed else 0)


func _test_first_line(park: Course, boards: Array[Label3D]) -> void:
	var t := park.terrain
	var features := t.features.duplicate(true)
	var rails := t.rails.duplicate(true)
	park.set_first_line_visible(false)
	_check(not park.has_node("FirstLine"), "Regular Park built practice scenery")
	park.set_first_line_visible(true)
	var guide := park.get_node_or_null("FirstLine") as Node3D
	_check(guide != null and guide.is_visible_in_tree(), "Missing practice route")
	if guide == null:
		return
	# Check against a clean keyboard run, in downhill z and offset from the
	# piste centre. No arrows over the table, landing, entry dye or box.
	var samples := [Vector2(120, -2.4), Vector2(130, -4.4), Vector2(140, -7.1),
			Vector2(155, -11), Vector2(185, -11), Vector2(195, -9.7),
			Vector2(215, -4.9), Vector2(235, -0.2), Vector2(245, 0.4)]
	var targets := ["S", "BOX", "M"]
	var steps := 0
	var marks := [0, 0, 0]
	for node in guide.get_children():
		if node is MeshInstance3D:
			var number := node.get_child(0) as Label3D
			_check(steps < 3 and number.text == "%02d" % (steps + 1)
					and boards.any(func(label: Label3D):
						return (label.text == targets[steps] and
								label.position.distance_to(node.position) < 1.1)),
					"Practice tab does not match the intended target")
			steps += 1
		elif node is Decal:
			var z: float = node.position.z
			var d: float = node.position.x - t.center_x(z)
			_check(node.cull_mask == Course.SNOW_LAYERS and node.basis.z.z > 0.9,
					"Practice mark aimed uphill or painting the skier")
			_check(absf(node.position.y - t.height(node.position.x, z)) < 0.15,
					"Practice mark missed the slope")
			if z < 84.0:
				marks[0] += 1
				_check(absf(node.position.x - t.center_x(-12.0)) < 0.5,
						"Neutral drop-in needs unnecessary steering")
				continue
			_check((z > 116.0 and z < 147.0) or (z > 180.0 and z < 244.0),
					"Chevrons obscure a feature")
			marks[1 if z < 147.0 else 2] += 1
			for i in range(1, samples.size()):
				var a: Vector2 = samples[i - 1]
				var b: Vector2 = samples[i]
				if z >= a.x and z <= b.x:
					_check(absf(d - remap(z, a.x, b.x, a.y, b.y)) < 0.8, "Missed transfer at %.1f" % z)
	_check(steps == 3 and marks.min() >= 2, "Incomplete S → box → M route")
	park.set_first_line_visible(false)
	_check(not guide.is_visible_in_tree(), "Practice route stayed visible")
	park.set_first_line_visible(true)
	_check(guide.is_visible_in_tree() and park.get_node("FirstLine") == guide, "Retry rebuilt the route")
	_check(features == t.features and rails == t.rails, "Guide changed the course")


func _test_box_transfer(park: Course) -> void:
	var rail := park.terrain.rails.back() as Dictionary
	_check(rail.has("transfer_from"), "The optional rail must not change existing rail IDs")
	var line := park.get_node_or_null("BoxTransfer") as Node3D
	_check(line != null and line.visible and not line.get_children().is_empty(), "No visible transfer route")
	if line == null:
		return
	_check(line.get_children().any(func(n: Node): return n is Label3D and n.text == "POP RIGHT AT GOLD"),
			"Transfer needs a direction cue separate from the normal ride-on signs")
	_check(line.get_children().any(func(n: Node): return n is Decal and n.cull_mask == Course.SNOW_LAYERS),
			"The transfer has no marked launch window")
	park.set_transfer_visible(false)
	_check(not line.is_visible_in_tree(), "A legacy replay should not draw the new obstacle")
	park.set_transfer_visible(true)
	_check(line.is_visible_in_tree(), "A live run should restore the transfer scenery")
