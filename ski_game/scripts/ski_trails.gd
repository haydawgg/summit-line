class_name SkiTrails
extends Node3D
## Ribbon meshes left in the snow behind each ski.

# Each segment owns two triangles. Unused triangles remain degenerate,
# so appending never needs an index rebuild or a new surface.
const MAX_SEGMENTS := 96
const VERTICES_PER_SEGMENT := 6
const MIN_STEP := 0.3
const MAX_MESHES := 600

var material: Material


class Track:
	var started := false
	var segments := 0
	var last := Vector3.ZERO
	var left := Vector3.ZERO
	var right := Vector3.ZERO
	var normal := Vector3.UP
	var skid := 0.0
	var dist := 0.0
	var mesh := ArrayMesh.new()
	var mi: MeshInstance3D


var _tracks: Array[Track] = []
var _old: Array[MeshInstance3D] = []


func _ready() -> void:
	for i in 2:
		_tracks.append(_new_track())


func _new_track() -> Track:
	var t := Track.new()
	t.mi = MeshInstance3D.new()
	t.mi.mesh = t.mesh
	t.mi.material_override = material
	t.mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(t.mi)
	return t


func break_tracks() -> void:
	for i in _tracks.size():
		if _tracks[i].started:
			_retire(_tracks[i])
			_tracks[i] = _new_track()


func clear_all() -> void:
	for c in get_children():
		c.queue_free()
	_old.clear()
	_tracks.clear()
	for i in 2:
		_tracks.append(_new_track())


func _retire(t: Track) -> void:
	if t.segments == 0:
		t.mi.queue_free()
		return
	_old.append(t.mi)
	while _old.size() > MAX_MESHES:
		_old.pop_front().queue_free()


func _allocate(t: Track) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var verts := PackedVector3Array()
	var uv := PackedVector2Array()
	verts.resize(MAX_SEGMENTS * VERTICES_PER_SEGMENT)
	uv.resize(verts.size())
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv
	t.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE)
	t.mi.custom_aabb = AABB(t.left, Vector3.ZERO).expand(t.right)


func add_point(i: int, p: Vector3, n: Vector3, side: Vector3, width: float, skid: float) -> void:
	var t := _tracks[i]
	var step := t.last.distance_to(p)
	if t.started and step < MIN_STEP:
		return
	if t.started and step > 3.0:
		break_tracks()
		t = _tracks[i]
	if t.segments == MAX_SEGMENTS:
		_retire(t)
		var next := _new_track()
		next.started = true
		next.left = t.left
		next.right = t.right
		next.normal = t.normal
		next.skid = t.skid
		next.dist = t.dist
		_tracks[i] = next
		t = next

	var center := p + n * 0.03
	var left := center - side * width * 0.5
	var right := center + side * width * 0.5
	if t.started:
		if t.segments == 0:
			_allocate(t)
		var verts := PackedVector3Array([t.left, t.right, left, t.right, right, left])
		# UV holds signed (1 + skid) and distance. UV2 holds normal.xz.
		var a := 1.0 + t.skid
		var b := 1.0 + skid
		var d := t.dist
		var end := d + step
		var old := t.normal
		var attrs := PackedFloat32Array([
			-a, d, old.x, old.z, a, d, old.x, old.z, -b, end, n.x, n.z,
			a, d, old.x, old.z, b, end, n.x, n.z, -b, end, n.x, n.z])
		var first := t.segments * VERTICES_PER_SEGMENT
		t.mesh.surface_update_vertex_region(0, first * 12, verts.to_byte_array())
		t.mesh.surface_update_attribute_region(0, first * 16, attrs.to_byte_array())
		t.mi.custom_aabb = t.mi.custom_aabb.expand(left).expand(right)
		t.dist = end
		t.segments += 1
	t.started = true
	t.last = p
	t.left = left
	t.right = right
	t.normal = n
	t.skid = skid
