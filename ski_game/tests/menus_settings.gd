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


func _mouse(button: MouseButton, point: Vector2) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = button
		e.position = point
		e.global_position = point
		e.pressed = down
		root.push_input(e, true)
	await process_frame
	await process_frame


func _responsive_settings() -> void:
	var menus := game.hud.menus
	root.size = Vector2i(1280, 720)
	await process_frame
	await _key(KEY_ESCAPE)
	var screen := root.get_visible_rect()
	_check(menus._title_menu.get_global_rect().is_equal_approx(screen),
			"Title menu shade does not fill the viewport")
	_check(screen.encloses(_focused().get_global_rect()), "Title SETTINGS is off-screen")
	await _key(KEY_ENTER)
	var panel := menus._settings.get_child(0) as PanelContainer
	_check(screen.encloses(panel.get_global_rect()), "Settings is not centered within the viewport")
	var scrolls := panel.find_children("*", "ScrollContainer", true, false)
	if scrolls.is_empty():
		_check(false, "Settings has no way to scroll at large interface size")
		await _key(KEY_ESCAPE)
		await _key(KEY_ESCAPE)
		return
	var list := scrolls[0] as ScrollContainer
	var first: Button = menus._rows["quality"][0]
	var scale_row: Button = menus._rows["ui_scale"][0]
	var music: Button = menus._rows["music"][0]
	var back: Button
	for child: Button in panel.find_children("*", "Button", true, false):
		if child.text == "BACK":
			back = child
	_check(back != null, "Settings has no Back button")
	if back == null:
		return
	_check(not list.get_v_scroll_bar().visible and list.get_global_rect().encloses(music.get_global_rect()),
			"Default-size settings made a visible row require scrolling")
	await _pad(JOY_BUTTON_DPAD_DOWN)
	await _pad(JOY_BUTTON_DPAD_DOWN)
	_check(_focused() == scale_row, "Controller cannot reach interface size")
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	await process_frame
	await process_frame
	screen = root.get_visible_rect()
	var list_rect := list.get_global_rect()
	_check(is_equal_approx(root.content_scale_factor, 1.3) and screen.encloses(panel.get_global_rect())
			and list.get_v_scroll_bar().visible and screen.encloses(back.get_global_rect()),
			"130% settings lost screen bounds, scrolling or pinned Back")
	_check(list_rect.encloses(scale_row.get_global_rect()), "Resizing hid the focused row")
	for i in 3:
		await _pad(JOY_BUTTON_DPAD_UP)
	_check(_focused() == first, "Focus escaped into the title menu at the first row")
	for i in MenuPanel.SETTINGS.size() - 1:
		await _pad(JOY_BUTTON_DPAD_DOWN)
	_check(_focused() == music and list.get_global_rect().encloses(music.get_global_rect()),
			"Controller did not scroll the final row fully into view")
	await _pad(JOY_BUTTON_DPAD_DOWN)
	await _pad(JOY_BUTTON_DPAD_DOWN)
	_check(_focused() == back, "Focus escaped into the title menu at the last row")
	var volume: int = game.volumes.music
	await _mouse(MOUSE_BUTTON_LEFT, music.get_global_rect().get_center())
	_check(game.volumes.music == mini(volume + 1, Game.VOLUME_STEPS), "Mouse could not change the last setting")
	for i in 12:
		await _mouse(MOUSE_BUTTON_WHEEL_UP, list.get_global_rect().get_center())
	_check(list.scroll_vertical == 0 and list.get_global_rect().encloses(first.get_global_rect()),
			"Mouse wheel cannot return to the top row")
	for i in 12:
		await _mouse(MOUSE_BUTTON_WHEEL_DOWN, list.get_global_rect().get_center())
	_check(list.scroll_vertical > 0 and list.get_global_rect().encloses(music.get_global_rect()),
			"Mouse wheel cannot reach the last row")
	root.size = Vector2i(1024, 768)
	await process_frame
	await process_frame
	await process_frame
	_check(not list.get_v_scroll_bar().visible and list.get_global_rect().encloses(first.get_global_rect())
			and list.get_global_rect().encloses(music.get_global_rect()),
			"A taller window did not restore the full settings list")
	root.size = Vector2i(1280, 720)
	await process_frame
	await process_frame
	await _mouse(MOUSE_BUTTON_LEFT, back.get_global_rect().get_center())
	_check(not menus.settings_open() and _focus_text() == "SETTINGS", "Mouse Back did not restore the title selection")
	await _key(KEY_ESCAPE)


func _run() -> void:
	var normal_dir := ProjectSettings.globalize_path("user://")
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name",
			"Summit Line menu regression %d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var test_dir := ProjectSettings.globalize_path("user://")
	if test_dir == normal_dir or DirAccess.make_dir_recursive_absolute(test_dir) != OK:
		push_error("Could not isolate the menu test profile")
		quit(1)
		return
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
	await _responsive_settings()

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
