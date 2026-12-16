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
	root.add_child(game)
	game.set_process(false)
	game.skier.assist = 0
	game.autopilot = true
	for hz in [30, 60, 144]:
		_test_landing(hz)
	_test_slow_spin()
	game.free()
	print("Camera framing ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)


func _test_landing(hz: int) -> void:
	# Play the XL kicker from the run-in. Start without recording a replay.
	game._reset_run()
	game.game_t = 0.0
	game.auto_speed = 16.0
	var skier := game.skier
	var cam := game.cam
	var t := game.terrain
	skier.respawn(t.course_point(868.0), atan2(t.center_slope(868.0), 1.0), game.auto_speed)
	game._start_countdown()
	game.state = Game.State.RACE
	skier.controls = true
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
