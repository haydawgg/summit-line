extends SceneTree
## godot --headless --path ski_game --script res://tests/rider_gear_checks.gd
## Pose goldens track joints, not the rendered meshes attached to them.

const Checks = preload("res://tests/pose_checks.gd")
const Core = preload("res://tests/pose_lab_core.gd")
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _run() -> void:
	var skier := Checks.new_lab_skier(root)
	var parts := skier.m
	for key in ["ski_body_l", "boot_l", "goggles", "band_l", "helmet", "pole_l"]:
		var item: MeshInstance3D = parts[key]
		_check(item.mesh.get_surface_count() == 1, key + " split across materials")
		var faces := item.mesh.get_faces()
		_check(not faces.is_empty(), key + " has no triangles")
		for i in range(0, faces.size(), 3):
			var normal := (faces[i + 1] - faces[i]).cross(faces[i + 2] - faces[i])
			if not normal.is_finite() or normal.length_squared() < 1e-15:
				_check(false, key + " has invalid geometry at face " + str(i / 3))
				break

	# The old strap cut through the middle of the lens. Compare helmet-space radii.
	var strap: CylinderMesh = parts.strap.mesh
	for vertex in parts.goggles.mesh.get_faces():
		var p: Vector3 = parts.goggles.transform * vertex
		if absf(p.y) < strap.height * 0.5:
			_check(Vector2(p.x, p.z).length() > strap.top_radius, "Strap obscures lens")

	# Both jacket meshes carry the same upright print in bind space. No
	# hovering label, no dependence on a system font or a pose-time offset.
	var shell_m: ShaderMaterial = parts.torso.material_override
	_check(shell_m == skier._rig_meshes[0].material_override, "Print lost on rig change")
	var texture := shell_m.get_shader_parameter("shell_print") as Texture2D
	_check(texture != null and texture.get_width() == 256, "Race print did not load")
	var rigid: Array = parts.torso.mesh.surface_get_arrays(0)
	var skinned: Array = skier._rig_meshes[0].mesh.surface_get_arrays(0)
	for channel in [Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
		var a: PackedVector2Array = rigid[channel]
		var b: PackedVector2Array = skinned[channel]
		_check(a.size() == b.size() and a.size() == rigid[Mesh.ARRAY_VERTEX].size(), "Missing print UVs")
		for i in mini(a.size(), b.size()):
			_check(a[i].distance_to(b[i]) < 0.0001, "The race print jumps between rigs")

	var min_front := INF
	var min_back := INF
	for p in parts.helmet.mesh.get_faces():
		if p.z > 0.085:
			min_front = minf(min_front, p.y)
		if p.z < -0.085:
			min_back = minf(min_back, p.y)
	_check(min_front > -0.015 and min_back < -0.055, "Helmet opening or rear protection lost")
	var shaft_bounds: AABB = parts.pole_l.mesh.get_aabb()
	_check(absf(shaft_bounds.size.y - Skier.POLE_LEN) < 0.0001, "Modeled pole lost its contact tip")

	for prefix in ["ski_body_", "boot_", "band_", "pole_"]:
		_check(parts[prefix + "l"].mesh == parts[prefix + "r"].mesh, prefix + " not shared")
	for mode in ["segmented", "skeletal"]:
		skier.set_rig_mode(mode)
		Core.capture(skier, "grab_tip")
		for key in ["ski_body_l", "ski_body_r", "boot_l", "boot_r", "band_l", "band_r", "goggles"]:
			_check(parts[key].is_visible_in_tree(), key + " hidden in " + mode)
		# A released ski should carry the binding, not the boot.
		for side in ["l", "r"]:
			var boot: MeshInstance3D = parts["boot_" + side]
			var deck: MeshInstance3D = parts["ski_body_" + side]
			var boot_pos := boot.global_position
			var deck_pos := deck.global_position
			var ski := skier.ski_l if side == "l" else skier.ski_r
			ski.global_position += Vector3.RIGHT
			_check(boot.global_position.is_equal_approx(boot_pos), "Boot followed a released ski")
			_check(deck.global_position.is_equal_approx(deck_pos + Vector3.RIGHT), "Binding left the ski")
	skier.free()
	print("Rider gear checks ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
