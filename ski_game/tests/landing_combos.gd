extends SceneTree
## Through the real Park inputs: unnamed sketchy landings must drop pending
## points even when the hop is too short to emit a trick. Old takes keep them.

const Game = preload("res://scripts/main.gd")
const DT := Game.SUBSTEP
var game: Game
var failures := 0
var judged: Array[Dictionary] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _step(ticks: int) -> void:
	for i in ticks:
		game._tick(DT)


func _land() -> void:
	_step(1)
	for i in 480:
		if not game.skier.airborne:
			return
		_step(1)
	_check(false, "Timed out waiting for the skier to land")


func _run_case(charge: int, coil: int, expect_sketchy: bool, expect_trick_event: bool) -> Replay:
	if game.state != Game.State.TITLE:
		game._rec = null
		_key(KEY_BACKSPACE, true)
		_key(KEY_BACKSPACE, false)
	_key(KEY_ENTER, true)
	_key(KEY_ENTER, false)
	for i in 900:
		if game.state == Game.State.RACE:
			break
		_step(1)
	# An actual full pop and Safety establishes an unbanked combo.
	_key(KEY_SPACE, true)
	_step(95)
	_key(KEY_SPACE, false)
	_key(KEY_Q, true)
	_step(70)
	_key(KEY_Q, false)
	_land()
	_check(game.combo_n == 1 and game.combo_pts > 0 and game.score == 0,
			"First clean grab did not start a pending combo")
	var points := game.combo_pts
	judged.clear()
	for tick in maxi(charge, coil):
		if tick == maxi(charge, coil) - coil:
			_key(KEY_RIGHT, true)
		if tick == maxi(charge, coil) - charge:
			_key(KEY_SPACE, true)
		_step(1)
	_key(KEY_RIGHT, false)
	_key(KEY_SPACE, false)
	_land()
	var result: String = game.jump_log.back().result
	_check(result == ("sketchy" if expect_sketchy else "clean"),
			"Second hop produced unexpected landing grade: " + result)
	_check(judged.size() == int(expect_trick_event) and (judged.is_empty() or judged[0].name == ""),
			"Fixture no longer exercises an unnamed landing: " + str(judged))
	_check(game.score == 0, "Second hop banked the pending grab")
	var expected_n := 0 if expect_sketchy else 1
	_check(game.combo_n == expected_n and game.combo_pts == (0 if expect_sketchy else points)
			and game.hud._combo_n == expected_n, "Wrong chain or HUD after unnamed " + result)
	return game._rec


func _run() -> void:
	var normal_dir := ProjectSettings.globalize_path("user://")
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name",
			"Summit Line combo regression %d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var dir := ProjectSettings.globalize_path("user://")
	if dir == normal_dir or DirAccess.make_dir_recursive_absolute(dir) != OK:
		push_error("Could not isolate the landing-combo test profile")
		quit(1)
		return
	game = Game.new()
	root.add_child(game)
	game.set_process(false)
	await process_frame
	game.skier.trick_done.connect(func(info: Dictionary): judged.append(Tricks.describe(info)))
	_run_case(6, 0, false, true) # Clean unnamed hop preserves the chain.
	_run_case(1, 8, true, false) # 275 ms: no trick_done signal at all.
	var take := _run_case(6, 6, true, true) # 304 ms: reported, but unnamed.
	game._rec = null
	for revision in [1, 2, Game.SCORING_REVISION]:
		take.header.scoring = revision
		game.start_replay(take)
		_step(take.length)
		var expected := 0 if revision >= 3 else 1
		_check(game.combo_n == expected and game.hud._combo_n == expected,
				"Replay did not honor scoring revision %d" % revision)
	game.free()
	DirAccess.remove_absolute(dir.path_join("summit_line.cfg"))
	DirAccess.remove_absolute(dir)
	print("Landing combos: %s" % ("passed" if failures == 0 else "%d failed" % failures))
	quit(1 if failures else 0)
