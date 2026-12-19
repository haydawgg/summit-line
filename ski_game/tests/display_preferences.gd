extends SceneTree
## Exercise stored display choices through the game scene and real keyboard
## events, not by calling the settings handlers. Use a disposable profile.

const Game = preload("res://scripts/main.gd")
const GAME_SCENE := preload("res://main.tscn")
const RACE_BEST := 67.25
const PARK_BEST := 1725

var game: Game
var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(what)


func _key(code: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = down
		Input.parse_input_event(e)
		Input.flush_buffered_events()
	await process_frame


func _boot() -> void:
	if is_instance_valid(game):
		game.free()
	game = GAME_SCENE.instantiate()
	root.add_child(game)
	game.set_process(false)
	await process_frame


func _prefs() -> Array:
	return [game.hud._pad_on, game.hud.telemetry.visible, game.quality,
			game.hud.blur_enabled, game.hud.hints_enabled]


func _saved() -> ConfigFile:
	var cf := ConfigFile.new()
	_check(cf.load(Game.SAVE_PATH) == OK, "No settings file after a display edit")
	return cf


func _run() -> void:
	var real_dir := ProjectSettings.globalize_path("user://")
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name",
			"Summit Line display preference test %d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var test_dir := ProjectSettings.globalize_path("user://")
	if test_dir == real_dir or DirAccess.make_dir_recursive_absolute(test_dir) != OK:
		push_error("Could not isolate display preferences")
		quit(1)
		return
	var seed := ConfigFile.new()
	seed.set_value("race", "best", RACE_BEST)
	seed.set_value("park", "best", PARK_BEST)
	_check(seed.save(Game.SAVE_PATH) == OK, "Could not seed original records")
	root.size = Vector2i(1600, 900)
	await _boot()
	_check(_prefs() == [true, false, 2, true, true] and not game.hud.pad.visible,
			"Old settings should retain the original defaults and hide the title input HUD")
	await _key(KEY_F1)
	await _key(KEY_F7)
	var hotkeys := _saved()
	_check(_prefs() == [false, true, 2, true, true]
			and hotkeys.get_value("settings", "input_overlay", true) == false
			and hotkeys.get_value("settings", "jump_telemetry", false) == true,
			"F1/F7 did not store the player's choices")
	await _boot()
	_check(_prefs() == [false, true, 2, true, true],
			"Input HUD and jump telemetry reset after restarting")
	await _test_replay()
	await _test_menu()
	for sub in ["replays", ""]:
		var dir := test_dir.path_join(sub)
		if DirAccess.dir_exists_absolute(dir):
			for file in DirAccess.get_files_at(dir):
				DirAccess.remove_absolute(dir.path_join(file))
			DirAccess.remove_absolute(dir)
	game.free()
	print("Display preferences: %d/%d passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _test_replay() -> void:
	await _key(KEY_ENTER)
	for tick in 720:
		if game.state != Game.State.COUNTDOWN:
			break
		game._tick(Game.SUBSTEP)
	for tick in 36:
		game._tick(Game.SUBSTEP)
	_check(game.state == Game.State.RACE and not game.hud.pad.visible and game.hud.telemetry.visible,
			"Park drop-in did not honor the reloaded overlays")
	await _key(KEY_F6)
	_check(game._play != null, "F6 did not start the player recording")
	var replay_before := FileAccess.get_file_as_bytes(Game.LAST_REPLAY)
	_check(not replay_before.is_empty(), "No run was written before watching")
	var play := game._play
	var before := [game._run_tick, game.skier.pos, game.skier.vel, game.skier.assist]
	var before_preview := FileAccess.get_file_as_bytes(Game.SAVE_PATH)
	for key in [KEY_F1, KEY_F2, KEY_F3, KEY_H, KEY_F7]:
		await _key(key)
	_check(_prefs() == [true, false, 1, false, false], "Replay hotkeys did not preview all visual changes")
	_check(before_preview == FileAccess.get_file_as_bytes(Game.SAVE_PATH), "Replay hotkeys changed the profile")
	await _key(KEY_ESCAPE)
	for i in 3:
		await _key(KEY_RIGHT)
	await _key(KEY_ENTER)
	var menu := game.hud.menus
	_check(game.paused and menu.settings_open(), "Could not open pause Settings during playback")
	await _key(KEY_LEFT)  # Preview was Medium; explicitly choose Low.
	for i in 3:
		await _key(KEY_DOWN)
	_check(root.gui_get_focus_owner() == menu._rows["blur"][0], "Pause Settings couldn't reach Speed blur")
	await _key(KEY_RIGHT)
	await _key(KEY_RIGHT)  # Intentionally save it OFF (not just the earlier preview).
	var saved := _saved()
	_check(saved.get_value("settings", "quality", -1) == 0
			and saved.get_value("settings", "speed_blur", true) == false
			and saved.get_value("settings", "hints", false) == true
			and saved.get_value("settings", "input_overlay", true) == false
			and saved.get_value("settings", "jump_telemetry", false) == true,
			"Settings should save explicit edits and leave unrelated previews alone")
	_check(game._play == play and [game._run_tick, game.skier.pos, game.skier.vel, game.skier.assist] == before,
			"Visual settings changed the run under review")
	await _key(KEY_ESCAPE)
	await _key(KEY_F6)
	_check(game.state == Game.State.TITLE and game._play == null and _prefs() == [false, true, 0, false, true],
			"Leaving the replay reverted Settings edits or retained an uncommitted preview")
	await _boot()
	_check(_prefs() == [false, true, 0, false, true],
			"Explicit Settings edits chosen during playback did not survive a restart")
	_check(game.best_score == PARK_BEST and is_equal_approx(game.best_time, RACE_BEST)
			and replay_before == FileAccess.get_file_as_bytes(Game.LAST_REPLAY),
			"Changing a preference affected a replay or race/park record")


func _test_menu() -> void:
	await _key(KEY_ESCAPE)
	await _key(KEY_ENTER)
	var menu := game.hud.menus
	_check(menu.settings_open(), "Esc/Enter did not open Settings")
	# Start and adjust via keyboard, including focus traversal.
	for i in 5:
		await _key(KEY_DOWN)
	_check(root.gui_get_focus_owner() == menu._rows["overlay"][0], "Navigation did not reach Input overlay")
	await _key(KEY_RIGHT)
	await _key(KEY_DOWN)
	_check(root.gui_get_focus_owner() == menu._rows["telemetry"][0], "Navigation did not reach Jump telemetry")
	await _key(KEY_RIGHT)
	await _boot()
	_check(_prefs() == [true, false, 0, false, true],
			"Menu edits to the overlays did not apply after relaunch")
