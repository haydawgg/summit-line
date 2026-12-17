extends SceneTree
## Godot --headless --path ski_game --script res://tests/alpine_relief.gd

class WithoutSpurs extends Terrain:
	func _spur_height(_z: float, _d: float, _edge: float, _roll: float) -> float:
		return 0.0


var failed := false


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _initialize() -> void:
	for park in [true, false]:
		var t := Terrain.new(park)
		_check_route(t, WithoutSpurs.new(park))
		_check_tiles(t)
	print("Alpine relief ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)


func _check_route(t: Terrain, plain: Terrain) -> void:
	# Include the run-in and runout, the two split lanes, the fence edges
	# and the entire camera reach on both sides.
	var finish := Terrain.PARK_END if t.park else Terrain.COURSE_LEN
	for z in range(-60, int(finish) + 161, 4):
		var hw := t.half_width(z)
		for d in [-hw - Terrain.CAMERA_REACH, -hw, -11.0, 0.0, 11.0, hw, hw + Terrain.CAMERA_REACH]:
			var p := t.course_point(z, d)
			_check(p == plain.course_point(z, d) and t.normal(p.x, z) == plain.normal(p.x, z),
					"Relief changed the protected corridor at %s" % p)
	for spur: Vector4 in (Terrain.PARK_SPURS if t.park else Terrain.RACE_SPURS):
		var d := spur.z + signf(spur.z) * t.half_width(spur.x)
		var p := t.course_point(spur.x, d)
		var rise := p.y - plain.course_point(spur.x, d).y
		_check(rise > 0.7 * spur.w and rise < 1.3 * spur.w, "Missing or doubled crest at %s" % p)


func _check_tiles(t: Terrain) -> void:
	var world := Node3D.new()
	t.build_terrain(world, StandardMaterial3D.new())
	var bounds := {}
	for tile: MeshInstance3D in world.get_children():
		var key := String(tile.name).get_slice("_", 0)
		if not bounds.has(key):
			bounds[key] = tile.custom_aabb
		_check(tile.custom_aabb.grow(0.001).encloses(tile.get_aabb()), "%s: incomplete tile bounds" % key)
		_check(tile.custom_aabb == bounds[key], "%s: different LOD centres leave a visibility gap" % key)
	_check(bounds.size() > 100, "Expected a full mountain")
	world.free()
