extends SceneTree
## godot --headless --path ski_game --script res://tests/pad_handoff.gd
## Synthetic devices through the real scene. No attached controller is required.

const Game = preload("res://scripts/main.gd")
var game: Game = preload("res://main.tscn").instantiate()
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _send(event: InputEvent) -> void:
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _button(id: int, button: JoyButton, down := true) -> void:
	var event := InputEventJoypadButton.new()
	event.device = id
	event.button_index = button
	event.pressed = down
	_send(event)


func _tap(id: int, button: JoyButton) -> void:
	_button(id, button)
	_button(id, button, false)


func _axis(id: int, axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = id
	event.axis = axis
	event.axis_value = value
	_send(event)


func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = down
	_send(event)


func _run() -> void:
	root.add_child(game)
	game.set_process(false)
	_axis(0, JOY_AXIS_RIGHT_X, 0.08)  # Idle pad in the first slot.
	_tap(3, JOY_BUTTON_A)
	_check(game.state == Game.State.COUNTDOWN, "A on a nonzero pad did not start Park")
	if game.state == Game.State.COUNTDOWN:
		_test_run(3)
		_tap(3, JOY_BUTTON_BACK)
		_check(game.state == Game.State.TITLE, "Back did not return to the title")
		_tap(2, JOY_BUTTON_RIGHT_SHOULDER)
		while game._switching:
			await process_frame
		_check(game.mode == Game.Mode.RACE, "Could not change modes on a different pad")
		_tap(2, JOY_BUTTON_START)
		_check(game.state == Game.State.COUNTDOWN, "Start did not start Race")
		if game.state == Game.State.COUNTDOWN:
			_test_run(2)
	game._rec = null
	game.free()
	print("Summit Line pad handoff ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)


func _test_run(id: int) -> void:
	var s := game.skier
	for frame in 180:
		game._process(1.0 / 60.0)
	_check(game.state == Game.State.RACE and s.grounded, "Countdown failed")
	_axis(id, JOY_AXIS_LEFT_X, 0.9)
	_axis(id, JOY_AXIS_RIGHT_X, -0.7)
	_axis(id, JOY_AXIS_TRIGGER_LEFT, 1.0)
	_axis(id, JOY_AXIS_TRIGGER_RIGHT, 0.5)
	_button(id, JOY_BUTTON_LEFT_SHOULDER)
	_axis(0, JOY_AXIS_LEFT_X, -1.0)
	_button(0, JOY_BUTTON_B)
	_tap(0, JOY_BUTTON_START)
	for tick in 100:
		game._tick(Game.SUBSTEP)
	_check(not game.paused and s.in_brake == 0.0 and s.in_lx > 0.84 and s.in_rx < -0.5,
			"Inactive pad interfered with the run")
	_check(s.in_grab_l and is_equal_approx(s.in_tuck, 0.44 / 0.94) and s.pop_charge > 0.98,
			"Grab, analog trigger response or pop did not survive pad selection")
	Input.joy_connection_changed.emit(0, false)
	_check(not game.paused, "Losing the inactive pad paused a live run")
	Input.joy_connection_changed.emit(id, false)
	var frozen := game._run_tick
	game._process(0.1)
	_check(game.paused and game.hud.pause_box.visible and game._run_tick == frozen,
			"Losing the active pad did not pause the run")
	Input.joy_connection_changed.emit(id, true)
	_axis(0, JOY_AXIS_RIGHT_X, 0.9)  # A different pad cannot steal resume.
	game._process(0.1)
	_check(game.paused and game._run_tick == frozen, "Reconnect auto-resumed the run")
	_tap(id, JOY_BUTTON_START)
	game._process(1.0 / 60.0)
	_check(not game.paused and s.grounded and s.pop_charge == 0.0 and not s.in_grab_l and s.in_tuck == 0.0,
			"Reused device ID inherited a held control or fired a phantom jump")
	_check(s.in_lx == 0.0 and s.in_rx == 0.0, "Old steering survived the disconnect")
	_tap(id, JOY_BUTTON_START)
	_check(game.paused, "Active pad did not pause")
	_key(KEY_ESCAPE, true)
	_key(KEY_ESCAPE, false)
	_check(not game.paused, "Keyboard could not resume a pad pause")
	_axis(id, JOY_AXIS_LEFT_X, 1.0)
	_key(KEY_A, true)
	for tick in 60:
		game._tick(Game.SUBSTEP)
	_check(s.in_lx < -0.98, "Keyboard could not take over from an off-center stick")
	Input.joy_connection_changed.emit(id, false)
	_check(not game.paused, "Unplugging while skiing on the keyboard interrupted gameplay")
	_key(KEY_A, false)
	Input.joy_connection_changed.emit(id, true)
	_axis(id, JOY_AXIS_LEFT_Y, -0.8)
	for tick in 60:
		game._tick(Game.SUBSTEP)
	_check(absf(s.in_lx) < 0.01 and s.in_ly > 0.68, "Reconnected stick did not steer from neutral")
	_button(id, JOY_BUTTON_A)
	_axis(id, JOY_AXIS_TRIGGER_LEFT, 1.0)
	for tick in 30:
		game._tick(Game.SUBSTEP)
	_axis(id, JOY_AXIS_TRIGGER_LEFT, 0.0)
	game._tick(Game.SUBSTEP)
	_check(s.grounded and s.pop_charge > 0.25, "LT release fired while A was still down")
	_button(id, JOY_BUTTON_A, false)
	game._tick(Game.SUBSTEP)
	_check(s.airborne, "A stopped working after reconnect")
	var live := [s.pos, s.vel, s.body_basis, s.ang_mom, s.pop_charge]
	var replay := game._rec
	game._rec = null  # Do not overwrite last.replay.
	game.start_replay(replay)
	Input.joy_connection_changed.emit(id, false)
	_check(not game.paused, "A device change interrupted playback")
	for tick in replay.length:
		game._tick(Game.SUBSTEP)
	_check([s.pos, s.vel, s.body_basis, s.ang_mom, s.pop_charge] == live,
			"Replay did not reproduce the mid-charge disconnect")
	Input.joy_connection_changed.emit(id, true)
