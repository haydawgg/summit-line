extends SceneTree
## Keep the spruce transition continuous and the repeated model in budget.
## Godot --headless --path ski_game --script res://tests/forest_canopy.gd

var failed := false


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _initialize() -> void:
	var forest := Forest.new()
	var lods := [forest._make_spruce(8, 7), forest._make_spruce(5, 5),
			forest._make_distant_spruce(false), forest._make_distant_spruce(true)]
	var triangle_caps := [364, 152, 72, 32] # Original per-tree budgets.
	var crown_height: float = lods[0].get_aabb().end.y
	var tris := PackedInt32Array()
	for i in lods.size():
		var mesh: ArrayMesh = lods[i]
		_check(mesh.get_surface_count() == 1, "Each tree LOD must stay a single opaque surface")
		var arrays := mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var masks: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var n_tri := indices.size() / 3
		tris.append(n_tri)
		_check(n_tri > 0 and n_tri <= triangle_caps[i], "Conifer LOD %d exceeded its triangle budget: %d" % [i, n_tri])
		_check(absf(mesh.get_aabb().end.y - crown_height) < 0.05, "Conifer LOD %d changes skyline height" % i)
		for j in range(0, indices.size(), 3):
			var a := vertices[indices[j]]
			var b := vertices[indices[j + 1]]
			var c := vertices[indices[j + 2]]
			_check((b - a).cross(c - a).length_squared() > 0.000001, "Degenerate crown face at LOD %d" % i)
		var max_load := 0.0
		var min_load := 1.0
		for mask in masks:
			max_load = maxf(max_load, mask.x)
			min_load = minf(min_load, mask.x)
		_check(masks.size() == vertices.size() and min_load < 0.1 and max_load > 0.6,
				"Missing exposed and sheltered material data at LOD %d" % i)
		for n in normals:
			_check(n.is_finite() and absf(n.length_squared() - 1.0) < 0.005, "Invalid crown normal")
	forest.free()
	print("Forest canopy: ", tris, " triangles; shared leader height ", crown_height)
	quit(1 if failed else 0)
