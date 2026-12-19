extends SceneTree
## godot --headless --path ski_game --script res://tests/replay_reliability.gd
## Full Park/Race with game inputs, in a throwaway profile.

const Game = preload("res://scripts/main.gd")
const MAX_RUN_TICKS := 240 * 180
const DT := Game.SUBSTEP


class Session extends Game:
	var builds := 0

	func _daily_seed() -> int:
		return 20261219  # 38 gates; Classic has 36. Stable across test dates.

	func _build_world(m: int) -> void:
		builds += 1
		super._build_world(m)


var game: Session
var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(what)


func _tap(code: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.pressed = down
		Input.parse_input_event(e)
		Input.flush_buffered_events()


func _axis(axis: JoyAxis, strength: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = 4
	e.axis = axis
	e.axis_value = strength
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _steps(n: int) -> void:
	for i in n:
		game._tick(DT)


func _drop_in() -> void:
	_tap(KEY_ENTER)
	for i in 720:
		if game.state != Game.State.COUNTDOWN:
			break
		_steps(1)
	_check(game.state == Game.State.RACE and game._rec != null, "No live recording after countdown")


## Steer the next gate using the real left-stick/trigger events. This is not
## the game's automation mode: the normal Race result can persist a record.
func _drive_race() -> void:
	var skier := game.skier
	var z := skier.pos.z + 26.0
	var d := 0.0
	if game.next_gate < game.course.gates.size():
		var gate: Dictionary = game.course.gates[game.next_gate]
		if float(gate.z) - skier.pos.z < 70.0:
			z = gate.z
			d = gate.d * 0.85
	var desired := atan2(game.terrain.center_x(z) + d - skier.pos.x, z - skier.pos.z)
	var error := wrapf(desired - atan2(skier.vel.x, skier.vel.z), -PI, PI)
	var logical := 0.0 if skier.airborne else clampf(-error * 3.0, -1.0, 1.0)
	var raw := signf(logical) * lerpf(Game.STICK_DEAD_LEG, 1.0, pow(absf(logical), 1.0 / Game.STICK_CURVE))
	_axis(JOY_AXIS_LEFT_X, raw)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0 if not skier.airborne and absf(error) < 0.1 else 0.0)


func _finish_live(drive := false, sectors_by_crossing := {}) -> void:
	var remaining: Dictionary = sectors_by_crossing.duplicate()
	for i in MAX_RUN_TICKS:
		if game.state != Game.State.RACE:
			break
		if drive and i % 16 == 0:
			_drive_race()
		_steps(1)
		if remaining.has(game.next_gate):
			game._process(0.0)
			var expected := "SECTOR  %d / 4" % remaining[game.next_gate]
			_check(game.hud.race_panel._sector_caption() == expected,
					"Next gate after crossing %d should show %s" % [game.next_gate, expected])
			remaining.erase(game.next_gate)
	_check(game.state == Game.State.FINISHED, "Run never reached its normal results")
	if not sectors_by_crossing.is_empty():
		_check(remaining.is_empty(), "Did not observe every live sector boundary")
	if drive:
		_axis(JOY_AXIS_LEFT_X, 0.0)
		_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)


## Play back to the finish tick, where the result must match the live run.
func _watch_to_finish() -> void:
	for i in MAX_RUN_TICKS:
		if game.state != Game.State.RACE:
			break
		_steps(1)


## Past its last recorded tick, a finished replay coasts hands-off to a stop
## under the results instead of freezing the skier at finish-line speed.
func _coasts_to_stop(run: Replay, what: String) -> void:
	var finish_z := game.skier.pos.z
	_steps(960)
	_check(game.state == Game.State.FINISHED and game.hud.finish_box.visible and game._play == run
			and game._run_tick > run.length and game.skier.speed < 0.3 and game.skier.pos.z > finish_z,
			what + " replay froze at the finish instead of coasting to a stop")


func _result() -> Array:
	var s := game.skier
	return [s.pos, s.vel, s.body_basis, game.race_time, game.score, game.penalty, game.bonus,
		game.gates_passed, game.gates_missed, game.pace.splits]


func _copies() -> PackedStringArray:
	var path := ProjectSettings.globalize_path(Game.REPLAY_DIR)
	if not DirAccess.dir_exists_absolute(path):
		return PackedStringArray()
	var names := DirAccess.get_files_at(path)
	var files := PackedStringArray()
	for file in names:
		if file != "last.replay" and file.ends_with(".replay"):
			files.append(file)
	return files


func _copy(prefix := "park_") -> Replay:
	var before := _copies()
	_tap(KEY_F5)
	var after := _copies()
	_check(after.size() == before.size() + 1, "F5 did not create a fresh file")
	for file in after:
		if file not in before:
			_check(file.begins_with(prefix), "Wrong replay copy name")
			return Replay.load_file(Game.REPLAY_DIR.path_join(file))
	return null


func _same_run(a: Replay, b: Replay) -> bool:
	return a != null and b != null and a.header == b.header and a.ticks == b.ticks \
			and a.values == b.values and a.events == b.events and a.length == b.length


func _live_setup() -> Array:
	return [game.assist, game.spawn_i, game.spawn_switch, game.has_marker, game.marker_pos, game.marker_yaw,
		game.quality, game.hud.blur_enabled, game.hud.hints_enabled, game.best_score, game.best_time]


func _profile() -> PackedByteArray:
	return FileAccess.get_file_as_bytes(Game.SAVE_PATH)


func _run() -> void:
	var player_dir := ProjectSettings.globalize_path("user://")
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name",
			"Summit Line replay regression %d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var test_dir := ProjectSettings.globalize_path("user://")
	if test_dir == player_dir or DirAccess.make_dir_recursive_absolute(test_dir) != OK:
		push_error("Could not isolate the replay test profile")
		quit(1)
		return
	root.size = Vector2i(1600, 900)
	game = Session.new()
	root.add_child(game)
	game.set_process(false)
	await process_frame
	await _park()
	_sector_partitions()
	await _race_and_transitions()
	await _imported_practice()
	game.free()
	var replay_path := test_dir.path_join("replays")
	if DirAccess.dir_exists_absolute(replay_path):
		for file in DirAccess.get_files_at(replay_path):
			DirAccess.remove_absolute(replay_path.path_join(file))
		DirAccess.remove_absolute(replay_path)
	DirAccess.remove_absolute(test_dir.path_join("summit_line.cfg"))
	DirAccess.remove_absolute(test_dir)
	print("Replay reliability: %d checks, %d failed" % [checks, failures])
	quit(1 if failures else 0)


func _park() -> void:
	_check(game.last_replay == null and not FileAccess.file_exists(Game.LAST_REPLAY), "Dirty first-run fixture")
	_drop_in()
	# A varied take with recorded assist/stance/launch-speed changes and a
	# different live setup for playback. Ride the normal Park to the end.
	_tap(KEY_F4)
	_tap(KEY_Z)
	_tap(KEY_BRACKETRIGHT)
	await process_frame
	var during := _copy()
	var snapshot_ticks := during.length if during != null else 0
	_check(snapshot_ticks > 0 and game._rec != null and _same_run(during, game._rec),
			"Mid-run F5 did not snapshot the actual recording")
	var profile_before_finish := _profile()
	_finish_live()
	var park := game.last_replay
	var frozen_tick := game._run_tick
	var live := _result()
	_check(park != null and park.length == game._run_tick and park.header.mode == Game.Mode.PARK
			and game._rec == null and park.length > snapshot_ticks, "First Park run was not sealed")
	_check(not FileAccess.file_exists(Game.LAST_REPLAY) and _profile() == profile_before_finish,
			"Terminal tick wrote to disk synchronously")
	_check(game.best_score > 0, "The live Park score did not set a record")
	_check(_same_run(_copy(), park) and _same_run(_copy(), park),
			"First Park result did not save two independent copies of the same take")
	await process_frame
	await process_frame
	_check(_same_run(Replay.load_file(Game.LAST_REPLAY), park), "Deferred Park autosave missing")
	_check(_profile() != profile_before_finish, "Live Park best was not saved")
	_check(game.hud._replay_notice.visible and not game.hud._replay_notice.get_global_rect().intersects(
			game.hud.finish_box.get_global_rect()), "F5 confirmation overlaps Park results")
	_steps(960)
	_check(park != null and park.length == frozen_tick and game._run_tick > frozen_tick,
			"Post-finish coast extended the sealed recording")
	# A different profile with a lower best: merely watching must not be a
	# new record, even though the exact same ride would win in live Park.
	game.best_score = 1
	_tap(KEY_F4)
	_tap(KEY_F4)
	_tap(KEY_Z)
	_tap(KEY_BRACKETRIGHT)
	_tap(KEY_T)
	await process_frame
	var setup := _live_setup()
	var profile := _profile()
	_check(game.has_marker and not game.spawn_switch and game.assist == 0, "Player fixture not distinct")
	_tap(KEY_F6)
	_check(game._play == park and game.assist == 0, "F6 did not pick the exact saved Park recording")
	_steps(2)
	_check(game.skier.assist == 1 and game.assist == 0, "Recorded assist event leaked into profile")
	for key in [KEY_H, KEY_F2, KEY_F3]:
		_tap(key)
	_watch_to_finish()
	_check(game.state == Game.State.FINISHED and game._play == park and game._run_tick == frozen_tick
			and _result() == live, "Park replay did not reach the identical result")
	_coasts_to_stop(park, "Park")
	await process_frame
	_check(game.best_score == 1 and _profile() == profile, "Playback wrote the Park record or settings")
	_tap(KEY_F6)
	_check(game.state == Game.State.TITLE and _live_setup() == setup and game.last_replay == park
			and _profile() == profile, "Ending playback changed the next Park run or file")
	_tap(KEY_F6)
	_steps(7)
	_tap(KEY_ESCAPE)
	_tap(KEY_F6)
	await process_frame
	_check(_live_setup() == setup and _profile() == profile and not game.paused
			and not game.hud.pause_box.visible and game.hud.title_box.visible,
			"Early exit from paused replay leaked state or left the menu paused")


func _sector_partitions() -> void:
	# Check both divisible and uneven gate totals. Timing uses one full-run
	# reference and the same partition as the live gate ruler.
	for gate_count in range(32, 45):
		var pace := RacePace.new()
		pace.begin(gate_count)
		for gate in gate_count:
			pace.cross(gate, true, (gate + 1) * 2.0)
		var finish_time := 2.0 * gate_count + 4.0
		pace.finish(finish_time, true)
		var rows := pace.sectors()
		var match_grid := rows.size() == 4
		var covered := 0
		var timed := 0.0
		for sector in rows.size():
			var row: Dictionary = rows[sector]
			match_grid = match_grid and row.start == covered + 1
			for gate in range(row.start - 1, row.end):
				match_grid = match_grid and RacePace.sector_for_gate(gate_count, gate) == sector
				covered += 1
			timed += row.time
		_check(match_grid and covered == gate_count and timed == finish_time
				and RacePace.sector_for_gate(gate_count, gate_count) == 3,
				"Bad live/timing sector partition for %d gates" % gate_count)


func _race_and_transitions() -> void:
	var park := game.last_replay
	var builds := game.builds
	_tap(KEY_TAB)
	_tap(KEY_F6)
	_tap(KEY_ENTER)
	_check(game._switching and game.hud.loading_label.visible, "Tab did not own the loading transition")
	while game._switching:
		await process_frame
	_check(game.builds == builds + 1 and game.mode == Game.Mode.RACE and game.state == Game.State.TITLE
			and game._play == null, "F6/Enter interrupted Tab or built a second course")
	# Inverse order: a cross-course replay owns this transition, regardless
	# of another Tab or F6 arriving before the loading screen paints.
	builds = game.builds
	_tap(KEY_F6)
	_tap(KEY_TAB)
	_tap(KEY_F6)
	_check(game._switching and game.hud.loading_label.visible, "Cross-course replay did not show loading")
	while game._switching:
		await process_frame
	_check(game.builds == builds + 1 and game.mode == Game.Mode.PARK and game._play == park,
			"Tab/F6 raced the cross-course replay")
	_tap(KEY_BACKSPACE)
	_tap(KEY_TAB)
	while game._switching:
		await process_frame
	var count := _copies().size()
	_tap(KEY_ENTER)
	_tap(KEY_F5)
	_check(_copies().size() == count, "F5 used stale Park recording during Race countdown")
	for i in 720:
		if game.state != Game.State.COUNTDOWN:
			break
		_steps(1)
	var before := FileAccess.get_file_as_bytes(Game.LAST_REPLAY)
	_finish_live(true)
	var race := game.last_replay
	var live := _result()
	var frozen_tick := game._run_tick
	_check(race != null and race != park and race.length == frozen_tick and race.header.mode == Game.Mode.RACE,
			"Completed Race did not replace the stale Park run")
	_check(FileAccess.get_file_as_bytes(Game.LAST_REPLAY) == before, "Race finish tick did I/O")
	_check(game.pace.splits.size() == 37 and game.gates_passed == 36, "Race fixture missed gates")
	_check(_same_run(_copy("race_"), race), "Race F5 exported an earlier Park recording")
	await process_frame
	await process_frame
	_check(_same_run(Replay.load_file(Game.LAST_REPLAY), race) and game.best_time >= 0.0,
			"Deferred Race save lost the recording or best time")
	_check(game.hud._replay_notice.visible and not game.hud._replay_notice.get_global_rect().intersects(
			game.hud.finish_box.get_global_rect()), "F5 confirmation overlaps Race results")
	_steps(1200)
	_check(race != null and race.length == frozen_tick, "Race recording kept growing at results")
	var profile := _profile()
	_tap(KEY_F6)
	_check(game._play == race, "F6 selected a different recording than Race F5")
	_watch_to_finish()
	_check(_result() == live and game.state == Game.State.FINISHED and game._run_tick == frozen_tick,
			"Race playback changed splits or result")
	_coasts_to_stop(race, "Race")
	_check(_profile() == profile, "Race playback changed the profile")
	_tap(KEY_ESCAPE)
	_tap(KEY_F6)
	_tap(KEY_ENTER)
	_steps(720)
	_check(game.state == Game.State.RACE and game._rec != null and not game.paused,
			"Paused replay exit left the next countdown frozen")
	# Reproduce the original pause shortcut from an actual live attempt.
	_steps(120)
	_tap(KEY_ESCAPE)
	_tap(KEY_F6)
	_check(game._play != null and not game.paused and not game.hud.pause_box.visible,
			"Paused live F6 started frozen playback")
	_tap(KEY_F6)
	_check(game.state == Game.State.TITLE and not game.paused and not game.hud.pause_box.visible,
			"F6 → F6 left PAUSED over the title")
	await _cross_layout_records()


func _same_pace(a: PackedFloat64Array, b: PackedFloat64Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if not is_equal_approx(a[i], b[i]):
			return false
	return true


func _cross_layout_records() -> void:
	var classic_time := game.best_time
	var classic_pace := game.pace.best
	var classic_track := game.ghost.track
	var classic_yaws := game.ghost.yaws
	var panel := game.hud.race_panel
	_drop_in()
	game._process(0.0)
	_check(game.next_gate == 0 and panel._split == "TO BEAT" and panel._caption == Hud.fmt_time(classic_time),
			"Classic first gate did not show the saved pace")
	_tap(KEY_BACKSPACE)
	_tap(KEY_J)
	_drop_in()
	game._process(0.0)
	_check(game.next_gate == 0 and game.pace.target.is_empty() and panel._split == "SET A PACE",
			"First Daily drop-in reused Classic's gate-one pace")
	_finish_live(true, {8: 1, 9: 2, 18: 2, 19: 3, 27: 3, 28: 4, 38: 4})
	var sections: Array[Vector2i] = []
	for row in game.pace.sectors():
		sections.append(Vector2i(row.start, row.end))
	_check(sections == [Vector2i(1, 9), Vector2i(10, 19), Vector2i(20, 28), Vector2i(29, 38)],
			"38-gate Daily finish board no longer matches the live sectors")
	await process_frame
	await process_frame
	var daily_time := game.best_time
	var daily_pace := game.pace.best
	var daily_track := game.ghost.track
	var daily_yaws := game.ghost.yaws
	_check(classic_pace.size() == 37 and daily_pace.size() == 39 and classic_track != daily_track,
			"Race replay fixture did not finish both distinct layouts")
	_tap(KEY_BACKSPACE)
	_tap(KEY_J)  # Classic selected, but the last live recording is Daily.
	_tap(KEY_TAB)
	while game._switching:
		await process_frame
	_check(game.mode == Game.Mode.PARK, "Cross-mode replay fixture did not reach Park")
	var profile := _profile()
	_tap(KEY_F6)  # Park title opens a Daily Race replay while Classic is selected.
	while game._switching:
		await process_frame
	_steps(12)
	game._process(1.0 / 60.0)
	_check(game.mode == Game.Mode.RACE and game.course_seed == game._daily_seed()
			and game._play != null and is_equal_approx(game.best_time, daily_time)
			and _same_pace(game.pace.target, daily_pace)
			and game.ghost.visible and game.ghost.track == daily_track and game.ghost.yaws == daily_yaws,
			"Foreign Daily replay showed the Classic PB, splits or ghost")
	_tap(KEY_F6)
	_check(game.state == Game.State.TITLE and game.course_seed == Game.CLASSIC_SEED
			and is_equal_approx(game.best_time, classic_time) and _same_pace(game.pace.best, classic_pace)
			and game.ghost.track == classic_track and game.ghost.yaws == classic_yaws and _profile() == profile,
			"Early replay exit lost the selected Classic references or changed the profile")

	_drop_in()  # Save a partial Classic take in the normal last-replay slot.
	_steps(80)
	_tap(KEY_BACKSPACE)
	_tap(KEY_J)
	_tap(KEY_F6)
	_check(game._play != null and game.course_seed == Game.CLASSIC_SEED
			and is_equal_approx(game.best_time, classic_time) and _same_pace(game.pace.target, classic_pace)
			and game.ghost.track == classic_track and game.ghost.yaws == classic_yaws,
			"Foreign Classic replay used Daily references")
	game._process(0.0)
	_check(panel._split == "TO BEAT" and panel._caption == Hud.fmt_time(classic_time),
			"Classic replay did not display its comparison")
	_steps(120)  # Partial take naturally ends on the title.
	_tap(KEY_H)  # A normal subsequent settings save must not erase Daily splits.
	await process_frame
	await process_frame
	var cf := ConfigFile.new()
	cf.load(Game.SAVE_PATH)
	var saved: PackedFloat64Array = cf.get_value("daily", RacePace.SAVE_KEY, PackedFloat64Array())
	_check(game.state == Game.State.TITLE and game.daily and game.course_seed == game._daily_seed()
			and _same_pace(game.pace.best, daily_pace) and _same_pace(saved, daily_pace)
			and is_equal_approx(game.best_time, daily_time) and game.ghost.track == daily_track
			and game.ghost.yaws == daily_yaws, "Natural replay exit and settings save erased Daily PB splits")
	_drop_in()
	game._process(0.0)
	_check(game.next_gate == 0 and panel._split == "TO BEAT" and panel._caption == Hud.fmt_time(daily_time),
			"Live Daily pace still showed Classic's comparison after exiting replay")
	_tap(KEY_BACKSPACE)
	_tap(KEY_J)


func _imported_practice() -> void:
	_tap(KEY_TAB)
	while game._switching:
		await process_frame
	var ordinary := game.last_replay
	_tap(KEY_R)
	_finish_live()
	var original := _copy("first_line_")
	_check(original != null and original.header.has("first_line_end_z"), "Could not load practice copy")
	_tap(KEY_BACKSPACE)
	if original == null:
		return
	game.start_replay(original)  # Same entry point as opening a replay from disk.
	_steps(original.length)
	_check(game.state == Game.State.FINISHED and game.hud.finish_box.visible
			and _same_run(_copy("first_line_"), original), "Practice review could not save its own replay")
	_tap(KEY_F6)
	_check(game._play == original, "Practice review could not replay again")
	_tap(KEY_BACKSPACE)
	_check(game.last_replay == ordinary, "Watched practice run replaced the normal replay")
