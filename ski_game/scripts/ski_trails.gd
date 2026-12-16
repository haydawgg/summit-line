class_name SkiTrails
extends Node3D
## Ribbon meshes left in the snow behind each ski.

const MAX_PTS := 200
const MIN_STEP := 0.3
const MAX_MESHES := 600

var material: Material


class Track:
	var pts := PackedVector3Array()
	var ns := PackedVector3Array()
	var sides := PackedVector3Array()
	var ws := PackedFloat32Array()
	var sk := PackedFloat32Array()
	var dist := PackedFloat32Array()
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
		if _tracks[i].pts.size() > 0:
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
	if t.pts.size() < 2:
		t.mi.queue_free()
		return
	_old.append(t.mi)
	while _old.size() > MAX_MESHES:
		_old.pop_front().queue_free()


func add_point(i: int, p: Vector3, n: Vector3, side: Vector3, width: float, skid: float) -> void:
	var t := _tracks[i]
	var count := t.pts.size()
	var d0 := 0.0
	if count > 0:
		var last := t.pts[count - 1]
		var step := last.distance_to(p)
		if step < MIN_STEP:
			return
		if step > 3.0:
			break_tracks()
			t = _tracks[i]
			count = 0
		else:
			d0 = t.dist[count - 1] + step
	if count >= MAX_PTS:
		var nt := _new_track()
		nt.pts.append(t.pts[count - 1])
		nt.ns.append(t.ns[count - 1])
		nt.sides.append(t.sides[count - 1])
		nt.ws.append(t.ws[count - 1])
		nt.sk.append(t.sk[count - 1])
		nt.dist.append(t.dist[count - 1])
		_retire(t)
		_tracks[i] = nt
		t = nt
	t.pts.append(p)
	t.ns.append(n)
	t.sides.append(side)
	t.ws.append(width)
	t.sk.append(skid)
	t.dist.append(d0)
	_rebuild(t)


func _rebuild(t: Track) -> void:
	var n := t.pts.size()
	t.mesh.clear_surfaces()
	if n < 2:
		return
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	verts.resize(n * 2)
	norms.resize(n * 2)
	uvs.resize(n * 2)
	cols.resize(n * 2)
	for k in n:
		var p := t.pts[k] + t.ns[k] * 0.03
		var s := t.sides[k] * t.ws[k] * 0.5
		verts[k * 2] = p - s
		verts[k * 2 + 1] = p + s
		norms[k * 2] = t.ns[k]
		norms[k * 2 + 1] = t.ns[k]
		uvs[k * 2] = Vector2(-1.0, t.dist[k])
		uvs[k * 2 + 1] = Vector2(1.0, t.dist[k])
		var c := Color(t.sk[k], 0.0, 0.0, 1.0)
		cols[k * 2] = c
		cols[k * 2 + 1] = c
	var idx := PackedInt32Array()
	idx.resize((n - 1) * 6)
	for k in n - 1:
		var a := k * 2
		idx[k * 6] = a
		idx[k * 6 + 1] = a + 1
		idx[k * 6 + 2] = a + 2
		idx[k * 6 + 3] = a + 1
		idx[k * 6 + 4] = a + 3
		idx[k * 6 + 5] = a + 2
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	t.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
