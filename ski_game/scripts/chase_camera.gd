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
var _pitch := 0.0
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
	var spd := Vector2(target.vel.x, target.vel.z).length()
	fov = _chase_fov(spd)
	global_position = _desired_chase(spd)
	_look = target.render_focus + _dir * 3.0
	_frame_chase(0.0, spd, true)
	look_at(_look, Vector3.UP)


func _chase_fov(spd: float) -> float:
	return 64.0 + clampf((spd - 8.0) / 32.0, 0.0, 1.0) * 14.0


func _desired_chase(spd: float) -> Vector3:
	var k := clampf(spd / 35.0, 0.0, 1.0)
	var dist := lerpf(6.2, 7.2, k) if park else lerpf(5.3, 6.3, k)
	var d := target.render_focus - _dir * dist
	# Ride above the uphill snow even on a steep pitch; on takeoff let
	# the boom leave the ground with the rider instead of diving behind.
	d.y = maxf(d.y + 2.1, terrain.height(d.x, d.z) + 2.75)
	return d


func _frame_chase(delta: float, spd: float, reset := false) -> void:
	# Compose between the rider and the snow about a second ahead. Keep
	# the skier below centre on a run-in, then make room below the skis
	# when the landing falls away. No flight prediction or body rotation.
	var rider := target.render_focus
	var lead := clampf(spd * 1.1, 16.0, 26.0)
	var line := rider + _dir * lead
	line.y = terrain.height(line.x, line.z)
	var to_rider := rider - global_position
	var to_line := line - global_position
	var body_pitch := atan2(to_rider.y, Vector2(to_rider.x, to_rider.z).length())
	var line_pitch := atan2(to_line.y, Vector2(to_line.x, to_line.z).length())
	var wanted := clampf(line_pitch + deg_to_rad(7.0),
			body_pitch - deg_to_rad(8.0), body_pitch + deg_to_rad(8.0))
	if reset:
		_pitch = wanted
	else:
		var eased := lerpf(_pitch, wanted, 1.0 - exp(-5.0 * delta))
		_pitch = move_toward(_pitch, eased, deg_to_rad(23.0) * delta)
	var offset := _look - global_position
	_look.y = global_position.y + Vector2(offset.x, offset.z).length() * tan(_pitch)


func update_cam(delta: float) -> void:
	_t += delta
	var p := target.render_focus - Vector3.UP * 0.9
	# Use travel across the snow so a pop or a steep descent cannot pump the zoom.
	var vflat := Vector3(target.vel.x, 0, target.vel.z)
	var spd := vflat.length()
	match mode:
		Mode.CHASE:
			var hdir := Vector3(sin(target.yaw), 0, cos(target.yaw))
			if target.riding_switch:
				hdir = -hdir
			var want := _dir
			if spd > 1.0:
				want = vflat.normalized()
				if target.grounded:
					var steer := 0.2 * (1.0 - maxf(absf(target.butter), target.brake_s))
					want = want.lerp(hdir, steer).normalized()
			elif target.grounded and absf(target.butter) < 0.3:
				want = hdir
			# Stay level and follow travel, not a slow spin, switch or rail pose.
			var turn := _dir.signed_angle_to(want, Vector3.UP) * (1.0 - exp(-4.0 * delta))
			_dir = _dir.rotated(Vector3.UP, clampf(turn, -2.0 * delta, 2.0 * delta)).normalized()
			var desired := _desired_chase(spd)
			var follow := 11.0
			var lt := target.render_focus + _dir * 3.0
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
	if mode == Mode.CHASE and not target.is_crashed:
		_frame_chase(delta, spd)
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
	var target_fov := 55.0 if mode == Mode.ORBIT else _chase_fov(spd)
	fov = lerpf(fov, target_fov, 1.0 - exp(-3.0 * delta))


func add_trauma(a: float) -> void:
	trauma = clampf(trauma + a, 0.0, 1.0)
