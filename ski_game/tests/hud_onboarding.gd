extends SceneTree
## godot --headless --path ski_game --script res://tests/hud_onboarding.gd

const Game = preload("res://scripts/main.gd")
const FRAME := 1.0 / 60.0
var game: Game = preload("res://main.tscn").instantiate()
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		push_error(what)
		failed = true


func _key(code: Key) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = code
	key.pressed = true
	game._unhandled_input(key)


func _run() -> void:
	root.size = Vector2i(1600, 900)
	root.add_child(game)
	game.set_process(false)
	var h := game.hud
	h.set_hints(true)
	await process_frame
	await process_frame
	_check(h.park_tab.is_visible_in_tree() and h.race_tab.is_visible_in_tree(), "Missing mode on title")
	_check(not h.hint_panel.visible, "Coach leaked onto title")
	_key(KEY_SPACE)
	game._process(FRAME)
	_check(h.hint_panel.visible and h.hint_title.text.begins_with("CARVE"), "No first-turn help")
	_check(not h.hint_panel.get_global_rect().intersects(h.pad.get_global_rect()), "Coach overlaps F1")
	_check(not h.hint_panel.get_global_rect().intersects(h.speed_label.get_global_rect()), "Coach overlaps speed")
	_key(KEY_ESCAPE)
	await process_frame
	await process_frame
	_check(h.pause_hints.is_visible_in_tree() and not h.hint_panel.visible, "Pause reference missing")
	# Avoid saving to a real player's settings or replay files.
	game.autopilot = true
	_key(KEY_H)
	_check(not h.hints_enabled and h.pause_hints.text.ends_with("OFF"), "H did not switch hints off")
	var click := InputEventJoypadButton.new()
	click.button_index = JOY_BUTTON_RIGHT_STICK
	click.pressed = true
	game._unhandled_input(click)
	game.autopilot = false
	_check(h.hints_enabled and h.pause_hints.text.ends_with("ON"), "R3 did not restore hints")
	_key(KEY_ESCAPE)
	# Follow the actual cues down the entry line, without the autopilot.
	var held := false
	var released := false
	for i in 1000:
		game._process(FRAME)
		if h.hint_panel.visible and h.hint_title.text.begins_with("HOLD") and not held:
			Input.action_press("pop")
			held = true
		if h.hint_panel.visible and h.hint_title.text.begins_with("RELEASE"):
			_check(game.skier.pop_charge > 0.9 and h.hint_fill.anchor_right == 1.0, "Bad release cue")
			Input.action_release("pop")
			released = true
		if not game.jump_log.is_empty():
			break
	Input.action_release("pop")
	_check(held and released and not game.jump_log.is_empty(), "No complete pop cue on first park ramp")
	if not game.jump_log.is_empty():
		var jump := game.jump_log[0]
		_check(absf(jump.timing) < 0.16 and jump.pop > 0.9, "Release cue missed first lip")
		_check(h.hint_panel.visible and not h.hint_track.visible, "Missing landing feedback")
	var replay := game._rec
	game._rec = null
	game.start_replay(replay)
	game._process(FRAME)
	_check(not h.hint_panel.visible, "Coach leaked into playback")
	_key(KEY_BACKSPACE)
	var s := game.skier
	s.pos = Vector3(s.terrain.center_x(90.0) + 15.0, 0.0, 70.0)
	s.vel = Vector3(0.0, 0.0, 12.0)
	_check(is_inf(Hud._lip_eta(s)), "False cue when bypassing the jump")
	s.vel.x = -9.0
	_check(is_equal_approx(Hud._lip_eta(s), 20.0 / 12.0), "Did not project lateral approach")
	_key(KEY_TAB)
	while game._switching:
		await process_frame
	_check(game.mode == Game.Mode.RACE and "gates" in h.mode_desc.text, "Mode change lost its objective")
	_key(KEY_SPACE)
	game._process(FRAME)
	_check(h.hint_panel.visible and "poles" in h.hint_detail.text, "Missing giant slalom help")
	game.free()
	print("Summit Line onboarding ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
