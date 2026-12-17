class_name RaceGhost
extends Node3D
## Your best Race run, ridden alongside you. Only positions and headings are
## kept (60 per second), so the ghost costs nothing to simulate and never
## touches the live run or its replay.

const STRIDE := 4  # simulation ticks per sample (240 Hz / 4 = 60 Hz)
const COLOR := Color(0.55, 0.85, 1.0, 0.38)

var track := PackedVector3Array()  # x, y, z per sample
var yaws := PackedFloat32Array()
var _taking := PackedVector3Array()
var _taking_yaw := PackedFloat32Array()
var _body: MeshInstance3D


func _ready() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = COLOR
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var body := CapsuleMesh.new()
	body.radius = 0.24
	body.height = 1.6
	_body = MeshInstance3D.new()
	_body.mesh = body
	_body.material_override = mat
	_body.position.y = 0.85
	_body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_body)
	for side in [-0.13, 0.13]:
		var ski := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.09, 0.03, 1.75)
		ski.mesh = box
		ski.material_override = mat
		ski.position = Vector3(side, 0.03, 0.0)
		ski.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(ski)
	hide()


func has_run() -> bool:
	return track.size() > 1


## Start a fresh take for the run that is about to begin.
func begin_take() -> void:
	_taking = PackedVector3Array()
	_taking_yaw = PackedFloat32Array()


func sample(tick: int, s: Skier) -> void:
	if tick % STRIDE == 0 and tick / STRIDE == _taking.size():
		_taking.append(s.pos)
		_taking_yaw.append(s.yaw)


## Keep the take that just finished as the new ghost.
func keep_take() -> void:
	if _taking.size() > 1:
		track = _taking
		yaws = _taking_yaw


## Pose the ghost for this tick of the live run; hide it past its finish.
func show_at(tick: int, enabled: bool) -> void:
	var f := float(tick) / STRIDE
	var i := int(f)
	if not enabled or not has_run() or i >= track.size() - 1:
		hide()
		return
	var t := f - i
	position = track[i].lerp(track[i + 1], t)
	rotation = Vector3(0.0, lerp_angle(yaws[i], yaws[i + 1], t), 0.0)
	show()


func save(path: String) -> Error:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_var({"track": track, "yaws": yaws})
	f.close()
	return OK


func load_from(path: String) -> void:
	track = PackedVector3Array()
	yaws = PackedFloat32Array()
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var d = f.get_var()
	f.close()
	if d is Dictionary and d.get("track") is PackedVector3Array and d.get("yaws") is PackedFloat32Array \
			and d.track.size() == d.yaws.size():
		track = d.track
		yaws = d.yaws
