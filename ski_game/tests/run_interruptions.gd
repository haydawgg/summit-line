extends SceneTree
## Simulate the main Window's focus signals and player input without touching a
## normal profile. Leave pause confirmation and replay processing to the game.
const Game = preload("res://scripts/main.gd")

var game: Game
var failed := 0
var checked := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	checked += 1
	if not ok:
		failed += 1
		push_error(what)


func _key(k: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _tap(k: Key) -> void:
	_key(k, true)
	_key(k, false)


func _button(id: int, button: JoyButton) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.device = id
		e.button_index = button
		e.pressed = down
		Input.parse_input_event(e)
		Input.flush_buffered_events()


func _trigger(id: int, strength: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = id
	e.axis = JOY_AXIS_TRIGGER_LEFT
	e.axis_value = strength
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _advance(frames: int) -> void:
	for i in frames:
		game._process(1.0 / 60.0)


func _pose() -> Array:
	var s := game.skier
	return [s.pos, s.vel, s.body_basis, s.ang_mom, s.pop_charge, s.state, game.score]


func _run() -> void:
	var original := ProjectSettings.globalize_path("user://")
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name",
			"Summit input interruptions %d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var dir := ProjectSettings.globalize_path("user://")
	if dir == original or DirAccess.make_dir_recursive_absolute(dir) != OK:
		push_error("Cannot isolate focus test profile")
		quit(1)
		return
	game = preload("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	await process_frame
	root.focus_exited.emit()
	_check(not game.paused, "Title should not acquire a pause overlay")
	_button(3, JOY_BUTTON_START)
	_advance(1)
	_check(game.state == Game.State.TITLE, "Background controller started a new run")
	root.focus_entered.emit()
	_tap(KEY_ENTER)
	_advance(8)
	var count := [game.count_n, game.count_t]
	root.focus_exited.emit()
	_advance(25)
	_check(game.state == Game.State.COUNTDOWN and game.paused
			and [game.count_n, game.count_t] == count,
			"Countdown continued while the player was away")
	_tap(KEY_ESCAPE) # Must not resume from the background.
	_check(game.paused, "Unfocused window accepted Resume")
	root.focus_entered.emit()
	_advance(3)
	_check(game.paused, "Returning focus resumed without player input")
	if game.paused:
		_tap(KEY_ESCAPE)
	_advance(185)
	_check(game.state == Game.State.RACE and game.skier.grounded, "Park drop-in after pause failed")

	_key(KEY_CTRL, true)
	_advance(25)
	_check(game.skier.pop_charge > 0.95, "Fixture did not charge the live jump")
	var tick := game._run_tick
	var pos := game.skier.pos
	root.focus_exited.emit()
	_key(KEY_CTRL, false) # Player's release while in another window isn't a pop.
	_advance(12)
	_check(game.paused and game._run_tick == tick and game.skier.pos == pos,
			"Player moved during focus loss: %d more ticks" % (game._run_tick - tick))
	root.focus_entered.emit()
	if game.paused:
		_tap(KEY_ESCAPE)
	_advance(1)
	_check(not game.paused and game.skier.grounded and game.skier.pop_charge == 0.0,
			"Resume launched an unrequested jump")
	_key(KEY_CTRL, true)
	_advance(17)
	_key(KEY_CTRL, false)
	_advance(1)
	_check(game.skier.airborne, "A fresh jump no longer works after resume")
	var live := _pose()
	var run := game._rec
	game._rec = null # Do not seal a live run into last.replay.
	game.start_replay(run)
	root.focus_exited.emit()
	_check(not game.paused, "Focus loss interrupted a replay rather than a live run")
	root.focus_entered.emit()
	for i in run.length:
		game._tick(Game.SUBSTEP)
	_check(_pose() == live, "Paused control handoffs did not replay identically")
	_tap(KEY_F6)
	_tap(KEY_TAB)
	while game._switching:
		await process_frame
	_check(game.state == Game.State.TITLE and game.mode == Game.Mode.RACE,
			"Race title unavailable for controller fixture")
	_button(3, JOY_BUTTON_START)
	_advance(185)
	_trigger(3, 1.0)
	_advance(25)
	_check(game._using_pad and game.skier.pop_charge > 0.95,
			"Controller did not start and charge on the race course")
	var time_before := game.race_time
	root.focus_exited.emit()
	_trigger(3, 0.0)
	_button(3, JOY_BUTTON_A)
	_button(3, JOY_BUTTON_START)
	_advance(12)
	_check(game.paused and game.race_time == time_before, "Background controller resumed Race")
	root.focus_entered.emit()
	if game.paused:
		_button(3, JOY_BUTTON_START)
	_advance(1)
	_check(not game.paused and game.skier.grounded and game.skier.pop_charge == 0.0,
			"Controller release was lost or fired a jump while away")
	_trigger(3, 1.0)
	_advance(17)
	_trigger(3, 0.0)
	_advance(1)
	_check(game.skier.airborne, "Controller could not jump again after focus handoff")
	game._rec = null
	game.free()
	DirAccess.remove_absolute(dir)
	print("Run interruption inputs: %d/%d passed" % [checked - failed, checked])
	quit(1 if failed else 0)
