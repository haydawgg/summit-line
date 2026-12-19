extends SceneTree
## Real First Line drop-ins. Distinguish a trick near a kicker from clearing
## that kicker. Uses its own throwaway profile, including direct --script runs.

const Game = preload("res://scripts/main.gd")
var game: Game
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failures += 1


func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _tap(code: Key) -> void:
	_key(code, true)
	_key(code, false)


func _ride(bypass: bool, late: bool) -> void:
	_tap(KEY_R)
	_check(game.line_practice and game.state == Game.State.RACE, "First Line not started")
	var s := game.skier
	var ramp: Dictionary = game.terrain.features[0]
	var turn := -1
	var charged := false
	var released := false
	var seen := 0
	var early := false
	var shoulder := false
	var clean_clear := false
	var late_release := false
	for tick in 240 * 35:
		if game.state != Game.State.RACE:
			break
		if bypass and turn < 0 and s.pos.z >= 35.0:
			_key(KEY_D, true)
			turn = tick
		if turn >= 0 and tick == turn + 50:
			_key(KEY_D, false)
		if not charged and s.pos.z >= (ramp.z0 if late else 77.0):
			_key(KEY_CTRL, true)
			charged = true
		if not released and ((s.airborne and s.air_t >= 0.05) if late else s.pos.z >= 80.0):
			_key(KEY_CTRL, false)
			released = true
		game._tick(Game.SUBSTEP)
		if game.jump_log.size() == seen:
			continue
		seen = game.jump_log.size()
		var jump: Dictionary = game.jump_log.back()
		var takeoff: Vector3 = jump.pos
		if takeoff.z > ramp.lip + 1.0 or jump.result != "clean":
			continue
		if s.pos.z < ramp.lip:
			early = true
			_check(not game.hud.line_landings[0], "A hop landing on the approach earned S")
		elif s.pos.z >= ramp.lip + ramp.t:
			var offset := takeoff.x - game.terrain.center_x(takeoff.z)
			if absf(offset) > float(ramp.w) * 0.5:
				shoulder = true
				_check(not game.hud.line_landings[0], "Leaving the side of the ramp earned S")
			else:
				clean_clear = true
				late_release = jump.get("late", 0.0) > 0.0
				_check(game.hud.line_landings[0], "Cleared the S deck without getting credit")
	_key(KEY_CTRL, false)
	_key(KEY_D, false)
	_check(game.state == Game.State.FINISHED, "No result card")
	_check((early or late) and (shoulder if bypass else clean_clear) and (not late or late_release),
			"Input route no longer includes the intended takeoffs")
	var badges := game.hud.line_landings.duplicate()
	_check(badges[0] == (not bypass), "Result card credited the wrong S")
	if bypass:
		# The shoulder route is outside the actual deck yet within the looser
		# telemetry range. Verify the same judgement on an ordinary F6 replay.
		var live := [game.score, game.race_time]
		var recorded := game.last_replay
		_check(recorded.header.get("first_line_judging", 0) == Game.FIRST_LINE_DECK_JUDGING,
				"New First Line recording missing its judgement version")
		for legacy in [false, true]:
			if not legacy:
				_tap(KEY_F6)
			else:
				# Identical inputs, recorded with the historical loose stamp rule.
				recorded.header.erase("first_line_judging")
				game.start_replay(recorded)
			_check(game._play == recorded, "No recording to review")
			for frame in 30 * 35:
				if game.state != Game.State.RACE:
					break
				game._process(1.0 / 30.0)
			var expected := [true, false, false] if legacy else badges
			_check(game.state == Game.State.FINISHED and game.hud.line_landings == expected
					and [game.score, game.race_time] == live, "Wrong scorecard for historical judging rules")


func _run() -> void:
	var original := ProjectSettings.globalize_path("user://")
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name",
			"Summit Line feature credit %d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var dir := ProjectSettings.globalize_path("user://")
	if dir == original or DirAccess.make_dir_recursive_absolute(dir) != OK:
		push_error("Could not isolate the First Line test profile")
		quit(2)
		return
	game = preload("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	await process_frame
	_ride(false, false)
	_ride(true, false)
	_ride(false, true)
	game.free()
	if FileAccess.file_exists(dir.path_join("summit_line.cfg")):
		DirAccess.remove_absolute(dir.path_join("summit_line.cfg"))
	DirAccess.remove_absolute(dir)
	print("First Line feature credit ", "passed" if failures == 0 else "FAILED")
	quit(0 if failures == 0 else 1)
