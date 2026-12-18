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
var first_line := false
var frame_offset := 0.0
var fixed_from := Vector3.ZERO
var fixed_to := Vector3.ZERO
var _look := Vector3.ZERO
var _dir := Vector3.BACK
var _travel_dir := Vector3.BACK
var _prev_vel := Vector3.ZERO
var _prev_boom := Vector3.ZERO
var _rail_close := 0.0
var _pitch := 0.0
# Landing dip: the lens rides a damped spring that a touchdown knocks
# downward, so the impact reads as weight rather than only as shake.
var _dip := 0.0
var _dip_v := 0.0
const DIP_STIFF := 160.0
const DIP_DAMP := 17.0
const DIP_MAX := 0.2
var _noise := FastNoiseLite.new()
var _t := 0.0


func _ready() -> void:
	_noise.frequency = 1.0
	near = 0.05
	far = 40000.0
	fov = 66.0


func snap() -> void:
	trauma = 0.0
	_dip = 0.0
	_dip_v = 0.0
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
	_travel_dir = _dir
	_prev_vel = Vector3(target.vel.x, 0.0, target.vel.z)
	_rail_close = 0.0
	var spd := _prev_vel.length()
	fov = _chase_fov(spd)
	global_position = _desired_chase(spd)
	_prev_boom = global_position
	_frame_chase(0.0, spd, true)
	look_at(_look, Vector3.UP)


## Only called when composing a fixed preview or resizing its viewport. Keep the
## authored shot if it fits; otherwise dolly back along its existing sightline.
func fit_fixed_span(a: Vector3, b: Vector3, margin: float) -> void:
	update_cam(0.0)
	var half_width := get_viewport().get_visible_rect().size.x * 0.5
	var usable := maxf(1.0, half_width - margin)
	var back := 0.0
	for point: Vector3 in [a, b]:
		var offset := absf(unproject_position(point).x - half_width)
		# Perspective offset scales inversely with eye-space depth.
		var depth := -to_local(point).z
		back = maxf(back, depth * (offset / usable - 1.0))
	if back > 0.0:
		fixed_from = global_position + global_basis.z * back
		update_cam(0.0)


func _chase_fov(spd: float) -> float:
	return 64.0 + clampf((spd - 8.0) / 32.0, 0.0, 1.0) * 14.0


func _desired_chase(spd: float) -> Vector3:
	if target.is_crashed:
		var slide := target.render_focus - _dir * 5.8 + Vector3.UP * 2.0
		slide.y = maxf(slide.y, terrain.height(slide.x, slide.z) + 1.5)
		return slide
	var k := clampf(spd / 35.0, 0.0, 1.0)
	var dist := lerpf(6.2, 7.2, k) if park else lerpf(5.3, 6.3, k)
	# Bring the balance and switch-up poses closer without punching the lens.
	dist -= _rail_close * 0.9
	var d := target.render_focus - _dir * dist
	# Ride above the uphill snow even on a steep pitch; on takeoff let
	# the boom leave the ground with the rider instead of diving behind.
	d.y = maxf(d.y + 2.1, terrain.height(d.x, d.z) + 2.75)
	if park and first_line:
		# The start roll and the S runout briefly hide the next target
		# behind snow. Float above those two crests, settling back to the
		# normal close view for takeoff and the slide. Never aim for a lane.
		var z := target.render_focus.z
		var lip: float = terrain.features[0].lip
		var entry: Vector3 = terrain.rails[0].a
		var start := smoothstep(55.0, 85.0, lip - z)
		var transfer := smoothstep(10.0, 24.0, z - lip) * smoothstep(0.0, 10.0, entry.z - z)
		d.y += 0.8 * (start + transfer)
	return d


func _frame_chase(delta: float, spd: float, reset := false) -> void:
	# Compose between the rider and the snow about a second ahead. Keep
	# the skier below centre on a run-in, then make room below the skis
	# when the landing falls away. No flight prediction or body rotation.
	var rider := target.render_focus
	var to_rider := rider - global_position
	var body_pitch := atan2(to_rider.y, Vector2(to_rider.x, to_rider.z).length())
	var wanted := body_pitch
	if not target.is_crashed:
		var lead := clampf(spd * 1.1, 16.0, 26.0)
		var line := rider + _dir * lead
		line.y = terrain.height(line.x, line.z)
		var to_line := line - global_position
		var line_pitch := atan2(to_line.y, Vector2(to_line.x, to_line.z).length())
		wanted = clampf(line_pitch + deg_to_rad(7.0),
				body_pitch - deg_to_rad(8.0), body_pitch + deg_to_rad(8.0))
	if reset:
		_pitch = wanted
	else:
		var eased := lerpf(_pitch, wanted, 1.0 - exp(-5.0 * delta))
		_pitch = move_toward(_pitch, eased, deg_to_rad(23.0) * delta)
	# Keep the aim a few metres beyond the rider for cuts to crash/orbit.
	_look = global_position + (_dir + Vector3.UP * tan(_pitch)) * 10.0


func _follow_travel(velocity: Vector3, delta: float) -> void:
	# Measure travel over the frame, not ski yaw. At a hockey stop or
	# during a slow butter the feet can rotate under a stationary rider.
	var travel := _prev_vel.lerp(velocity, 0.5)
	_prev_vel = velocity
	var press := absf(target.butter) if target.grounded else 0.0
	var weight := smoothstep(0.5, 4.0, travel.length() - 3.5 * press)
	var ease := 1.0 - exp(-10.0 * delta)
	var before := _travel_dir
	if weight > 0.0:
		var turn := _travel_dir.signed_angle_to(travel.normalized(), Vector3.UP)
		var limit := deg_to_rad(72.0) * delta
		turn = clampf(turn * ease, -limit, limit) * weight
		_travel_dir = _travel_dir.rotated(Vector3.UP, turn).normalized()
	# Ease into sudden changes (fence ricochets, rail locks). The aim
	# turns a beat before the boom, leaving room to see into a carve.
	var mid := (before + _travel_dir).normalized()
	_dir = _dir.lerp(mid, ease).normalized()


func update_cam(delta: float) -> void:
	_t += delta
	var p := target.render_focus - Vector3.UP * 0.9
	# Use travel across the snow so a pop or a steep descent cannot pump the zoom.
	var vflat := Vector3(target.vel.x, 0, target.vel.z)
	var spd := vflat.length()
	match mode:
		Mode.CHASE:
			# On impact the velocity belongs to the tumbling pelvis. Keep
			# the approach heading and follow the slide without orbiting it.
			if not target.is_crashed:
				_follow_travel(vflat, delta)
				_rail_close = lerpf(_rail_close, 1.0 if target.on_rail else 0.0, 1.0 - exp(-5.0 * delta))
			var desired := _desired_chase(spd)
			# Follow the midpoint rather than the end of each frame. Otherwise
			# a 30 Hz view sits noticeably closer to a moving rider than 144 Hz.
			var mid := _prev_boom.lerp(desired, 0.5)
			_prev_boom = desired
			var follow := 6.0 if target.is_crashed else 11.0
			global_position = global_position.lerp(mid, 1.0 - exp(-follow * delta))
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
	if mode == Mode.CHASE:
		_frame_chase(delta, spd)
	look_at(_look, Vector3.UP)

	trauma = move_toward(trauma, 0.0, delta * 1.4)
	_advance_dip(delta)
	if mode == Mode.FIXED:
		fov = 64.0
		h_offset = 0.0
		v_offset = 0.0
		return
	var shake := trauma * trauma * 0.3 + clampf((spd - 22.0) / 25.0, 0.0, 1.0) * 0.012
	h_offset = _noise.get_noise_2d(_t * 22.0, 0.0) * shake + frame_offset
	v_offset = _noise.get_noise_2d(0.0, _t * 22.0) * shake + (_dip if mode == Mode.CHASE else 0.0)
	var target_fov := 55.0 if mode == Mode.ORBIT else _chase_fov(spd)
	var zoom := 1.0 if mode == Mode.CHASE and target.is_crashed else 3.0
	fov = lerpf(fov, target_fov, 1.0 - exp(-zoom * delta))


func add_trauma(a: float) -> void:
	trauma = clampf(trauma + a, 0.0, 1.0)


## Knock the lens down on a touchdown. impact is the landing speed into the
## snow (m/s); soft landings barely move it, hard ones sink it about 0.12 m.
func land_dip(impact: float) -> void:
	var k := clampf((impact - 1.5) / 10.0, 0.0, 1.0)
	_dip_v = minf(_dip_v, -3.6 * k)


func _advance_dip(delta: float) -> void:
	# Substep so the spring settles the same at 30 Hz as at 144 Hz.
	var left := delta
	while left > 0.0:
		var h := minf(left, 1.0 / 240.0)
		_dip_v += (-_dip * DIP_STIFF - _dip_v * DIP_DAMP) * h
		_dip = clampf(_dip + _dip_v * h, -DIP_MAX, DIP_MAX)
		left -= h
