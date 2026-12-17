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
	_test_first_line()
	_test_box()
	game.autopilot = false
	_test_stop()
	_test_fence()
	_test_slow_spin()
	for hz in [30, 60, 144]:
		_test_tumble(hz, false)
		_test_tumble(hz, true)
	game.free()
	print("Camera framing ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)


func _test_first_line() -> void:
	# An in-frame point can still be behind the crest. Check actual snow
	# between the chase eye and each mark from the start and S runout.
	var cam := game.cam
	for start in [Vector2(Game.START_Z, 0.0), Vector2(121.0, -2.4)]:
		_start_chase(start.x, start.y, 10.0, 0.0)
		var normal := cam.global_transform
		cam.first_line = true
		cam.snap()
		var mark: Vector3 = game.terrain.rails[0].a
		if start.x == Game.START_Z:
			mark = game.terrain.course_point(game.terrain.features[0].lip)
		var clear := cam.is_position_in_frustum(mark)
		var steps := ceili(cam.global_position.distance_to(mark) * 4.0)
		for i in steps:
			var p := cam.global_position.lerp(mark, float(i) / steps)
			clear = clear and p.y > game.terrain.height(p.x, p.z)
		_check(clear, "First Line takeoff or ride-on hidden behind snow at %.1f" % start.x)
		cam.first_line = false
		cam.snap()
		_check(cam.global_transform.is_equal_approx(normal), "Practice lift leaked into Park")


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


func _test_tumble(hz: int, overshoot: bool) -> void:
	# Bail over the XL landing, or hit the fence hard enough to reverse
	# direction. The camera should follow the slide, not the pelvis spin.
	if overshoot:
		_start_chase(883.0, 0.0, 22.0, atan2(game.terrain.center_slope(883.0), 1.0))
	else:
		_start_chase(25.0, game.terrain.half_width(25.0) - 3.5, 18.0, 1.15)
	var cam := game.cam
	var skier := game.skier
	var size := root.get_visible_rect().size
	var safe := Rect2(0.15, 0.15, 0.7, 0.7)
	var approach := _heading()
	var visible := true
	var turn := 0.0
	var rate := 0.0
	var zoom := 0.0
	var frames := 0
	for i in 7 * hz:
		var forward := -cam.global_basis.z
		var lens := cam.fov
		game._process(1.0 / hz)
		if not skier.is_crashed:
			if frames > 0:
				break
			approach = _heading()
			continue
		frames += 1
		turn = maxf(turn, approach.angle_to(_heading()))
		rate = maxf(rate, forward.angle_to(-cam.global_basis.z) * hz)
		zoom = maxf(zoom, absf(cam.fov - lens) * hz)
		for point in [Skier.R_HEAD, Skier.R_PELVIS, Skier.R_ANK_L, Skier.R_ANK_R]:
			var p := skier.rag_p[point]
			visible = visible and not cam.is_position_behind(p) and safe.has_point(cam.unproject_position(p) / size)
		if frames >= 2 * hz:
			break
	var label := "%s at %d Hz" % ["XL tumble" if overshoot else "Fence tumble", hz]
	_check(frames >= hz, label + ": missing fall")
	_check(visible, label + ": lost rider")
	_check(turn < deg_to_rad(3.0), label + ": orbited the slide")
	_check(rate < deg_to_rad(25.0) and zoom < 7.0, label + ": abrupt change of angle or zoom")
	game._respawn()
	_check(_heading().dot(game.terrain.course_dir(skier.pos.z)) > 0.999, label + ": stale heading on respawn")
