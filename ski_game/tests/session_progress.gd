extends SceneTree
## Lifetime stats survive an abandoned live run, an immediate window close and
## an intervening replay. Inputs drive the real first Park jump, not a mock.
const Game = preload("res://scripts/main.gd")
var failures := 0
var game: Game


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _tap(code: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.pressed = down
		Input.parse_input_event(e)
		Input.flush_buffered_events()


func _saved() -> int:
	var cf := ConfigFile.new()
	cf.load(Game.SAVE_PATH)
	return int(cf.get_value("stats", "tricks", -1))


func _same_take(a: Replay, b: Replay) -> bool:
	return a != null and b != null and a.header == b.header and a.length == b.length \
			and a.ticks == b.ticks and a.values == b.values and a.events == b.events


func _drop_and_land() -> void:
	var before := int(game.progress.stats.tricks)
	_tap(KEY_ENTER)
	for i in 240 * 45:
		game._tick(Game.SUBSTEP)
		if int(game.progress.stats.tricks) > before:
			break
	_check(game.state == Game.State.RACE and int(game.progress.stats.tricks) > before,
			"Park input did not land a recognized trick in the unfinished run")


func _run() -> void:
	var player_dir := ProjectSettings.globalize_path("user://")
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name",
			"Summit Line unfinished-run regression %d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var dir := ProjectSettings.globalize_path("user://")
	if dir == player_dir or DirAccess.make_dir_recursive_absolute(dir) != OK:
		push_error("Could not isolate the unfinished-run test profile")
		quit(1)
		return
	var cf := ConfigFile.new()
	for challenge in Progress.CHALLENGES:
		cf.set_value("challenges", challenge[0], true)
	cf.set_value("stats", "tricks", 7)
	cf.set_value("park", "best", 4321)
	cf.set_value("settings", "ui_scale", 2)
	cf.save(Game.SAVE_PATH)
	game = Game.new()
	root.add_child(game)
	game.set_process(false)
	await process_frame
	_drop_and_land()
	var expected := int(game.progress.stats.tricks)
	_tap(KEY_BACKSPACE)  # Return to title before the finish line.
	await process_frame
	await process_frame
	_check(game.state == Game.State.TITLE and _saved() == expected,
			"Returning to title discarded the landed trick")
	var profile := FileAccess.get_file_as_bytes(Game.SAVE_PATH)
	_tap(KEY_F6)  # Watching the sealed partial take must not count it again.
	_check(game._play != null, "Partial Park recording did not enter replay")
	for i in 240 * 45:
		if game._play == null:
			break
		game._tick(Game.SUBSTEP)
	await process_frame
	_check(game.state == Game.State.TITLE and int(game.progress.stats.tricks) == expected
			and FileAccess.get_file_as_bytes(Game.SAVE_PATH) == profile,
			"Playback wrote extra stats or changed the saved profile")

	_drop_and_land()
	expected = int(game.progress.stats.tricks)
	# This take must differ from the previous one on disk.
	for tick in 317:
		game._tick(Game.SUBSTEP)
	var closing_take := game._rec
	_check(not _same_take(closing_take, Replay.load_file(Game.LAST_REPLAY)),
			"Window-close fixture unexpectedly matched the old take")
	# Keep the test runner alive for the fresh-launch assertions, but send
	# the same synchronous close signal that the game window receives.
	set_auto_accept_quit(false)
	root.close_requested.emit()
	game.free()
	_check(_saved() == expected, "Immediate game exit discarded live lifetime progress")
	game = Game.new()
	root.add_child(game)
	game.set_process(false)
	await process_frame
	_check(int(game.progress.stats.tricks) == expected and game.best_score == 4321 and game.ui_scale_i == 2,
			"Fresh launch did not restore the total, personal best and unrelated settings")
	_tap(KEY_F6)
	_check(_same_take(game._play, closing_take), "F6 after a fresh launch returned the previous take, not the one closed mid-run")
	var sealed := FileAccess.get_file_as_bytes(Game.LAST_REPLAY)
	for tick in 24:
		game._tick(Game.SUBSTEP)
	root.close_requested.emit()
	_check(FileAccess.get_file_as_bytes(Game.LAST_REPLAY) == sealed,
			"Closing during playback replaced the saved run")
	_tap(KEY_F6)
	_tap(KEY_R)  # Start First Line from the Park title.
	for tick in 48:
		game._tick(Game.SUBSTEP)
	_check(game.line_practice and game._rec != null and game._rec.length > 0,
			"Window-close fixture did not enter live First Line practice")
	root.close_requested.emit()
	_check(FileAccess.get_file_as_bytes(Game.LAST_REPLAY) == sealed,
			"Closing during practice replaced the full-run replay slot")
	game.free()
	var replays := dir.path_join("replays")
	if DirAccess.dir_exists_absolute(replays):
		for file in DirAccess.get_files_at(replays):
			DirAccess.remove_absolute(replays.path_join(file))
		DirAccess.remove_absolute(replays)
	DirAccess.remove_absolute(dir.path_join("summit_line.cfg"))
	DirAccess.remove_absolute(dir)
	print("Unfinished run progress: %s" % ("passed" if failures == 0 else "%d failed" % failures))
	quit(1 if failures else 0)
