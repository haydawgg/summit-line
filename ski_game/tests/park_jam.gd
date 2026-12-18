extends SceneTree
## Actual game/menu, normal input sampling, full downhill physics. No teleports.
const Game = preload("res://scripts/main.gd")
var game: Game = preload("res://main.tscn").instantiate()
var failed := false
var route_times: Array[float] = []
var capture_dir := ""


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()


func pad(button: JoyButton) -> void:
	for down in [true, false]:
		var event := InputEventJoypadButton.new()
		event.device = 4
		event.button_index = button
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()


func hold(action: String, amount: float) -> void:
	if amount > 0.001:
		Input.action_press(action, clampf(amount, 0.0, 1.0))
	else:
		Input.action_release(action)


## Lane-following test driver, entirely through the same sampled input as a player.
func steer(lane: float) -> void:
	var s := game.skier
	var z := s.pos.z
	var far := 13.0
	var aim := 0.0
	if z > 263.0 and z < 349.0:
		aim = lane
	var goal := game.terrain.center_x(z + far) + aim
	var err := wrapf(atan2(goal - s.pos.x, far) - atan2(s.vel.x, s.vel.z), -PI, PI)
	var stick := clampf(-err * 4.5, -1.0, 1.0)
	if s.airborne or z < 270.0:
		stick = 0.0
	elif s.on_rail:
		stick = clampf(-s.rail_bal * 3.0 - s.rail_bal_v, -0.8, 0.8)
	var raw := (0.14 + 0.86 * sqrt(absf(stick))) * signf(stick) if absf(stick) > 0.005 else 0.0
	hold("lower_left", -raw)
	hold("lower_right", raw)
	# Regulate speed on the long approach to L. Pop onto the down rail.
	hold("brake", 1.0 if s.grounded and s.speed > 17.0 and z > 269.0 and z < 409.0 else 0.0)
	hold("pop", 1.0 if lane < 0.0 and z > 328.0 and z < 331.0 else 0.0)
	hold("grab_l", 1.0 if s.airborne and s.air_t > 0.1 and s.air_t < 0.6 and not s.on_rail else 0.0)


func ride(lane: float, watch := false) -> void:
	for i in 9000:
		if game.state != Game.State.RACE:
			break
		if not watch:
			steer(lane)
		game._tick(Game.SUBSTEP)
	for a in ["lower_left", "lower_right", "brake", "pop", "grab_l"]:
		Input.action_release(a)
	print("PARK JAM ", game.jam.attempt, " lane ", lane, " ", game.jam.reason, " t=", game.race_time,
			" ", game.jam.points, " landed=", game.jam.landed, " route=", game.jam.route)
	check(game.state == Game.State.FINISHED, "No scorecard")


## Direct --script runs must be as harmless to a real profile as the CI wrapper.
func isolated_profile() -> String:
	var original := ProjectSettings.globalize_path("user://")
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name",
			"Summit Line Park Jam QA %d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var path := ProjectSettings.globalize_path("user://")
	if path == original or DirAccess.make_dir_recursive_absolute(path) != OK:
		return ""
	return path


func remove_profile(path: String) -> void:
	var folder := path.path_join("replays")
	if DirAccess.dir_exists_absolute(folder):
		for file in DirAccess.get_files_at(folder):
			DirAccess.remove_absolute(folder.path_join(file))
		DirAccess.remove_absolute(folder)
	DirAccess.remove_absolute(path.path_join("summit_line.cfg"))
	DirAccess.remove_absolute(path)


func _run() -> void:
	var profile := isolated_profile()
	if profile.is_empty():
		push_error("Could not isolate the Park Jam QA profile")
		quit(2)
		return
	root.size = Vector2i(1600, 900)
	root.add_child(game)
	game.set_process(false)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--jam-capture="):
			capture_dir = arg.trim_prefix("--jam-capture=")
	var ordinary := Replay.new()
	game.last_replay = ordinary
	game.best_score = 418
	game.spawn_i = 3
	game.spawn_switch = true
	game.has_marker = true
	game.marker_pos = game.terrain.course_point(51, 6)
	var marker := game.marker_pos
	var j := game.jam
	# A live, unsealed slot must accept the first landed fork and nothing after.
	var judge := ParkJam.new()
	judge.setup(game.terrain)
	judge.begin(1, false, [])
	var ids := judge.rails.keys()
	var trick := {"name": "50/50", "points": 100}
	check(judge.credit({"kind": "air", "rail": {"idx": ids[0]}}, trick, 1), "First fork denied")
	check(not judge.credit({"kind": "air", "rail": {"idx": ids[0]}}, trick, 2)
			and not judge.credit({"kind": "air", "rail": {"idx": ids[1]}}, trick, 3)
			and judge.points == [0, 100, 0], "Same or alternate fork double-counted")
	j.record = []
	var stats := game.progress.stat_lines()
	await process_frame
	check("PARK JAM" in game.hud.title_hint.text, "No Park title shortcut")
	pad(JOY_BUTTON_DPAD_DOWN)
	check(j.active and j.attempt == 1 and game.state == Game.State.RACE, "Pad drop-in failed")
	key(KEY_T)
	check(not game.has_marker, "Jam accepted a marker")
	for lane in [11.0, -10.0, 0.0]:
		var n := j.attempt
		var before := j.record.duplicate()
		var previous_jib := j.record_route
		ride(lane)
		route_times.append(game.race_time)
		check(j.reference == before and j.reference_route == previous_jib, "Comparison used current, mislabeled or mixed records")
		check(j.landed == [true, lane != 0.0, true], "Incorrect feature attribution for lane %s" % lane)
		if lane != 0.0:
			check(j.route == ("long box" if lane > 0.0 else "down rail"), "Wrong fork")
		check(j.takes.size() == n, "Not one scorecard per attempt")
		if capture_dir != "":
			check(game.last_replay.save(capture_dir.path_join("jam-%d.replay" % n)) == OK, "Failed to export QA replay")
		if n == 1:
			# Duplicate rails, either fork, and later frames may not be banked again.
			var before_dup := j.points.duplicate()
			for id in j.rails:
				check(not j.credit({"kind": "air", "rail": {"idx": id}}, {"name": "slide", "points": 999999}, game._run_tick), "Closed attempt took a duplicate")
			check(j.points == before_dup, "Duplicate changed sealed score")
			var row := j.points.duplicate()
			var end := game.skier.pos
			await process_frame # Flush the live record before the replay.
			var profile_bytes := FileAccess.get_file_as_bytes(Game.SAVE_PATH)
			key(KEY_F5)
			var files := DirAccess.get_files_at(Game.REPLAY_DIR)
			check(files.size() == 1 and files[0].begins_with("park_jam_"), "F5 overwrote or mislabeled the full-run slot")
			var saved := Replay.load_file(Game.REPLAY_DIR.path_join(files[0])) if not files.is_empty() else null
			check(saved != null and saved.header.jam_attempt == 1 and saved.length == game._run_tick, "F5 lost the terminal tick or header")
			var actual_best := j.record.duplicate()
			j.record = [0, 0, 1] # A better imported replay must not become this player's best.
			if saved != null:
				game.start_replay(saved)
			else:
				pad(JOY_BUTTON_LEFT_STICK)
			ride(lane, true)
			pad(JOY_BUTTON_DPAD_RIGHT)
			check(j.shown_take().replay == saved, "A similarly numbered imported take selected a local recording")
			check(j.playback and j.selected == -1 and j.points == row and game.skier.pos == end, "Live and replay diverged")
			await process_frame
			check((j.takes.size() == 1 and j.takes[0].points == row) and j.record == [0, 0, 1]
					and FileAccess.get_file_as_bytes(Game.SAVE_PATH) == profile_bytes, "Replay modified the series/profile")
			j.record = actual_best
		if n < 3:
			if n == 1:
				key(KEY_R)
			else:
				key(KEY_F6)
				for i in 240:
					game._tick(Game.SUBSTEP)
				pad(JOY_BUTTON_Y)
				check(game._play == null and j.attempt == 3 and j.takes.size() == 2,
						"Retry from the middle of a replay lost or consumed a live try")
	check(j.attempt == 3 and j.takes.size() == 3 and j.series_winner() >= 0, "Missing final best line")
	check(j.record == j.takes[j.series_winner()].points and j.record[2] < j.takes[2].points[2],
			"Personal best mixed the highest slots from different runs")
	await process_frame
	var cf := ConfigFile.new()
	check(cf.load(Game.SAVE_PATH) == OK and cf.get_value("park_jam", "best_line", []) == j.record
			and cf.get_value("park_jam", "best_jib", "") == j.record_route, "Jam record did not persist")
	check(game.best_score == 418 and game.progress.stat_lines() == stats, "Jam polluted non-jam progress")
	# A normal three-run series: the winner happened first and the last take
	# missed its fork. Keep both, not a composite or just the last input buffer.
	var profile_before_review := FileAccess.get_file_as_bytes(Game.SAVE_PATH)
	var run1: ParkJam.Take = j.takes[0]
	var run2: ParkJam.Take = j.takes[1]
	var run3: ParkJam.Take = j.takes[2]
	check(j.series_winner() == 0 and j.shown_take() == run3
			and game._replay_candidate() == run3.replay, "Finishing did not initially show the actual last run")
	pad(JOY_BUTTON_DPAD_RIGHT) # Wrap to the best take.
	check(j.shown_take() == run1 and run1.reference.is_empty() and run1.route == "long box"
			and game._replay_candidate() == run1.replay, "Pad could not select the original winning take")
	var existing := DirAccess.get_files_at(Game.REPLAY_DIR)
	pad(JOY_BUTTON_X)
	var copies := 0
	for path in DirAccess.get_files_at(Game.REPLAY_DIR):
		if path not in existing:
			copies += 1
			var copy := Replay.load_file(Game.REPLAY_DIR.path_join(path))
			check(copy != null and copy.header == run1.replay.header and copy.length == run1.replay.length
					and copy.ticks == run1.replay.ticks and copy.events == run1.replay.events
					and copy.values == run1.replay.values, "X saved a different input stream than the selected winner")
	check(copies == 1, "Pad save did not create exactly one new copy")
	key(KEY_LEFT)
	check(j.shown_take() == run3 and not run3.landed[1], "Left could not revisit the last take")
	pad(JOY_BUTTON_DPAD_LEFT)
	check(j.shown_take() == run2 and run2.reference == run1.points and run2.reference_route == "long box"
			and run2.route == "down rail", "Review mixed routes or used a non-frozen comparison")
	key(KEY_F6)
	for i in 240:
		game._tick(Game.SUBSTEP)
	pad(JOY_BUTTON_X)
	check(game.state == Game.State.FINISHED and game._play == null and j.shown_take() == run2
			and j.points == run2.points and j.takes.size() == 3, "Stopping a take on the pad lost the scorecards")
	key(KEY_F6)
	for i in 120:
		game._tick(Game.SUBSTEP)
	key(KEY_F6)
	check(game.state == Game.State.FINISHED and j.shown_take() == run2 and game._play == null,
			"Keyboard stop left the series or manufactured a result")
	key(KEY_F6)
	check(game._play == run2.replay, "F6 ignored the selected middle take")
	ride(0.0, true)
	check(j.selected == 1 and j.points == run2.points, "Middle take did not return to its own scorecard")
	key(KEY_LEFT)
	pad(JOY_BUTTON_LEFT_STICK)
	check(game._play == run1.replay, "L3 ignored the selected winner")
	ride(0.0, true)
	await process_frame
	check(j.selected == 0 and j.shown_take() == run1 and j.points == run1.points
			and game._run_tick == run1.replay.length, "Winning take did not replay to the original terminal tick")
	check(j.takes.size() == 3 and j.series_winner() == 0 and j.record == run1.points
			and FileAccess.get_file_as_bytes(Game.SAVE_PATH) == profile_before_review,
			"Reviewing or saving selected takes changed the series or profile")
	pad(JOY_BUTTON_Y)
	check(j.attempt == 1 and j.takes.is_empty() and j.shown_take() == null, "New series kept old takes")
	key(KEY_R)
	game._tick(Game.SUBSTEP)
	check(j.reason == "RUN ENDED" and (j.takes.size() == 1 and j.takes[0].points == [0, 0, 0]), "Reset did not consume one try")
	key(KEY_F6)
	game._tick(Game.SUBSTEP)
	check(j.playback and j.reason == "RUN ENDED" and j.takes.size() == 1, "Reset replay diverged")
	key(KEY_R)
	hold("upper_back", 1.0)
	for i in 3000:
		game._tick(Game.SUBSTEP)
		if game.state == Game.State.FINISHED:
			break
	hold("upper_back", 0.0)
	check(j.reason == "BAILED" and j.takes.size() == 2, "Bail did not consume exactly one try")
	pad(JOY_BUTTON_BACK)
	check(not j.active and game.state == Game.State.TITLE and game.last_replay == ordinary and game.spawn_switch
			and game.spawn_i == 3 and game.has_marker and game.marker_pos == marker, "Jam did not restore normal Park")
	key(KEY_K)
	check(j.active and j.attempt == 1, "Keyboard drop-in failed")
	key(KEY_BACKSPACE)
	key(KEY_TAB)
	while game._switching:
		await process_frame
	key(KEY_K)
	check(game.mode == Game.Mode.RACE and not j.active and game.state == Game.State.TITLE, "Park Jam leaked into Race")
	game.free()
	remove_profile(profile)
	print("Park Jam routes (simulated s) ", route_times, "  ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
