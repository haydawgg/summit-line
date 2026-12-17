extends SceneTree
## godot --headless --path ski_game --script res://tests/live_controls.gd
## Exercise InputMap and the live input path, not the autopilot or raw skier fields.

const Game = preload("res://scripts/main.gd")
var game: Game = preload("res://main.tscn").instantiate()
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _axis(axis: JoyAxis, strength: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = strength
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _run() -> void:
	root.add_child(game)
	game.set_process(false)
	_test_radial_input()
	_key(KEY_ENTER, true)
	_key(KEY_ENTER, false)
	_test_drop()
	_test_park_lip()
	_key(KEY_BACKSPACE, true)
	_key(KEY_BACKSPACE, false)
	_key(KEY_TAB, true)
	_key(KEY_TAB, false)
	while game._switching:
		await process_frame
	_check(game.mode == Game.Mode.RACE, "Did not enter race mode")
	_key(KEY_SPACE, true)
	_test_drop()
	_key(KEY_SPACE, false)
	game._tick(Game.SUBSTEP)
	_check(game.skier.grounded, "Holding Start through countdown produced a pop")
	_test_race_release()
	game._rec = null  # Never overwrite the player's last replay.
	game.free()
	print("Summit Line live controls ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)


func _test_drop() -> void:
	for frame in 180:
		game._process(1.0 / 60.0)
	_check(game.state == Game.State.RACE and game.skier.grounded, "Countdown did not start live skiing")


func _test_radial_input() -> void:
	var s := game.skier
	for v in [Vector2(0.07, -0.07), Vector2(0.10, 0.0), Vector2(0.14, 0.0),
			Vector2(0.42, -0.31), Vector2(-0.6, 0.8), Vector2.ZERO]:
		_axis(JOY_AXIS_LEFT_X, v.x)
		_axis(JOY_AXIS_LEFT_Y, -v.y)
		_axis(JOY_AXIS_RIGHT_X, -v.x)
		_axis(JOY_AXIS_RIGHT_Y, v.y)
		game._read_controls(1.0)  # Let smoothing settle.
		var legs := Vector2(s.in_lx, s.in_ly)
		var upper := Vector2(s.in_rx, s.in_ry)
		if v.length() < 0.101:
			_check(legs == Vector2.ZERO and upper == Vector2.ZERO, "Stick drift escaped the radial zone")
		_check(legs.distance_to(Game.shape_stick(v, Game.STICK_DEAD_LEG)) < 0.00001,
				"Lower stick has a second dead zone at %s" % v)
		_check(upper.distance_to(Game.shape_stick(-v, Game.STICK_DEAD_UPPER)) < 0.00001,
				"Upper stick lost magnitude or direction at %s" % v)


func _test_park_lip() -> void:
	var s := game.skier
	var lip := float(game._next_feature().lip)
	for tick in 3200:
		if s.pos.z >= lip - 12.0:
			break
		game._tick(Game.SUBSTEP)
	_key(KEY_RIGHT, true)
	_key(KEY_SPACE, true)
	for tick in 480:
		if s.pos.z >= lip - 0.5:
			break
		game._tick(Game.SUBSTEP)
	_check(s.grounded and absf(lip - s.pos.z) < 0.6 and s.wind > 0.98 and s.pop_charge > 0.98,
			"Keyboard did not charge on approach to first park lip")
	_key(KEY_RIGHT, false)
	_key(KEY_SPACE, false)
	game._tick(Game.SUBSTEP)
	_check(s.airborne and s._jump.coil == 0.0 and s._jump.spin_q > 0.97,
			"Releasing spin and pop together left a held twist at takeoff")
	var live := [s.pos, s.vel, s.body_basis, s.ang_mom]
	var replay := game._rec
	game._rec = null
	game.start_replay(replay)
	for tick in replay.length:
		game._tick(Game.SUBSTEP)
	_check([s.pos, s.vel, s.body_basis, s.ang_mom] == live, "Playback changed the live launch")


func _test_race_release() -> void:
	var s := game.skier
	_key(KEY_A, true)
	for tick in 30:
		game._tick(Game.SUBSTEP)
	_key(KEY_A, false)
	game._tick(Game.SUBSTEP)
	_check(s.in_lx < -0.5 and s.wind == 0.0 and s.grounded, "Steering release snapped or fired a spin")
	_axis(JOY_AXIS_RIGHT_X, -1.0)
	_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
	for tick in 100:
		game._tick(Game.SUBSTEP)
	_axis(JOY_AXIS_RIGHT_X, 0.0)
	game._tick(Game.SUBSTEP)
	_check(s.grounded and s._spin_fire < -0.97 and s.pop_charge > 0.98,
			"Neutral stick did not release the coil on the first tick, independently of LT")
	for tick in 32:
		game._tick(Game.SUBSTEP)
	_check(absf(s._spin_fire) < 0.8, "Early release did not leak charge")
	_axis(JOY_AXIS_RIGHT_X, 0.6)
	for tick in 100:
		game._tick(Game.SUBSTEP)
	_axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	game._tick(Game.SUBSTEP)
	_check(s.airborne and s._jump.coil > 0.35 and s._jump.spin_q == 0.0,
			"LT release auto-fired a deliberately held partial spin")
	_axis(JOY_AXIS_RIGHT_X, 0.0)
	var held := s.in_rx
	game._tick(Game.SUBSTEP)
	_check(s.in_rx > 0.0 and s.in_rx < held, "In-air spotting lost its smooth release")
