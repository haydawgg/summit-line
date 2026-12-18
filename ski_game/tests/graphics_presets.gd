extends SceneTree
## Exercise the actual F3 control on the native game, including a full cycle.
## The test runner supplies isolated user data; direct invocation also gets a fresh profile.
const Game = preload("res://scripts/main.gd")
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _f3() -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_F3
		event.physical_keycode = KEY_F3
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
	await process_frame


func _run() -> void:
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name", "Summit Line preset test %d" % OS.get_process_id())
	var profile := ProjectSettings.globalize_path("user://")
	DirAccess.make_dir_recursive_absolute(profile)
	var game: Game = load("res://main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	await process_frame
	var tiers := [2, 1, 0, 2]
	for index in tiers.size():
		var q: int = tiers[index]
		_check(game.quality == q, "F3 did not select graphics tier %d" % q)
		var mode := DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if q == 2 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		_check(game.sun.directional_shadow_mode == mode, "Wrong shadow-map layout on tier %d" % q)
		_check(is_equal_approx(game.sun.directional_shadow_split_1, 0.15 if q == 1 else 0.03),
				"Near shadow coverage leaked between tiers (%d)" % q)
		_check(is_equal_approx(game.sun.directional_shadow_max_distance, [200.0, 240.0, 360.0][q]), "Wrong shadow reach (%d)" % q)
		_check(game.sun.shadow_enabled and is_equal_approx(game.sun.light_angular_distance, 0.6), "Sun shadows changed (%d)" % q)
		_check(game.env.ssao_enabled == (q > 0) and game.env.glow_enabled == (q > 0)
				and game.valley_mist.visible == (q > 0), "Atmosphere changed on tier %d" % q)
		if index + 1 < tiers.size():
			await _f3()
	await process_frame
	var cf := ConfigFile.new()
	_check(cf.load(Game.SAVE_PATH) == OK and cf.get_value("settings", "quality", -1) == 2, "F3 did not save the restored High preset")
	game.free()
	var config := ProjectSettings.globalize_path(Game.SAVE_PATH)
	if FileAccess.file_exists(config):
		DirAccess.remove_absolute(config)
	if DirAccess.get_files_at(profile).is_empty() and DirAccess.get_directories_at(profile).is_empty():
		DirAccess.remove_absolute(profile)
	print("Graphics preset F3 cycle: %s" % ("passed" if failures == 0 else "%d failed" % failures))
	quit(1 if failures else 0)
