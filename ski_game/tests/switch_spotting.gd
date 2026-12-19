extends SceneTree
## Real S Jump Sessions 180s in each direction. Watch the helmet across the
## last 150 ms of flight and first 300 ms of snow, not just a settled pose.
const Game := preload("res://scripts/main.gd")
const Core := preload("res://tests/pose_lab_core.gd")
const Pose := preload("res://tests/pose_checks.gd")
var game: Game
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _tap(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()


func _ride(side: int, revision: int, take: Replay = null, hz := 60, strength := 0.41) -> Dictionary:
	if game.state != Game.State.TITLE:
		_tap(KEY_BACKSPACE)
	if take == null:
		_tap(KEY_J)
		_tap(KEY_ENTER)
		_check(game.jumps.active and game.jumps.selected == 0, "S jump did not open from title")
		game.skier.physics_revision = revision
		game._rec.header.physics = revision
	else:
		game.start_replay(take)
	var s := game.skier
	s.set_rig_mode("skeletal" if side < 0 else "segmented")
	var lip := float(game.jumps.ramp.lip)
	var upper := "upper_right" if side > 0 else "upper_left"
	var phase := 0
	var peak := 0.0
	var gaze_peak := 0.0
	var previous_gaze := 0.0
	var previous := Quaternion.IDENTITY
	var measuring := false
	var left_air := -1
	var count := 0
	var trace := []
	var shoulder := 0.0
	for frame in 15 * hz:
		if take == null:
			if phase == 0 and s.pos.z >= lip - 20.0:
				Input.action_press("pop")
				phase = 1
			if phase == 1 and s.pos.z >= lip - 12.0:
				Input.action_press(upper, strength)
				phase = 2
			if phase == 2 and s.pos.z >= lip:
				Input.action_release("pop")
				Input.action_release(upper)
				phase = 3
		game._process(1.0 / hz)
		var helmet := (s.rig_pose.head as Transform3D).basis.get_rotation_quaternion()
		if s.airborne and s.air_t > 0.3 and s._land_eta <= 0.15:
			measuring = true
		if measuring and left_air < 0 and not s.airborne:
			left_air = frame
		if measuring and (left_air < 0 or frame - left_air <= roundi(0.3 * hz)):
			peak = maxf(peak, rad_to_deg(previous.angle_to(helmet)))
			gaze_peak = maxf(gaze_peak, rad_to_deg(absf(s._head_yaw - previous_gaze)))
			shoulder = s._head_yaw
			count += 1
		if take == null:
			trace.append([s.state, s.pos, s.vel, s.body_basis])
		previous = helmet
		previous_gaze = s._head_yaw
		if game.state == Game.State.FINISHED:
			break
	Input.action_release("pop")
	Input.action_release(upper)
	var label := "Right" if side > 0 else "Left"
	_check(left_air >= 0 and count >= 0.36 * hz, "Missed the live or replayed touchdown")
	if strength > 0.5:
		_check(game.jumps.outcome == "SKETCHY" and game.jumps.trick == label + " 360"
				and not s.riding_switch, "The full-turn control did not return to forward skiing")
	else:
		_check(game.jumps.outcome == "CLEAN" and game.jumps.points == 271
				and game.jumps.trick == "Switch " + label + " 180", "Did not reproduce the clean switch 180")
	return {"peak": peak, "gaze_peak": gaze_peak, "shoulder": shoulder, "trace": trace, "take": game.last_replay}


func _run() -> void:
	var normal_dir := ProjectSettings.globalize_path("user://")
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name",
			"Summit Line switch spotting QA %d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var fixture_dir := ProjectSettings.globalize_path("user://")
	if fixture_dir == normal_dir or DirAccess.dir_exists_absolute(fixture_dir) \
			or DirAccess.make_dir_recursive_absolute(fixture_dir) != OK:
		push_error("Could not create an isolated switch-spotting profile")
		quit(1)
		return
	game = preload("res://main.tscn").instantiate()
	root.size = Vector2i(1600, 900)
	root.add_child(game)
	game.set_process(false)
	await process_frame
	for side in [-1, 1]:
		var old := _ride(side, Skier.SKI_FLOW_REVISION - 1)
		var current := _ride(side, Skier.PHYSICS_REVISION)
		_check(old.peak > 15.0 and current.peak < 5.0, "Switch landing still whips the helmet across shoulders")
		_check(current.shoulder * side > 0.9, "The 180 lost its established landing shoulder")
		_check(old.trace == current.trace, "Matched 180 changed flight or touchdown")
		print("Switch 180 side %+d: peak helmet step %.1f → %.1f degrees at 60 Hz; %d matched frames" %
				[side, old.peak, current.peak, current.trace.size()])
		if current.take != null:
			for hz in [30, 120]:
				var playback := _ride(side, Skier.PHYSICS_REVISION, current.take, hz)
				# The helmet also follows the torso at contact; test neck turn
				# rate separately from the size of that rendered joint step.
				_check(playback.peak < 6.0 and playback.gaze_peak * hz < 180.0 and playback.shoulder * side > 0.9,
						"Recorded 180 lost the shoulder at %d Hz" % hz)
		else:
			_check(false, "Missing Jump Sessions replay")
		var full_turn := _ride(side, Skier.PHYSICS_REVISION, null, 60, 0.63)
		_check(absf(full_turn.shoulder) < 0.20, "A full 360 got stuck looking behind the rider")
	# Starting switch without a trick must still use the original left shoulder.
	var rider := Pose.new_lab_skier(root)
	var z := Core.Z0
	rider.respawn(rider.terrain.course_point(z, 0.0), PI + atan2(rider.terrain.center_slope(z), 1.0), 10.0, true)
	Core._steps(rider, 100)
	_check(rider.riding_switch and rider._head_yaw > 1.0, "Neutral switch stance lost its usual left shoulder")
	rider.free()
	game.free()
	for sub in ["replays", ""]:
		var dir := fixture_dir.path_join(sub)
		if DirAccess.dir_exists_absolute(dir):
			for file in DirAccess.get_files_at(dir):
				_check(DirAccess.remove_absolute(dir.path_join(file)) == OK, "Could not remove fixture file")
			_check(DirAccess.remove_absolute(dir) == OK, "Could not remove fixture directory")
	print("Switch spotting ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
