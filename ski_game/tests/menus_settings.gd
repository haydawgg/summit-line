extends SceneTree
## godot --headless --path ski_game --script res://tests/menus_settings.gd
## The pause, title and settings menus must be usable without a keyboard's
## F-keys, never quit on a single press, keep menu navigation away from the
## rider, and persist device settings. The race ghost follows a kept take.

const Game = preload("res://scripts/main.gd")
const DT := Game.SUBSTEP

var game: Game
var failures := 0
var quit_requested := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error(what)


## Menus lay out on the next frame, like in the game: let one pass after
## each press so focus navigation sees real button positions.
func _key(code: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = down
		Input.parse_input_event(e)
		Input.flush_buffered_events()
	await process_frame


func _pad(button: JoyButton) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.device = 0
		e.button_index = button
		e.pressed = down
		Input.parse_input_event(e)
		Input.flush_buffered_events()
	await process_frame


func _focused() -> Control:
	return root.gui_get_focus_owner()


func _focus_text() -> String:
	var f := _focused()
	return (f as Button).text if f is Button else ""


func _run() -> void:
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name",
			"Summit Line menu regression %d" % OS.get_process_id())
	var test_dir := ProjectSettings.globalize_path("user://")
	DirAccess.make_dir_recursive_absolute(test_dir)
	root.size = Vector2i(1600, 900)
	game = Game.new()
	root.add_child(game)
	game.set_process(false)
	await process_frame
	var menus := game.hud.menus

	# Title: Esc opens a menu instead of quitting; quitting needs a confirm.
	await _key(KEY_ESCAPE)
	_check(menus.is_open() and _focus_text() == "SETTINGS", "Esc on the title did not open the title menu")
	await _key(KEY_DOWN)
	_check(_focus_text() == "CHALLENGES", "Arrow keys did not move through the title menu")
	await _key(KEY_DOWN)
	await _key(KEY_DOWN)
	_check(_focus_text() == "QUIT GAME", "QUIT GAME is not after STATS in the title menu")
	await _key(KEY_ENTER)
	_check(menus.confirming() and _focus_text() == "KEEP PLAYING",
			"Quit did not ask first, or the safe answer was not focused")
	await _key(KEY_ESCAPE)
	_check(not menus.confirming() and menus.is_open(), "Esc did not back out of the quit question")
	await _key(KEY_ESCAPE)
	_check(not menus.is_open() and game.state == Game.State.TITLE, "Esc did not close the title menu")
	_check(game.mode == Game.Mode.PARK, "Menu arrows leaked into a mode switch")

	# Settings from a controller: Back opens the title menu, A picks.
	await _pad(JOY_BUTTON_BACK)
	_check(menus.is_open(), "Back on the title did not open the menu")
	await _pad(JOY_BUTTON_A)
	_check(menus.settings_open(), "A on SETTINGS did not open settings")
	_check(_focused() == menus._rows["quality"][0], "Settings did not open on its first line")
	await _key(KEY_DOWN)
	_check(_focused() == menus._rows["fullscreen"][0], "Down did not move to the next setting")
	var before := game.volumes.master as int
	(menus._rows["master"][0] as Control).grab_focus()
	await _key(KEY_LEFT)
	_check(game.volumes.master == before - 1, "Left did not lower the master volume")
	await _key(KEY_ESCAPE)
	await _key(KEY_ESCAPE)
	await process_frame
	var cf := ConfigFile.new()
	cf.load(Game.SAVE_PATH)
	_check(cf.get_value("audio", "master", -1) == before - 1, "Master volume was not saved")

	# Pause: a focused button row; menu arrows never reach the rider.
	await _key(KEY_ENTER)
	for i in 720:
		if game.state != Game.State.COUNTDOWN:
			break
		game._tick(DT)
	await _key(KEY_ESCAPE)
	_check(game.paused and _focus_text() == "RESUME", "Pause did not focus RESUME")
	await _key(KEY_RIGHT)
	_check(_focus_text() == "WATCH REPLAY", "Right did not move along the pause menu")
	_check(game.skier.in_rx == 0.0, "A menu arrow reached the rider's upper body")
	for i in 3:
		await _key(KEY_RIGHT)
	_check(_focus_text() == "QUIT TO TITLE", "Pause menu order changed")
	await _key(KEY_ENTER)
	_check(game.state == Game.State.TITLE and not game.paused, "QUIT TO TITLE did not leave the run")
	_check(root.gui_get_focus_owner() == null, "A hidden pause button kept focus")

	# The ghost replays a kept take by tick and hides past its end.
	var ghost := game.ghost
	ghost.begin_take()
	for tick in 40:
		game.skier.pos = Vector3(0, 0, tick)
		ghost.sample(tick, game.skier)
	ghost.keep_take()
	ghost.show_at(18, true)
	_check(ghost.visible and is_equal_approx(ghost.position.z, 18.0), "Ghost not at the matching tick")
	ghost.show_at(18, false)
	_check(not ghost.visible, "Ghost showed with the setting off")
	ghost.show_at(400, true)
	_check(not ghost.visible, "Ghost showed past the end of its run")

	game.free()
	for sub in ["replays", ""]:
		var dir := test_dir.path_join(sub)
		if DirAccess.dir_exists_absolute(dir):
			for file in DirAccess.get_files_at(dir):
				DirAccess.remove_absolute(dir.path_join(file))
			DirAccess.remove_absolute(dir)
	print("Menus and settings: %s" % ("passed" if failures == 0 else "%d failed" % failures))
	quit(1 if failures else 0)
