extends SceneTree
## Deterministic animation laboratory for the skier rig.
##
## Headless (joint snapshots + JSON):
##   Godot --headless --path ski_game --script res://tests/pose_lab.gd -- --json=out.json
##
## Windowed (fixed-pose PNG captures, optional skeleton overlay):
##   Godot --path ski_game --script res://tests/pose_lab.gd -- \
##       --out=C:/tmp/pose --views=quarter,side --scenarios=idle,grab_tail
##
## Options after `--`: --scenarios=a,b  --views=quarter,side  --out=prefix
##   --json=path  --overlay=1  --rig=segmented|skeletal

const Core = preload("res://tests/pose_lab_core.gd")

var _skier: Skier
var _terrain: Terrain
var _camera: Camera3D
var _ground: MeshInstance3D
var _overlay: MeshInstance3D
var _overlay_mat: StandardMaterial3D
var _scenarios: Array = []
var _views: Array = ["quarter"]
var _out := ""
var _json_path := ""
var _overlay_on := false
var _rig := ""
var _render := true


func _initialize() -> void:
	_run.call_deferred()


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		var value := kv[1] if kv.size() > 1 else ""
		match kv[0]:
			"scenarios":
				_scenarios = Array(value.split(",", false))
			"views":
				_views = Array(value.split(",", false))
			"out":
				_out = value
			"json":
				_json_path = value
			"overlay":
				_overlay_on = value != "0" and value != ""
			"rig":
				_rig = value
	if _scenarios.is_empty():
		_scenarios = Core.scenario_names()


func _run() -> void:
	_parse_args()
	_render = DisplayServer.get_name() != "headless"
	_terrain = Terrain.new(true)
	_skier = Skier.new()
	_skier.terrain = _terrain
	_skier.rails = _terrain.rails
	root.add_child(_skier)
	if _rig != "":
		_skier.set_rig_mode(_rig)
	if _render:
		_setup_stage()
	var snaps := {}
	for name in _scenarios:
		Core.capture(_skier, name)
		snaps[name] = Core.snapshot(_skier)
		var bones: int = 0
		if _skier.get("rig_pose") != null:
			bones = (_skier.rig_pose as Dictionary).size()
		print("scenario %-18s bones=%d" % [name, bones])
		if _render:
			_place_ground()
			if _overlay_on:
				_update_overlay()
			for view in _views:
				_frame_camera(view)
				await process_frame
				await RenderingServer.frame_post_draw
				var img := root.get_texture().get_image()
				var path := "%s_%s_%s.png" % [_out, name, view]
				img.save_png(path)
				print("  saved ", path)
	if _json_path != "":
		var f := FileAccess.open(_json_path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify({"rig": _skier.rig_mode, "scenarios": snaps}, "\t"))
			f.close()
			print("wrote ", _json_path)
	quit(0)


func _setup_stage() -> void:
	root.size = Vector2i(900, 900)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.46, 0.58, 0.72)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.82, 0.92)
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -35.0, 0.0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 30.0
	root.add_child(sun)
	# Neutral snow plane repositioned under each capture so the figure reads
	# clearly wherever the scenario travels on the course.
	_ground = MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60.0, 60.0)
	_ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.82, 0.86, 0.92)
	gm.roughness = 0.85
	_ground.material_override = gm
	root.add_child(_ground)
	_camera = Camera3D.new()
	_camera.fov = 32.0
	_camera.current = true
	root.add_child(_camera)
	_overlay = MeshInstance3D.new()
	var im := ImmediateMesh.new()
	_overlay.mesh = im
	var om := StandardMaterial3D.new()
	om.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	om.albedo_color = Color(0.2, 1.0, 0.35)
	om.no_depth_test = true
	_overlay_mat = om
	_overlay.material_override = om
	_overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_overlay.visible = _overlay_on
	_skier.body.add_child(_overlay)


func _place_ground() -> void:
	var p := _skier.pos
	var n := _terrain.normal(p.x, p.z)
	var q := Quaternion(Vector3.UP, n)
	var gp := _terrain.point(p.x, p.z) - n * 0.04
	# Flight fixtures take off in place, then advance the pose clock only.
	# Leave room below both boots so pitched tips and tails stay visible.
	if _skier.airborne:
		gp -= n * 0.85
	_ground.transform = Transform3D(Basis(q), gp)


func _frame_camera(view: String) -> void:
	var f := _skier.render_focus
	# The folded rider sits below the flight focus. Fit the lowest free
	# tip and tail with a fixed offset shared by every grab and both rigs.
	if _skier.grab_name != "":
		f -= Vector3.UP * 0.34
	var fwd := _terrain.course_dir(_skier.pos.z)
	fwd.y = 0.0
	if fwd.length_squared() < 0.0001:
		fwd = Vector3(0.0, 0.0, 1.0)
	fwd = fwd.normalized()
	var side := Vector3.UP.cross(fwd).normalized()
	var off := (fwd + side).normalized() * 4.4 + Vector3.UP * 0.55
	match view:
		"side":
			off = side * 4.8 + Vector3.UP * 0.45
		"front":
			off = fwd * 4.8 + Vector3.UP * 0.55
		"back":
			off = -fwd * 4.8 + Vector3.UP * 0.75
	_camera.global_position = f + off
	_camera.look_at(f + Vector3.UP * 0.05, Vector3.UP)


const OVERLAY_BONES := [
	["pelvis", "spine_01"], ["spine_01", "spine_02"], ["spine_02", "chest"],
	["chest", "neck"], ["neck", "head"],
	["chest", "clavicle_l"], ["clavicle_l", "upperarm_l"], ["upperarm_l", "forearm_l"],
	["chest", "clavicle_r"], ["clavicle_r", "upperarm_r"], ["upperarm_r", "forearm_r"],
	["pelvis", "thigh_l"], ["thigh_l", "shin_l"],
	["pelvis", "thigh_r"], ["thigh_r", "shin_r"],
]


func _update_overlay() -> void:
	var im := _overlay.mesh as ImmediateMesh
	im.clear_surfaces()
	if _skier.rig_pose.is_empty():
		return
	var rp: Dictionary = _skier.rig_pose
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for pair in OVERLAY_BONES:
		if not (rp.has(pair[0]) and rp.has(pair[1])):
			continue
		var a: Vector3 = (rp[pair[0]] as Transform3D).origin
		var b: Vector3 = (rp[pair[1]] as Transform3D).origin
		im.surface_add_vertex(a)
		im.surface_add_vertex(b)
		# Cross at each bone origin so the joints read as points.
		var s := 0.025
		for axis in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
			im.surface_add_vertex(a - axis * s)
			im.surface_add_vertex(a + axis * s)
	im.surface_end()
