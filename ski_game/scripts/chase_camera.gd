class_name ChaseCam
extends Camera3D

enum Mode { CHASE, ORBIT, FIXED }

var target: Skier
var terrain: Terrain
var mode := Mode.CHASE
var orbit_angle := 0.0
var orbit_dist := 7.5
var trauma := 0.0
var park := false
var frame_offset := 0.0
var fixed_from := Vector3.ZERO
var fixed_to := Vector3.ZERO
var _look := Vector3.ZERO
var _dir := Vector3(0, 0, 1)
var _noise := FastNoiseLite.new()
var _t := 0.0


func _ready() -> void:
	_noise.frequency = 1.0
	near = 0.05
	far = 40000.0
	fov = 66.0


func snap() -> void:
	trauma = 0.0
	h_offset = frame_offset
	v_offset = 0.0
	if mode == Mode.ORBIT:
		_look = target.focus()
		global_position = _look + Vector3(sin(orbit_angle), 0, cos(orbit_angle)) * orbit_dist + Vector3.UP * 0.9
		fov = 55.0
		look_at(_look, Vector3.UP)
		return
	_dir = Vector3(sin(target.yaw), 0, cos(target.yaw))
	if target.riding_switch:
		_dir = -_dir
	var p := _desired_chase(0.0)
	global_position = p
	_look = target.focus() + Vector3.UP * 0.1 + _dir * 3.0
	look_at(_look, Vector3.UP)


func _desired_chase(spd: float) -> Vector3:
	var k := clampf(spd / 35.0, 0.0, 1.0)
	var dist := lerpf(5.0, 6.3, k)
	var height := lerpf(2.0, 1.65, k)
	if park:
		dist = lerpf(6.2, 7.2, k)
		height = 2.7
	var d := target.render_focus - Vector3.UP * 0.9 - _dir * dist + Vector3.UP * height
	var gh := terrain.height(d.x, d.z)
	d.y = maxf(d.y, gh + 1.1)
	return d


func update_cam(delta: float) -> void:
	_t += delta
	var p := target.render_focus - Vector3.UP * 0.9
	var spd := target.speed
	match mode:
		Mode.CHASE:
			var vflat := Vector3(target.vel.x, 0, target.vel.z)
			var hdir := Vector3(sin(target.yaw), 0, cos(target.yaw))
			if target.riding_switch:
				hdir = -hdir
			var want := hdir
			if vflat.length() > 3.0 and not target.is_crashed:
				var blend := 0.25 if target.grounded else 0.0
				want = vflat.normalized().lerp(hdir, blend).normalized()
			elif target.is_crashed:
				want = vflat.normalized() if vflat.length() > 3.0 else _dir
			_dir = _dir.slerp(want, 1.0 - exp(-3.2 * delta)).normalized()
			var desired := _desired_chase(spd)
			var follow := 9.0
			var lt := p + Vector3.UP * 1.0 + _dir * 3.0
			if target.is_crashed:
				# pull back and up, trail the tumbling body smoothly
				var body := target.render_focus
				desired = body - _dir * 4.8 + Vector3.UP * 2.0
				desired.y = maxf(desired.y, terrain.height(desired.x, desired.z) + 1.5)
				follow = 6.0
				lt = body
			global_position = global_position.lerp(desired, 1.0 - exp(-follow * delta))
			_look = _look.lerp(lt, 1.0 - exp(-(6.0 if target.is_crashed else 16.0) * delta))
		Mode.ORBIT:
			orbit_angle += delta * 0.22
			var off := Vector3(sin(orbit_angle), 0, cos(orbit_angle)) * orbit_dist + Vector3.UP * 1.8
			var desired := p + off
			desired.y = maxf(desired.y, terrain.height(desired.x, desired.z) + 1.0)
			global_position = global_position.lerp(desired, 1.0 - exp(-3.0 * delta))
			_look = _look.lerp(p + Vector3.UP * 0.9, 1.0 - exp(-6.0 * delta))
		Mode.FIXED:
			global_position = fixed_from
			_look = fixed_to
	var gh := terrain.height(global_position.x, global_position.z)
	if global_position.y < gh + 0.6:
		global_position.y = gh + 0.6
	look_at(_look, Vector3.UP)

	trauma = move_toward(trauma, 0.0, delta * 1.4)
	if mode == Mode.FIXED:
		fov = 64.0
		h_offset = 0.0
		v_offset = 0.0
		return
	var shake := trauma * trauma * 0.3 + clampf((spd - 22.0) / 25.0, 0.0, 1.0) * 0.012
	h_offset = _noise.get_noise_2d(_t * 22.0, 0.0) * shake + frame_offset
	v_offset = _noise.get_noise_2d(0.0, _t * 22.0) * shake
	var target_fov := 64.0 + clampf((spd - 8.0) / 32.0, 0.0, 1.0) * 16.0
	if mode == Mode.ORBIT:
		target_fov = 55.0
	fov = lerpf(fov, target_fov, 1.0 - exp(-3.0 * delta))


func add_trauma(a: float) -> void:
	trauma = clampf(trauma + a, 0.0, 1.0)
