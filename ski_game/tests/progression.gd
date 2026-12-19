extends SceneTree
## godot --headless --path ski_game --script res://tests/progression.gd
## Challenges complete once and persist, stats add up, Jump Session goals
## survive a restart (malformed saves are ignored), and replays never count.

const Game = preload("res://scripts/main.gd")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error(what)


func _key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _check_short_hop(game: Game) -> void:
	_key(KEY_ENTER, true)
	_key(KEY_ENTER, false)
	for i in 900:
		if game.state == Game.State.RACE:
			break
		game._tick(Game.SUBSTEP)
	for i in 60:
		game._tick(Game.SUBSTEP)
	_key(KEY_CTRL, true)
	for i in 40:
		game._tick(Game.SUBSTEP)
	_key(KEY_CTRL, false)
	for i in 250:
		game._tick(Game.SUBSTEP)
	var report: Dictionary = {} if game.jump_log.is_empty() else game.jump_log.back()
	var air := float(report.get("air", 0.0))
	_check(report.get("result") == "clean" and air > 0.3 and air < 0.9,
			"Expected a real, short, clean Park hop")
	_check(game.progress.done.has("first_clean") and game.progress.stats.clean == 1
			and is_equal_approx(game.progress.stats.air, air),
			"An unnamed clean hop lost First Touchdown, clean landing or airtime")
	_check(game.progress.stats.tricks == 0 and game.score == 0 and game.combo_n == 0,
			"An unnamed hop was counted as a trick or scored points")
	var take := game._rec
	game._rec = null
	game.start_replay(take)
	for i in take.length:
		game._tick(Game.SUBSTEP)
	_check(game.progress.stats.clean == 1 and is_equal_approx(game.progress.stats.air, air),
			"The same landing earned lifetime stats again on playback")
	game._reset_run()
	game._enter_title()


func _run() -> void:
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name",
			"Summit Line progression regression %d" % OS.get_process_id())
	var test_dir := ProjectSettings.globalize_path("user://")
	DirAccess.make_dir_recursive_absolute(test_dir)

	var p := Progress.new()
	var info := {"kind": "air", "air": 2.7, "grabs": [["mute", 1.2]]}
	var res := {"name": "Left 360 Mute", "points": 900, "spin": 360, "flips": 0, "clean": true}
	var titles := p.on_landing(info.air, true, true)
	titles.append_array(p.on_trick(info, res, true))
	for t in ["First Touchdown", "Full Rotation", "Hang Time", "Tweaked"]:
		_check(t in titles, "Clean 360 with a long grab did not complete %s" % t)
	_check(p.on_landing(info.air, true, true).is_empty() and p.on_trick(info, res, true).is_empty(), "A challenge completed twice")
	_check(p.stats.tricks == 2 and p.stats.clean == 2 and is_equal_approx(p.stats.air, 5.4),
			"Stats did not add up: %s" % [p.stats])
	_check(p.on_landing(info.air, true, false).is_empty() and p.on_trick(info, res, false).is_empty() and not p.done.has("flip"),
			"A Race trick completed a Park challenge")
	_check(p.on_race_finish(36, 36, 1.0) == ["Clean Sheet", "Style Points"], "Race challenges")
	_check(p.on_jump_stamps([7, 7, 7, 3]).is_empty() and p.on_jump_stamps([7, 7, 7, 7]) == ["Session Master"],
			"Session Master needs every goal on every kicker")

	var cf := ConfigFile.new()
	p.store(cf)
	var q := Progress.new()
	q.load_from(cf)
	_check(q.completed() == p.completed() and q.stats.tricks == 3, "Progress did not round-trip")

	var j := JumpSession.new()
	j.load_saved([1, 3, 7, 0], [100, 0, 50, 0], [2, 1, 1, 0])
	_check(j.stamps == [1, 3, 7, 0] and j.best == [100, 0, 50, 0], "Saved Jump Session goals not restored")
	j.load_saved([1, 2], "junk", [-5, 1, 1, 1])
	_check(j.stamps == [1, 3, 7, 0] and j.tries == [2, 1, 1, 1], "Malformed Jump Session save was trusted")

	# The live game: replays don't count, and the title menu shows the pages.
	root.size = Vector2i(1600, 900)
	var game := Game.new()
	root.add_child(game)
	game.set_process(false)
	await process_frame
	_check(game._counts(), "A live run did not count")
	game._play = Replay.new()
	_check(not game._counts(), "A replay counted towards stats")
	game._play = null
	_check_short_hop(game)
	game._on_menu("challenges")
	_check(game.hud.menus.is_open() and game.hud.menus._info_title.text.begins_with("CHALLENGES"),
			"CHALLENGES page did not open")
	game.hud.menus.back()

	# Replay upkeep: old saved copies are pruned, last.replay never is.
	var dir := ProjectSettings.globalize_path(Game.REPLAY_DIR)
	DirAccess.make_dir_recursive_absolute(dir)
	for name in ["last", "race_a", "race_b", "park_c", "park_d", "race_e"]:
		FileAccess.open(dir.path_join(name + ".replay"), FileAccess.WRITE).store_8(0)
	game._prune_replays(3)
	var left := DirAccess.get_files_at(dir)
	_check(left.size() == 4 and "last.replay" in left, "Replay pruning kept %s" % [left])
	for f in left:
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)

	# Daily layout: different gates, its own records, and back to Classic.
	game._transition_to(Game.Mode.RACE)
	while game._switching:
		await process_frame
	var classic := game.course.gates.map(func(g: Dictionary) -> float: return g.d)
	game.best_time = 80.0
	game._set_daily(true)
	var today := game.course.gates.map(func(g: Dictionary) -> float: return g.d)
	_check(today != classic and game.course_seed == game._daily_seed(), "Daily layout did not reseed the gates")
	_check(game.best_time < 0.0, "Daily layout showed the Classic best time")
	FileAccess.open("user://ghost_daily_20000101_old.bin", FileAccess.WRITE).store_8(0)
	game.ghost.track = PackedVector3Array([Vector3.ZERO])
	game.ghost.yaws = PackedFloat32Array([0.0])
	game._save_ghost()
	_check(not FileAccess.file_exists("user://ghost_daily_20000101_old.bin")
			and FileAccess.file_exists(game._ghost_path()), "Old Daily ghosts were not cleared")
	game._set_daily(false)
	_check(game.course.gates.map(func(g: Dictionary) -> float: return g.d) == classic,
			"Classic layout did not come back")
	game.free()
	for file in DirAccess.get_files_at(test_dir):
		DirAccess.remove_absolute(test_dir.path_join(file))
	DirAccess.remove_absolute(test_dir)
	print("Progression: %s" % ("passed" if failures == 0 else "%d failed" % failures))
	quit(1 if failures else 0)
