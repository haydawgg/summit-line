extends SceneTree
## Run with godot --headless --path ski_game --script res://tests/camera_framing.gd

const Game = preload("res://scripts/main.gd")
var game := Game.new()
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _run() -> void:
	root.size = Vector2i(1600, 900)  # Headless otherwise defaults to a square viewport.
	root.add_child(game)
	game.set_process(false)
	game.skier.assist = 0
	game.autopilot = true
	var reference: Array[Transform3D] = []
	for hz in [30, 60, 144]:
		_test_landing(hz)
		_test_carve(hz, reference)
	_test_box()
	game.autopilot = false
	_test_stop()
	_test_fence()
	_test_slow_spin()
	game.free()
	print("Camera framing ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)


func _test_landing(hz: int) -> void:
	# Play the XL kicker from the run-in. Start without recording a replay.
	_start_chase(868.0, 0.0, 16.0, atan2(game.terrain.center_slope(868.0), 1.0))
	var skier := game.skier
	var cam := game.cam
	_check(cam.fov >= 64.0, "Chase inherited the title lens")
	var frames := []
	var pitch := cam.rotation_degrees.x
	var peak_rate := 0.0
	var rider_in_frame := true
	var size := root.get_visible_rect().size
	for i in 7 * hz:
		game._process(1.0 / hz)
		peak_rate = maxf(peak_rate, absf(cam.rotation_degrees.x - pitch) * hz)
		pitch = cam.rotation_degrees.x
		if skier.airborne:
			frames.append([cam.global_transform, cam.fov])
			var p := cam.unproject_position(skier.render_focus) / size
			rider_in_frame = rider_in_frame and absf(p.x - 0.5) < 0.2 and p.y > 0.3 and p.y < 0.75
		elif not frames.is_empty():
			break
	_check(skier.grounded and not frames.is_empty(), "XL test did not land at %d Hz" % hz)
	_check(rider_in_frame, "Rider near screen edge at %d Hz" % hz)
	_check(peak_rate < 25.0, "Chase pitched %.1f deg/s at %d Hz" % [peak_rate, hz])
	# Check the actual touchdown against each previous view, not a guessed landing.
	var lowest := 0.0
	var in_view := true
	for frame in frames:
		cam.global_transform = frame[0]
		cam.fov = frame[1]
		var p := cam.unproject_position(skier.pos) / size
		in_view = in_view and not cam.is_position_behind(skier.pos) and Rect2(0, 0, 1, 1).has_point(p)
		lowest = maxf(lowest, p.y)
	_check(in_view, "Touchdown left the frame at %d Hz" % hz)
	_check(lowest < 0.82, "Landing too low (%.1f%%) at %d Hz" % [lowest * 100.0, hz])


func _test_slow_spin() -> void:
	var skier := game.skier
	var cam := game.cam
	skier.respawn(game.terrain.course_point(60.0), 0.0, 0.5)
	cam.snap()
	skier.state = Skier.St.AIR
	skier.vel = Vector3(0.0, 18.0, 0.5)
	skier.speed = skier.vel.length()
	var forward := -cam.global_basis.z
	var lens := cam.fov
	var aligned := true
	for i in 60:
		skier.yaw += TAU / 60.0
		cam.update_cam(1.0 / 60.0)
		aligned = aligned and forward.dot(-cam.global_basis.z) > 0.999
	_check(aligned, "Chase followed a slow aerial spin")
	_check(is_equal_approx(lens, cam.fov), "Vertical speed changed the zoom")

	# As the spin slows on a press, even the velocity can rotate with the tips.
	skier.state = Skier.St.GROUND
	skier.butter = 1.0
	for i in 60:
		skier.yaw += TAU / 60.0
		skier.vel = Vector3(sin(skier.yaw), 0.0, cos(skier.yaw)) * 2.0
		cam.update_cam(1.0 / 60.0)
		aligned = aligned and forward.dot(-cam.global_basis.z) > 0.999
	_check(aligned, "Chase followed a slow butter")


func _start_chase(z: float, lane: float, speed: float, yaw: float) -> void:
	game._reset_run()
	game.game_t = 0.0
	game.spawn_switch = false
	game.auto_speed = speed
	game.auto_lane = lane
	game.skier.respawn(game.terrain.course_point(z, lane), yaw, speed)
	game._start_countdown()
	game.state = Game.State.RACE
	game.skier.controls = true


func _heading() -> Vector3:
	var forward := -game.cam.global_basis.z
	return Vector3(forward.x, 0.0, forward.z).normalized()


func _test_carve(hz: int, reference: Array[Transform3D]) -> void:
	_start_chase(25.0, 0.0, 16.0, atan2(game.terrain.center_slope(25.0), 1.0))
	game.auto_trick = {"weave": 3.0}
	var cam := game.cam
	var worst_lag := 0.0
	for i in 4 * hz:
		game._process(1.0 / hz)
		var v := game.skier.vel
		worst_lag = maxf(worst_lag, _heading().angle_to(Vector3(v.x, 0, v.z)))
		# Sample the same moments in a series of linked turns at each cadence.
		if (i + 1) % hz == 0:
			if hz == 30:
				reference.append(cam.global_transform)
			else:
				var frame := reference[floori(float(i) / hz)]
				_check(frame.origin.distance_to(cam.global_position) < 0.08
						and frame.basis.z.angle_to(cam.global_basis.z) < deg_to_rad(0.6),
						"Chase depends on frame rate at %d Hz" % hz)
	game.auto_trick = {}
	_check(worst_lag < deg_to_rad(14.0), "Lost the carve line at %d Hz" % hz)


func _test_box() -> void:
	# Ride onto the mega box. The camera should move closer, not spin with
	# the switch-up, then open back out for the runout.
	_start_chase(795.0, -11.0, 10.0, atan2(game.terrain.center_slope(795.0), 1.0))
	var skier := game.skier
	var cam := game.cam
	var forward := _heading()
	var approach := 0.0
	var slide := 0.0
	var visible := true
	for i in 240:
		game._process(1.0 / 60.0)
		visible = visible and cam.is_position_in_frustum(skier.render_focus)
		if skier.on_rail:
			visible = visible and forward.dot(_heading()) > 0.99
		if i == 59:
			approach = cam.global_position.distance_to(skier.render_focus)
		if i == 119 and skier.on_rail:
			slide = cam.global_position.distance_to(skier.render_focus)
			skier._rail_switchup()
	var runout := cam.global_position.distance_to(skier.render_focus)
	_check(visible and slide > 0.0 and skier.grounded, "Lost the box, switch-up or exit")
	_check(slide < minf(approach, runout) - 0.5, "No close framing on the box")
	game.auto_lane = 0.0


func _test_stop() -> void:
	_start_chase(25.0, 0.0, 16.0, 0.0)
	var forward := _heading()
	Input.action_press("brake")
	for i in 240:
		game._process(1.0 / 60.0)
	Input.action_release("brake")
	_check(game.skier.speed == 0.0, "Stop fixture did not stop")
	_check(forward.angle_to(_heading()) < deg_to_rad(12.0), "Chase turned sideways at a hockey stop")


func _test_fence() -> void:
	# The glancing impact reverses lateral travel in a single tick.
	_start_chase(25.0, game.terrain.half_width(25.0) - 3.5, 16.0, 0.55)
	var previous := _heading()
	var peak := 0.0
	for i in 120:
		game._process(1.0 / 60.0)
		var heading := _heading()
		peak = maxf(peak, previous.angle_to(heading) * 60.0)
		previous = heading
	_check(game.skier.grounded and game.skier.vel.x < 0.0 and _heading().x < 0.0, "Lost the fence exit")
	_check(peak < deg_to_rad(78.0), "Camera whipped on fence impact")
