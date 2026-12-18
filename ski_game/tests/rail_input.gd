extends SceneTree
## godot --headless --path ski_game --script res://tests/rail_input.gd
## Live X/B events on the Park's flat box, with and without a render hitch.

const Game = preload("res://scripts/main.gd")
const DT := Game.SUBSTEP
const PAD := 2
var game: Game
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		push_error(what)
		failed = true


func _button(pad: int, down: bool, echo := false) -> void:
	var event: InputEvent
	if pad == -1:
		var k := InputEventKey.new()
		k.physical_keycode = KEY_X
		k.pressed = down
		k.echo = echo
		event = k
	else:
		var b := InputEventJoypadButton.new()
		b.device = pad
		b.button_index = JOY_BUTTON_B
		b.pressed = down
		event = b
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _ticks(count: int) -> void:
	for i in count:
		game._tick(DT)


func _approach() -> bool:
	game._rec = null  # Never replace a real player's recording.
	game._reset_run()
	var box: Dictionary = game.skier.rails.filter(func(r): return r.name == "flat box")[0]
	var dir: Vector3 = box.b - box.a
	var p: Vector3 = box.a - dir.normalized() * 5.0
	p = game.terrain.point(p.x, p.z)
	var yaw := atan2(dir.x, dir.z)
	Replay.release(game.skier)
	game.skier.respawn(p, yaw, 10.0)
	game._start_args = [p, yaw, 10.0, false, Replay.sample(game.skier)]
	game._go()
	for i in 300:
		game._tick(DT)
		if game.skier.on_rail:
			return true
	_check(false, "Live approach missed the flat box")
	return false


func _snapshot() -> Array:
	var s := game.skier
	return [s.state, s.pos, s.vel, s.yaw, s.riding_switch, game.best_trick,
			game.best_trick_pts, game.combo_n, game.combo_pts]


func _land() -> void:
	for i in 650:
		game._tick(DT)
		if game.skier.grounded or game.skier.is_crashed:
			break
	_check(game.skier.grounded, "Rail exit did not land")


func _line(pad: int, hitch: bool) -> Array:
	if not _approach():
		return []
	_button(pad, true)
	if not hitch:
		_ticks(12)  # 50 ms sampled during the press.
	_button(pad, false)
	# One slow 66.7 ms frame can deliver *both* events before any game tick.
	game._process(16.0 * DT if hitch else 4.0 * DT)
	_land()
	var live := _snapshot()
	_check(game.best_trick == "Box 50-50 + 1 switch-up", "Lost rail tap (pad=%d hitch=%s): %s" % [pad, hitch, live])
	var run := game._rec
	game._rec = null
	if hitch:
		var path := "user://rail-input-test.replay"
		_check(run.save(path) == OK, "Could not save stalled-input replay")
		var copy := Replay.load_file(path)
		_check(copy != null, "Could not load stalled-input replay")
		if copy != null:
			run = copy
	game.start_replay(run)
	# A real button during playback is ignored, not saved for the next run.
	for i in run.length:
		if game.skier.on_rail:
			_button(pad, true)
			_button(pad, false)
			_ticks(run.length - i)
			break
		game._tick(DT)
	_check(_snapshot() == live, "Recorded rail line diverged")
	return live


func _run() -> void:
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name",
			"Summit Line rail input test %d" % OS.get_process_id())
	game = Game.new()
	root.add_child(game)
	game.set_process(false)
	for pad in [-1, PAD]:
		var steady := _line(pad, false)
		var stalled := _line(pad, true)
		_check(steady == stalled, "A hitch changed the landed line for device %d" % pad)
	if _approach():
		# A parked pad and keyboard auto-repeat must not claim a press.
		_button(PAD + 1, true)
		_button(PAD + 1, false)
		_button(-1, true, true)
		_button(-1, false)
		_ticks(1)
		_check(game.skier._pending_rail.switchups == 0, "Foreign or repeat input earned a switch-up")
		# No buffered trick may fire after entering and leaving pause.
		_button(-1, true)
		_button(-1, false)
		game._set_paused(true)
		_button(-1, true)
		_button(-1, false)
		game._set_paused(false)
		_ticks(1)
		_check(game.skier._pending_rail.switchups == 0, "A paused rail tap survived pause")
		# Holding is one switch, then releasing and tapping between ticks is another.
		_button(-1, true)
		_ticks(100)
		_check(game.skier.on_rail and game.skier._pending_rail.switchups == 1, "Held brake repeated")
		_button(-1, false)
		_button(-1, true)
		_button(-1, false)
		_ticks(3)
		_check(game.skier.on_rail and game.skier._pending_rail.switchups == 2, "Lost release/re-tap after cooldown")
		_button(-1, true)
		_button(-1, false)
		_ticks(3)
		_check(game.skier._pending_rail.switchups == 2, "Buffered tap bypassed the switch-up cooldown")
		_button(-1, true)
		_button(-1, false)
		game._run_event("respawn")
		_ticks(1)
		_check(game.skier.grounded and is_zero_approx(game.skier.in_brake), "Rail input leaked onto snow")
	game._rec = null
	game.free()
	print("Rail input ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
