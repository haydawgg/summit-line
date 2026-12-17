extends SceneTree
## godot --headless --path ski_game --script res://tests/first_line_retry.gd
## No autopilot, player slot writes, or changes to player preferences.

const Game = preload("res://scripts/main.gd")
var game: Game = preload("res://main.tscn").instantiate()
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		push_error(what)
		failed = true


func _key(code: Key, down := true) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = code
	key.pressed = down
	Input.parse_input_event(key)
	Input.flush_buffered_events()


func _tap(code: Key) -> void:
	_key(code)
	_key(code, false)


func _pad(button: JoyButton) -> void:
	for down in [true, false]:
		var event := InputEventJoypadButton.new()
		event.device = 4
		event.button_index = button
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()


func _snapshot() -> Array:
	var s := game.skier
	return [game._run_tick, s.pos, s.vel, s.body_basis, s.is_crashed, game.score, game.hud.line_landings.duplicate()]


func _ride() -> void:
	for tick in 6000:
		if game.state != Game.State.RACE:
			break
		game._tick(Game.SUBSTEP)
	_check(game.state == Game.State.FINISHED and game.hud.finish_box.visible, "No practice result")


func _run() -> void:
	root.size = Vector2i(1600, 900)
	root.add_child(game)
	game.set_process(false)
	var s := game.skier
	var hud := game.hud
	var ordinary := Replay.new()
	game.last_replay = ordinary
	game.spawn_i = 4
	game.spawn_switch = true
	game.has_marker = true
	game.marker_pos = game.terrain.course_point(31.0, 2.0)
	game.marker_yaw = 0.23
	var marker := game.marker_pos
	game.assist = 0
	s.assist = 0
	game.best_score = 1
	game.best_time = 89.0
	await process_frame
	await process_frame
	_check(hud.title_hint.get_minimum_size().x <= 900.0, "Practice action row too wide")
	_check("FIRST LINE" in hud.title_hint.text, "Practice entry missing on Park title")
	_tap(KEY_R)
	_check(game.line_practice and hud.line_practice and game.cam.first_line, "No practice presentation")
	_check(game.state == Game.State.RACE and s.speed == 10.0 and not s.riding_switch, "Wrong practice launch")
	_check(not game.has_marker and game.last_replay == null, "Inherited a marker or full Park replay")
	var start := _snapshot()
	for code in [KEY_T, KEY_Z, KEY_BRACKETLEFT]:
		_tap(code)
	_check(not game.has_marker and not game.spawn_switch and game.spawn_i == 2, "Practice changed its launch")
	_tap(KEY_ESCAPE)
	_tap(KEY_R)
	_check(game.paused, "Retry bypassed pause")
	_tap(KEY_ESCAPE)
	_key(KEY_SPACE)
	for tick in 60:
		game._tick(Game.SUBSTEP)
	_check(s.pop_charge > 0.0, "Pop setup failed")
	game.score = 50
	game.combo_pts = 250
	game.combo_n = 1
	hud.message("BAILED")
	hud.trick_popup("TEST", 999, true)
	_pad(JOY_BUTTON_Y)
	_check(_snapshot() == start and game.combo_n == 0 and game.combo_pts == 0, "Retry carried attempt state")
	_check(hud.msg_label.text.is_empty() and hud.trick_label.text.is_empty() and hud.count_label.text.is_empty(),
			"Old feedback over retry")
	_key(KEY_SPACE, false)
	game._tick(Game.SUBSTEP)
	_check(s.grounded and s.pop_charge == 0.0, "Pop held over retry fired on release")
	_tap(KEY_R)
	_ride()
	await process_frame
	await process_frame
	_check(hud.finish_box.get_global_rect().end.y < 880.0, "Result controls cut off")
	_check(not s.is_crashed and s.pos.z >= Game.FIRST_LINE_END_Z and hud.line_landings == [true, false, true],
			"Missing the box should not block the finish or count as landing it")
	_check(game.best_score == 1 and game.best_time == 89.0 and game.score > 1, "Attempt touched a full-run record")
	var live := _snapshot()
	var run := game.last_replay
	_check(run != null and run.length == game._run_tick and run.header.first_line_end_z == Game.FIRST_LINE_END_Z,
			"Recording did not close on the landing tick")
	_pad(JOY_BUTTON_LEFT_STICK)
	_check(game._play == run and game.line_practice, "L3 did not review the attempt")
	_tap(KEY_C)
	_check(game._side_cam.current, "Practice replay lost its side camera")
	_pad(JOY_BUTTON_Y)
	_check(game._play == null and game.cam.current and _snapshot() == start, "Retry from replay failed")
	var path := OS.get_cache_dir().path_join("first-line-%d.replay" % Time.get_ticks_usec())
	_check(run.save(path) == OK, "Could not serialize the practice recording")
	var copy := Replay.load_file(path)
	DirAccess.remove_absolute(path)
	game.assist = 2
	game.start_replay(copy)
	_check(s.assist == 0, "Replay ignored recorded assist")
	_ride()
	_check(s.assist == 2 and game.assist == 2, "Replay changed retry assist")
	game.assist = 0
	_check(_snapshot() == live and game.best_score == 1, "Saved attempt diverged from live")
	_tap(KEY_R)
	_key(KEY_DOWN)
	_ride()
	_key(KEY_DOWN, false)
	_check(s.is_crashed, "Test input did not bail")
	var bail := _snapshot()
	_tap(KEY_F6)
	_ride()
	_check(_snapshot() == bail, "Bail replay diverged")
	_pad(JOY_BUTTON_BACK)
	_check(game.state == Game.State.TITLE and not game.line_practice and not hud.line_practice
			and not game.cam.first_line, "Practice leaked onto title")
	_check(game.last_replay == ordinary and game.spawn_i == 4 and game.spawn_switch and game.has_marker
			and game.marker_pos == marker and game.marker_yaw == 0.23, "Practice replaced Park setup or replay")
	_pad(JOY_BUTTON_Y)
	_check(_snapshot() == start and game.line_practice, "Y did not launch from Park title")
	_tap(KEY_BACKSPACE)
	_tap(KEY_SPACE)
	_check(game.state == Game.State.COUNTDOWN and not game.line_practice, "Ordinary countdown changed")
	for tick in 700:
		game._tick(Game.SUBSTEP)
	_check(game._rec != null and not game._rec.header.has("first_line_end_z"), "Practice metadata leaked into Park")
	_tap(KEY_R)
	_check(s.pos == marker and s.riding_switch and s.speed == 16.0, "Normal Park marker no longer works")
	game._rec = null
	_tap(KEY_BACKSPACE)
	_tap(KEY_TAB)
	while game._switching:
		await process_frame
	_tap(KEY_R)
	_check(game.mode == Game.Mode.RACE and game.state == Game.State.TITLE and not game.line_practice
			and not "FIRST LINE" in hud.title_hint.text, "Race title accepted a practice shortcut")
	game.free()
	print("First Line retry ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
