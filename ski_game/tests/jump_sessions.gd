extends SceneTree
## godot --headless --path ski_game --script res://tests/jump_sessions.gd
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


func _steps(n: int) -> void:
	for i in n:
		game._tick(Game.SUBSTEP)


func _ride(grab := false) -> void:
	var s := game.skier
	var j := game.jumps
	if grab:
		_key(KEY_SPACE)
	for i in 4000:
		if game.state != Game.State.RACE:
			break
		if grab and s.pos.z >= j.ramp.lip - 1.5 and Input.is_action_pressed("pop"):
			_key(KEY_SPACE, false)
		if grab and s.airborne and s.air_t > 0.1 and s.air_t < 0.6:
			if not Input.is_action_pressed("grab_l"):
				_key(KEY_Q)
		elif Input.is_action_pressed("grab_l"):
			_key(KEY_Q, false)
		game._tick(Game.SUBSTEP)
	_check(game.state == Game.State.FINISHED and game.jump_card.visible, "No result")
	_check(not j.outcome.is_empty() and not j.tip().is_empty(), "Missing grade or next step")


func _snapshot() -> Array:
	var s := game.skier
	var j := game.jumps
	return [game._run_tick, s.pos, s.vel, s.body_basis, j.outcome, j.trick,
			game.score, j.stamps.duplicate(), j.best.duplicate(), j.tries.duplicate()]


func _save_and_replay() -> void:
	var result := _snapshot()
	var r := game.last_replay
	_check(r.length == game._run_tick and r.header.jump_session == game.jumps.selected,
			"Recording should stop on the terminal tick with the target size")
	var path := OS.get_cache_dir().path_join("jump-session-%d.replay" % Time.get_ticks_usec())
	_check(r.save(path) == OK, "Replay save failed")
	var copy := Replay.load_file(path)
	DirAccess.remove_absolute(path)
	game.start_replay(copy)
	_check(game.jumps.playback and game.cam.current, "Missing replay presentation")
	_pad(JOY_BUTTON_LEFT_STICK)
	_check(game._side_cam.current, "Replay side view unavailable")
	_ride()
	_check(_snapshot() == result and game.jumps.gained == 0, "Playback diverged or awarded duplicate credit")


func _run() -> void:
	# Practice deliberately persists goals and settings. Use a fresh profile
	# even when launched directly instead of through the isolated suite runner.
	var normal_dir := ProjectSettings.globalize_path("user://")
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name",
			"Summit Line jump-session regression %d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var test_dir := ProjectSettings.globalize_path("user://")
	if test_dir == normal_dir or DirAccess.make_dir_recursive_absolute(test_dir) != OK:
		push_error("Could not isolate the jump-session test profile")
		quit(1)
		return
	root.size = Vector2i(1600, 900)
	root.add_child(game)
	game.set_process(false)
	var j := game.jumps
	var s := game.skier
	var hud := game.hud
	var ordinary := Replay.new()
	game.last_replay = ordinary
	game.best_score = 1
	game.assist = 0
	s.assist = 0
	game.spawn_i = 4
	game.spawn_switch = true
	game.has_marker = true
	game.marker_pos = game.terrain.course_point(31, 2)
	var marker := game.marker_pos
	await process_frame
	_check("JUMPS" in hud.title_hint.text, "No entry on Park title")
	_tap(KEY_J)
	_tap(KEY_LEFT)
	_check(j.picking and j.selected == 3 and game.cam.mode == ChaseCam.Mode.FIXED, "No wrap to XL")
	_pad(JOY_BUTTON_B)
	_check(hud.title_box.visible and not game.jump_card.visible, "Cancel left the picker open")
	_pad(JOY_BUTTON_X)
	_pad(JOY_BUTTON_DPAD_RIGHT)
	for i in 4:
		_check(j.picking and not j.active and j.selected == i, "Wrong selection")
		_check(j.ramp.size == JumpSession.SIZES[i] and j.ramp.kind == "kicker", "Not a real kicker")
		_pad(JOY_BUTTON_A)
		_check(game.state == Game.State.RACE and j.active and not game.line_practice, "Incorrect launch")
		_check(s.pos == j.start(game.terrain) and not game.has_marker and not s.riding_switch, "Wrong run-in")
		_check(not hud.progress_bg.visible and not hud.park_box.visible, "Ordinary HUD leaked")
		if i == 0:
			root.content_scale_factor = Game.UI_SCALES[-1]
			await process_frame
		_ride(true)
		if i == 0:
			# The first frame includes the entry tween offset. Then resize the
			# same open result; neither its retry nor return prompt may be clipped.
			var panel_size := Vector2(JumpCard.WIDTH, JumpCard.PANEL_HEIGHT)
			var card := game.jump_card
			_check(root.get_visible_rect().encloses(Rect2(card.position, panel_size)), "Result enters offscreen at 130%")
			root.content_scale_factor = 1.0
			await process_frame
			_check(card.position == Vector2(54, 164), "Resize lost the authored result position")
			root.content_scale_factor = Game.UI_SCALES[-1]
			await process_frame
			_check(root.get_visible_rect().encloses(Rect2(card.position, panel_size)), "Open result clipped after resize")
			root.content_scale_factor = 1.0
			await process_frame
		_check(j.outcome == "CLEAN" and j.trick == "Safety" and j.points > 0, "Grab not judged")
		_check(j.stamps[i] == 3 and j.gained == 3 and j.best[i] == game.score, "Wrong goals")
		_check(game.best_score == 1 and j.tries[i] == 1, "Full score or tries changed")
		_save_and_replay()
		_pad(JOY_BUTTON_Y)
		_check(game.cam.current and game._play == null and j.report.is_empty(), "Retry retained replay")
		_ride()
		_check(j.outcome == "CLEAN" and j.gained == 0 and j.best[i] > game.score, "Coast overwrote best")
		_pad(JOY_BUTTON_X)
		_tap(KEY_RIGHT)
	_tap(KEY_ENTER)
	_key(KEY_SPACE)
	_steps(90)
	_check(s.pop_charge > 0.0, "Pop not charged")
	_tap(KEY_ESCAPE)
	_tap(KEY_J)
	_tap(KEY_R)
	_check(game.paused and j.active and not j.picking, "Shortcut bypassed pause")
	_tap(KEY_ESCAPE)
	_tap(KEY_R)
	_key(KEY_SPACE, false)
	_steps(1)
	_check(s.grounded and s.pop_charge == 0.0, "Held pop fired on retry")
	_key(KEY_DOWN)
	_ride()
	_key(KEY_DOWN, false)
	_check(j.outcome == "BAILED" and j.gained == 0, "Uncontrolled trick should bail")
	_save_and_replay()
	_tap(KEY_R)
	_key(KEY_A)
	_steps(8 * 16)
	_key(KEY_A, false)
	_ride()
	_check(j.outcome == "MISSED" and game.score == 0, "Bypassing the ramp earned credit")
	_tap(KEY_R)
	_key(KEY_X)
	_ride()
	_key(KEY_X, false)
	_check(j.outcome == "TIME UP" and j.gained == 0, "Stopped run did not time out")
	# A recognized switch 180 with Easy landing assist. Replays must not change a later assist.
	game.assist = 2
	_tap(KEY_R)
	_steps(49 * 16)
	_key(KEY_LEFT)
	_steps(2 * 16)
	_key(KEY_LEFT, false)
	_ride()
	_check(j.outcome == "CLEAN" and j.gained == JumpSession.ROTATE and j.stamps[0] == 7,
			"Clean rotation did not complete the set")
	game.assist = 0
	_tap(KEY_F6)
	_check(s.assist == 2 and game.assist == 0, "Replay did not borrow recorded assist")
	_ride()
	_check(s.assist == 0 and j.gained == 0, "Replay changed the next attempt")
	_pad(JOY_BUTTON_BACK)
	_check(game.state == Game.State.TITLE and not j.active and not game.jump_card.visible, "Practice leaked")
	_check(game.last_replay == ordinary and game.spawn_i == 4 and game.spawn_switch
			and game.has_marker and game.marker_pos == marker, "Practice replaced full Park setup")
	# Render cadence must not change the terminal tick or score.
	_tap(KEY_J)
	_tap(KEY_ENTER)
	var result := []
	for hz in [30, 75, 144]:
		_tap(KEY_R)
		for frame in 15 * hz:
			game._process(1.0 / hz)
			if game.state == Game.State.FINISHED:
				break
		var snapshot := [game.last_replay.length, game.race_time, j.outcome, j.points, j.report.air]
		if result.is_empty():
			result = snapshot
		_check(snapshot == result, "Different attempt at %d Hz" % hz)
		_check(not hud.pad.visible and not hud.speed_label.visible, "Finish overlay clutter")
	_tap(KEY_BACKSPACE)
	_tap(KEY_R)
	_check(game.line_practice and not j.active, "First Line unavailable")
	_tap(KEY_BACKSPACE)
	_tap(KEY_ENTER)
	_steps(730)
	_pad(JOY_BUTTON_X)
	_check(game.has_marker and game.marker_pos == s.pos and not j.picking, "X lost its Park marker binding")
	_check(not game._rec.header.has("jump_session") and hud.park_box.visible, "Jump metadata leaked")
	game._rec = null  # Never write a test run to the full Park slot.
	_tap(KEY_BACKSPACE)
	_tap(KEY_TAB)
	while game._switching:
		await process_frame
	_tap(KEY_J)
	_pad(JOY_BUTTON_X)
	_check(game.mode == Game.Mode.RACE and not j.picking and not "JUMPS" in hud.title_hint.text, "Race entered jumps")
	game.free()
	DirAccess.remove_absolute(test_dir.path_join("summit_line.cfg"))
	DirAccess.remove_absolute(test_dir)
	print("Jump Sessions ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
