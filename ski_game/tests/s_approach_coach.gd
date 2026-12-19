extends SceneTree
## E2E: the short S drill and the longer Park/First Line approaches have
## different safe pop points. Follow the displayed cue using the real input map.
const Game := preload("res://scripts/main.gd")


class Session extends Game:
	func _load_best() -> void:
		pass

	func _checkpoint_progress() -> void:
		pass  # Direct suite runs must not write test stats to the player profile.

	func _save_config() -> void:
		pass

	func _flush_replay_save() -> void:
		_pending_replay = null  # never overwrite a player's recording


var game := Session.new()
var failed := false
var pad := false
var reports: Array[Dictionary] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		push_error(what)
		failed = true


func _send(event: InputEvent) -> void:
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _button(key: Key, button: JoyButton, pressed: bool) -> void:
	if pad:
		var e := InputEventJoypadButton.new()
		e.device = 4
		e.button_index = button
		e.pressed = pressed
		_send(e)
	else:
		var e := InputEventKey.new()
		e.physical_keycode = key
		e.pressed = pressed
		_send(e)


func _tap(key: Key, button: JoyButton) -> void:
	_button(key, button, true)
	_button(key, button, false)


func _trigger(key: Key, axis: JoyAxis, held: bool) -> void:
	if not pad:
		_button(key, JOY_BUTTON_INVALID, held)
		return
	var e := InputEventJoypadMotion.new()
	e.device = 4
	e.axis = axis
	e.axis_value = 1.0 if held else 0.0
	_send(e)


# delay < 0 follows the blue line on the snow; otherwise follow the HUD,
# including a realistic delay between reading RELEASE and lifting the trigger.
func _attempt(mode: String, tuck: bool, hz: int, delay: float, replay := false) -> void:
	if game.state != Game.State.TITLE:
		_tap(KEY_BACKSPACE, JOY_BUTTON_BACK)
	_trigger(KEY_SHIFT, JOY_AXIS_TRIGGER_RIGHT, tuck)
	if mode == "drill":
		_tap(KEY_J, JOY_BUTTON_X)
	_tap(KEY_R if mode == "line" else KEY_ENTER, JOY_BUTTON_Y if mode == "line" else JOY_BUTTON_A)
	reports.clear()
	var s := game.skier
	var h := game.hud
	var lip: float = s.terrain.features[0].lip
	var pressed := false
	var released := false
	var release_at := -1
	var first_warning := INF
	for frame in 18 * hz:
		game._process(1.0 / hz)
		if not reports.is_empty():
			break
		if not pressed and s.pos.z >= lip - 20.0:
			_trigger(KEY_SPACE, JOY_AXIS_TRIGGER_LEFT, true)
			pressed = true
		if h.hint_panel.visible and "Fast S" in h.hint_detail.text:
			if is_inf(first_warning) and delay > 0.0:
				_trigger(KEY_SHIFT, JOY_AXIS_TRIGGER_RIGHT, false)
			first_warning = minf(first_warning, s.pos.z)
		if release_at == -1 and h.hint_panel.visible and h.hint_title.text.begins_with("RELEASE"):
			release_at = frame + ceili(maxf(delay, 0.0) * hz)
		var now := s.pos.z >= lip if delay < 0.0 else (release_at >= 0 and frame >= release_at)
		if pressed and not released and now:
			_trigger(KEY_SPACE, JOY_AXIS_TRIGGER_LEFT, false)
			released = true
	_trigger(KEY_SHIFT, JOY_AXIS_TRIGGER_RIGHT, false)
	_trigger(KEY_SPACE, JOY_AXIS_TRIGGER_LEFT, false)
	var context := "%s tuck=%s %dHz delay=%.2f pad=%s" % [mode, tuck, hz, delay, pad]
	_check(pressed and released and not reports.is_empty(), "No S touchdown: " + context)
	if reports.is_empty():
		return
	var j := reports[0]
	if not j.has("impact"):
		_check(false, "S jump ended without a landing: " + context)
		return
	var fast := mode != "drill" and tuck
	_check((first_warning < lip - 10.0) == fast and (is_finite(first_warning) == fast),
			"Warn in advance only on the fast approach: " + context)
	var expected := "crash" if fast and delay < 0.0 else "clean"
	_check(j.result == expected, "Unexpected landing: " + context)
	if expected == "crash":
		_check(h.hint_panel.visible and h.hint_title.text == "NEXT TRY" and "before the blue line" in h.hint_detail.text,
				"No actionable retry tip: " + context)
	elif fast:
		# First Line can immediately prioritize lining up the next box. When
		# landing feedback is shown it must not urge delaying the same pop.
		_check(j.timing < 0.0 and not "Hold a little longer" in h._feedback, "Contradictory feedback: " + context)
		_check(s.pos.z > lip + s.terrain.features[0].t, "Early release missed the deck: " + context)
	if mode == "drill":
		for frame in 2 * hz:
			if game.state == Game.State.FINISHED:
				break
			game._process(1.0 / hz)
		_check("longer run-in" in game.jumps.tip(), "No transfer tip on first S goal")
	print("S approach: ", context, " -> ", j.result, ", impact %.2f m/s, pop %+.0f ms" % [j.impact, j.timing * 1000.0])
	if replay:
		var r := game._replay_candidate()
		reports.clear()
		game.start_replay(r)
		for frame in 18 * 30:
			game._process(1.0 / 30.0)
			_check(not h.hint_panel.visible, "Coaching leaked into replay")
			if not reports.is_empty():
				break
		_check(not reports.is_empty() and reports[0].result == j.result and reports[0].impact == j.impact,
				"Recorded run did not reproduce the coached landing")


func _scope_checks() -> void:
	if game.state != Game.State.TITLE:
		_tap(KEY_BACKSPACE, JOY_BUTTON_BACK)
	var s := Skier.new()
	root.add_child(s)
	s.terrain = game.terrain
	var h := game.hud
	var first := s.terrain.features[0]
	var medium := s.terrain.features[3]
	for target in [first, medium]:
		s.respawn(s.terrain.course_point(target.lip - 14.0), 0, 16.0)
		s.pos.x = s.terrain.center_x(target.lip)
		s.vel = Vector3(0, 0, 16.0)
		h.update_hints(s, 8.0, true, 0.0)
		_check(h.hint_panel.visible and ("Fast S" in h.hint_detail.text) == (target == first),
				"Warm-up cue leaked to regular M")
		s.pos.x += target.w + 3.0
		h.update_hints(s, 8.0, true, 0.0)
		_check(not h.hint_panel.visible, "Cue on bypassed lateral line")
		s.pos.x -= target.w + 3.0
		h.set_hints(false)
		h.update_hints(s, 8.0, true, 0.0)
		_check(not h.hint_panel.visible, "Cue with hints off")
		h.set_hints(true)
	s.free()
	# Real ground pop on the open slope, not the S. A jump report without an
	# actual kicker must still complete without registering an S landing tip.
	pad = false
	_tap(KEY_ENTER, JOY_BUTTON_A)
	while game.state == Game.State.COUNTDOWN:
		game._process(1.0 / 60.0)
	reports.clear()
	_trigger(KEY_SPACE, JOY_AXIS_TRIGGER_LEFT, true)
	for frame in 18:
		game._process(1.0 / 60.0)
	_trigger(KEY_SPACE, JOY_AXIS_TRIGGER_LEFT, false)
	for frame in 180:
		game._process(1.0 / 60.0)
		if not reports.is_empty():
			break
	_check(not reports.is_empty() and is_nan(float(reports[0].lip_dist)) and not " on S" in h._feedback,
			"Straight hop off the open slope mistaken for S")


func _run() -> void:
	root.add_child(game)
	game.set_process(false)
	game.hud.set_hints(true)
	game.skier.jump_report.connect(func(j: Dictionary): reports.append(j))
	await process_frame
	_attempt("drill", true, 60, -1.0)
	_attempt("park", false, 60, -1.0)
	_attempt("park", true, 60, -1.0)
	_attempt("line", true, 60, 0.15)
	pad = true
	_attempt("park", true, 15, 0.15)
	_attempt("line", true, 144, 0.0, true)
	_scope_checks()
	game.free()
	print("S approach coach ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
