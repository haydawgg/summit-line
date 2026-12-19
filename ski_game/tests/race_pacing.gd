extends SceneTree
## godot --headless --path ski_game --script res://tests/race_pacing.gd
## Keep this test out of the player's preferences and last replay.

const Game = preload("res://scripts/main.gd")


class Session extends Game:
	var writes := 0

	func _load_best() -> void:
		best_time = 90.0  # A pre-pace record, with no matching gate data.

	func _checkpoint_progress() -> void:
		pass  # Direct suite runs must not write test stats to the player profile.

	func _save_config() -> void:
		writes += 1


var game := Session.new()
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		push_error(what)
		failed = true


func _test_splits() -> void:
	var p := RacePace.new()
	for invalid in [null, "bad", PackedFloat64Array([1, 2]), PackedFloat64Array([1, NAN, 3, 4, 5])]:
		p.load_best(invalid)
		p.begin(4)
		_check(p.target.is_empty(), "Accepted malformed or incompatible reference")
	p.cross(2, true, 100)
	_check(not p.finish(120, true) and p.splits.is_empty(), "Accepted a partial run")
	for i in 4:
		p.cross(i, true, (i + 1) * 10.0)
	_check(p.finish(45, true) and p.target.is_empty(), "Compared a first run to itself")
	p.begin(4)
	for i in 4:
		# One two-second miss in S2, one second trick credit in S3.
		p.cross(i, i != 1, [10, 22, 31, 41][i])
	_check(not p.finish(46, true), "Slower run replaced the best")
	var rows := p.sectors()
	_check(rows.size() == 4, "Missing sectors")
	if rows.size() == 4:
		_check(rows[1].missed == 1 and rows[1].gap == 2, "Missing gate penalty")
		_check(rows[2].missed == 0 and rows[2].gap == -1, "Credits leaked between sectors")
		_check(rows[3].time == 15 and rows[3].gap == 0, "Missing run-out")
	p.begin(4)
	for i in 4:
		p.cross(i, true, (i + 1) * 10.0)
	_check(p.finish(42, true) and p.target[-1] == 45 and p.best[-1] == 42, "New best moved comparison")
	_check(RacePace.signed_time(-0.004) == "0.00" and Hud.fmt_time(59.999) == "1:00.00", "Bad time rounding")


func _test_approach() -> void:
	var normal := Vector3(0.6, 0.0, 0.8)
	var right := normal.cross(Vector3.UP)
	var gate := {"center": Vector3(45, 12, 100), "forward": normal}
	var start: Vector3 = gate.center - normal * 40.0 + right * 5.0
	var cue := RacePace.approach(gate, start, normal * 20 - right * 3 + Vector3.DOWN * 7)
	_check(cue.is_equal_approx(Vector2(40, -1)), "Projected the wrong side on a tilted gate")
	_check(is_nan(RacePace.approach(gate, start, -normal).y), "False projection when travelling away")


func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()


func _pad(button: JoyButton) -> void:
	for down in [true, false]:
		var event := InputEventJoypadButton.new()
		event.device = 4
		event.button_index = button
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()


func _run() -> void:
	_test_splits()
	_test_approach()
	root.size = Vector2i(1600, 900)
	game.mode = Game.Mode.RACE
	root.add_child(game)
	game.set_process(false)
	var hud := game.hud
	await process_frame
	await process_frame
	_check(hud.mode_desc.get_minimum_size().x <= 900.0 and hud.mode_tips.get_minimum_size().x <= 900.0,
			"Race title instructions too wide")
	_pad(JOY_BUTTON_A)
	game._process(0.05)
	_check(hud.race_panel.show_line and hud.race_box.visible, "No live sightline")
	_key(KEY_H)
	game._process(0.05)
	_check(not hud.race_panel.show_line and hud.race_box.visible, "H hid timing or left hints on")
	_pad(JOY_BUTTON_RIGHT_STICK)
	game._process(0.05)
	_check(hud.race_panel.show_line, "R3 did not restore hints")
	# A full run with the real 240 Hz scoring path; playback must match every
	# crossing and cannot take the user's record, even with a faster time.
	game.autopilot = true
	game.best_time = 250.0
	for i in 30000:
		game._tick(Game.SUBSTEP)
		if game.state == Game.State.FINISHED:
			break
	var recorded := game.last_replay
	_check(recorded != null and recorded.length == game._run_tick and game._rec == null,
			"Slalom replay did not seal on the finish tick")
	var splits := game.pace.splits.duplicate()
	_check(splits.size() == 37 and game.gates_passed == 36, "Incomplete slalom")
	_check(game.best_time == 250 and game.pace.best.is_empty(), "Autopilot took a record")
	game.autopilot = false
	if recorded != null:
		game.start_replay(recorded)
		for i in recorded.length:
			game._tick(Game.SUBSTEP)
		_check(game.pace.splits == splits, "Replay diverged from the recorded gate times")
		_check(game.best_time == 250 and game.pace.best.is_empty(), "Replay took a record")
		game._reset_run()
		game._enter_title()
	# Simulate a live crossing of all gates, missing gate 2, and a credit in S2.
	game.best_time = 90.0
	_key(KEY_SPACE)
	game._go()
	for i in game.course.gates.size():
		var gate := game.course.gates[i]
		var line: Vector3 = gate.center
		var normal: Vector3 = gate.forward
		if i == 1:
			line += normal.cross(Vector3.UP) * (RacePace.HALF_WINDOW + 0.1)
		if i == 10:
			game.bonus = 1.0
		game.race_time = (i + 1) * 3.0
		game.skier.pos = line + normal
		game._race_logic(Game.SUBSTEP, line - normal)
	game.race_time = 111.0
	game._finish()
	game._rec = null
	_check(game.gates_missed == 1 and game.pace.splits[1] == 8, "Gate miss not timed after penalty")
	_check(game.pace.splits[10] == 34, "Gate not timed after trick credit")
	_check(game.best_time == 90 and game.pace.best[-1] == 112, "Legacy record lost")
	_check(game.writes == 3, "Expected two hint toggles and one pace save")
	await process_frame
	await process_frame
	_check(hud.finish_box.visible and not hud.race_box.visible, "Race feedback over results")
	_check(Rect2(0, 0, 1600, 900).encloses(hud.finish_box.get_global_rect()), "Clipped sector results")
	game.orbit_t = 1.0
	_pad(JOY_BUTTON_A)
	game._process(0.05)
	_check(game.pace.target[-1] == 112 and game.pace.splits.is_empty(), "Bad retry target")
	_check(not hud.finish_box.visible and hud.race_box.visible and game.next_gate == 0, "Stale finish on retry")
	_key(KEY_BACKSPACE)
	_key(KEY_TAB)
	while game._switching:
		await process_frame
	_key(KEY_SPACE)
	_check(game.mode == Game.Mode.PARK and not hud.race_box.visible, "Race HUD leaked into Park")
	game._rec = null
	game.free()
	print("Race pacing ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
