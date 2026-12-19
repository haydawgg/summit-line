extends SceneTree
## A release belongs to the pause menu, not the next simulation tick.
## Synthetic events use the normal Park drop-in, menu and replay input paths.
const Game = preload("res://scripts/main.gd")
const PAD := 3
var game: Game
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error(what)


func _send(event: InputEvent) -> void:
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	_send(e)


func _tap_key(code: Key) -> void:
	_key(code, true)
	_key(code, false)


func _axis(value: float, device := PAD) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = device
	e.axis = JOY_AXIS_TRIGGER_LEFT
	e.axis_value = value
	_send(e)


func _button(which: JoyButton, down: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.device = PAD
	e.button_index = which
	e.pressed = down
	_send(e)


func _tick(n: int) -> void:
	for i in n:
		game._tick(Game.SUBSTEP)


func _drop_in() -> void:
	_release_controls()
	if game.state != Game.State.TITLE:
		game._rec = null
		_tap_key(KEY_BACKSPACE)
	_tap_key(KEY_ENTER)
	for i in 800:
		if game.state != Game.State.COUNTDOWN:
			break
		_tick(1)
	_check(game.state == Game.State.RACE and game.skier.grounded, "Park drop-in failed")


func _release_controls() -> void:
	_key(KEY_CTRL, false)
	_axis(0.0)
	_button(JOY_BUTTON_A, false)


func _held(source: String, down: bool) -> void:
	match source:
		"keyboard": _key(KEY_CTRL, down)
		"trigger": _axis(1.0 if down else 0.0)
		"pad A": _button(JOY_BUTTON_A, down)


func _snapshot() -> Array:
	var s := game.skier
	return [game._run_tick, s.state, s.pos, s.vel, s.body_basis, s.ang_mom, s.pop_charge]


func _case(source: String, cancel: bool, repress := false) -> void:
	_drop_in()
	var s := game.skier
	_held(source, true)
	_tick(100)
	_check(s.grounded and s.pop_charge > 0.99, source + ": no charge on approach")
	_tap_key(KEY_ESCAPE)
	var frozen := game._run_tick
	_check(game.paused, "Pause did not open")
	if cancel:
		_held(source, false)
		if repress:
			_held(source, true)
	else:
		# Neither another device's trigger nor an idle key is the held input.
		_axis(0.0, 1)
		if source == "trigger":
			_key(KEY_CTRL, true)
			_key(KEY_CTRL, false)
	game._process(0.1)
	_check(game._run_tick == frozen, "Pause advanced the run")
	_tap_key(KEY_ESCAPE)
	_tick(1)
	_check(not game.paused and s.grounded, source + ": an input released in the menu launched the skier")
	if cancel:
		_check(s.pop_charge == 0.0, source + ": paused release kept its charge")
	_held(source, false)
	_tick(1)
	_check(s.grounded == cancel, source + ": wrong result on first live release")
	var r := game._rec
	_check(r.events == ([[frozen, "cancel_pop"]] if cancel else []), source + ": wrong recorded cancellations")
	if cancel:
		_held(source, true)
		_tick(50)
		_held(source, false)
		_tick(1)
		_check(s.airborne, source + ": fresh post-menu jump failed")
	_tick(12)
	var terminal := _snapshot()
	game._rec = null
	game.start_replay(r)
	_tick(r.length)
	_check(_snapshot() == terminal, source + ": replay diverged from live")


func _overlap() -> void:
	_drop_in()
	_axis(1.0)
	_key(KEY_CTRL, true)
	_tick(100)
	_tap_key(KEY_ESCAPE)
	_key(KEY_CTRL, false)
	_check(game.paused and game.skier.pop_charge > 0.99, "One device release canceled the other held source")
	_tap_key(KEY_ESCAPE)
	_tick(1)
	_axis(0.0)
	_tick(1)
	_check(game.skier.airborne and game._rec.events.is_empty(), "Still-held trigger lost its legitimate live jump")


func _run() -> void:
	var original := ProjectSettings.globalize_path("user://")
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name",
			"Summit Line pause pop %d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var dir := ProjectSettings.globalize_path("user://")
	if dir == original or DirAccess.make_dir_recursive_absolute(dir) != OK:
		push_error("Could not isolate pause-pop test profile")
		quit(1)
		return
	game = preload("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	await process_frame
	for source in ["keyboard", "trigger", "pad A"]:
		_case(source, true)
		_case(source, false)
	_case("keyboard", true, true)
	_case("trigger", true, true)
	_overlap()
	game._rec = null
	game.free()
	DirAccess.remove_absolute(dir.path_join("summit_line.cfg"))
	DirAccess.remove_absolute(dir)
	print("Pause pop: ", "passed" if failures == 0 else "%d failures" % failures)
	quit(1 if failures else 0)
