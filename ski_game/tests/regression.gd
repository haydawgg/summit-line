extends SceneTree
## Run with Godot --headless --path ski_game --script res://tests/regression.gd

const Game = preload("res://scripts/main.gd")
const PoseChecks = preload("res://tests/pose_checks.gd")
const DT := Game.SUBSTEP

var failed := false
var game := Game.new()


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _run() -> void:
	root.add_child(game)
	game.set_process(false)
	_check(not game.hud.assist_label.visible, "Assist leaked onto title")
	var probe_game := Game.new()
	var probe_skier := Skier.new()
	_check(probe_game.assist == 0 and probe_skier.assist == 0, "Default landing assist is not PRO")
	probe_game.free()
	probe_skier.free()
	# Run the checks on PRO regardless of any saved accessibility setting.
	game.assist = 0
	game.skier.assist = 0
	game.autopilot = true
	game.auto_trick = {"grab": "rtip"}
	var baseline := _jump(60)
	for hz in [75, 144]:
		_check(_jump(hz) == baseline, "Jump changed at %d Hz" % hz)
	_test_replay()
	game.autopilot = false
	_test_trick_classes()
	_test_input_shaping()
	_test_park_stance()
	_test_quality()
	_test_terrain_lod()
	_test_pop(game.skier)
	_test_grabs(game.skier)
	_test_animation(game.skier)
	_test_pose_checks()
	_test_spin_timing(game.skier)
	_test_pump(game.skier)
	_test_landings(game.skier)
	_test_ski_follow(game.skier)
	_test_rail_style(game.skier)
	_test_rail_switchup(game.skier)
	_test_rail_entry_grade(game.skier)
	_test_rails(game.skier)
	_test_crash(game.skier)
	game.free()
	print("Summit Line regressions ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)


func _jump(hz: int) -> Array:
	game._reset_run()
	game.game_t = 0.0
	game._start_countdown()
	game.count_t = 0.0
	game.count_n = 0
	var snapshots := []
	for i in 12 * hz:
		game._process(1.0 / hz)
		if (i + 1) % hz == 0:
			var s := game.skier
			snapshots.append([s.state, s.pos, s.vel, s.ang_mom, s.body_basis, game.race_time, game.combo_pts])
	_check(game.skier.grounded and game.best_trick == "Tip", "First kicker grab failed")
	_check(is_equal_approx(game.race_time, 12.0), "Race clock drift")
	return snapshots


func _snapshot() -> Array:
	var s := game.skier
	return [s.state, s.pos, s.vel, s.ang_mom, s.body_basis, game.race_time, game.combo_pts, game.score,
		game.jump_log.size()]


## A recorded run, saved and loaded back, replays to the identical state,
## including an event (a respawn) issued mid-run.
func _test_replay() -> void:
	game.autopilot = true
	game.auto_trick = {"spin": "1", "spinto": "360"}
	game._reset_run()
	game.jump_log.clear()
	game._start_countdown()
	game.count_t = 0.0
	game.count_n = 0
	for i in 900:
		if i == 90:
			game._run_event("respawn")
		game._process(1.0 / 60.0)
	var click := InputEventJoypadButton.new()
	click.button_index = JOY_BUTTON_LEFT_STICK
	click.pressed = true
	var key := InputEventKey.new()
	key.physical_keycode = KEY_C
	key.pressed = true
	game._unhandled_input(key)
	_check(game.cam.current, "Replay camera changed a live run")
	var live := _snapshot()
	var jumps := game.jump_log.size()
	_check(jumps > 0, "No jump was reported")
	game._reset_run()
	var r := Replay.load_file(Game.LAST_REPLAY)
	_check(r != null and r.length == 900 * 4, "Replay was not saved")
	if r == null:
		return
	_check(r.events.size() == 1, "Replay lost the respawn event")
	_check(int(r.header.get("physics", 1)) == Skier.PHYSICS_REVISION, "New replay omitted the physics revision")
	game.autopilot = false
	game.jump_log.clear()
	game.start_replay(r)
	_check(game.skier.physics_revision == Skier.PHYSICS_REVISION and not game.skier.legacy_brake,
			"New replay used legacy physics")
	for i in 900:
		if i == 30 or i == 600:
			game._unhandled_input(key)
			_check(not game.cam.current, "Replay did not switch to side view")
		if i == 500:
			game._unhandled_input(click)
			_check(game.cam.current, "Replay did not switch back to chase")
		game._process(1.0 / 60.0)
		if i == 90 or i == 660:  # recorded respawn, then mid-spin
			var view := game.get_viewport().get_camera_3d()
			var fwd := game.terrain.course_dir(game.skier.pos.z)
			_check(view != game.cam and absf(view.global_basis.z.dot(fwd)) < 0.05,
					"Replay lost its side angle")
			_check(view.is_position_in_frustum(game.skier.render_focus), "Replay lost the skier")
	var again := _snapshot()
	_check(again == live, "Replay diverged from the run")
	if again != live:
		print("live   ", live)
		print("replay ", again)
	game._process(1.0 / 60.0)
	_check(game.cam.current, "Side view leaked onto the title")
	_check(game.state == game.State.TITLE, "Replay did not end")
	# Old speed checks (2) and edge releases (3) predate the landing-line fix.
	for revision in [2, 3]:
		r.header["physics"] = revision
		game.start_replay(r)
		game._respawn()
		_check(game.skier.physics_revision == revision and not game.skier.legacy_brake,
				"Respawn changed replay physics revision %d" % revision)
	# A stored replay from before the braking revision has no physics field.
	r.header.erase("physics")
	game.start_replay(r)
	_check(game.skier.legacy_brake, "Old replay did not select legacy braking")
	game._respawn()
	_check(game.skier.physics_revision == 1 and game.skier.legacy_brake, "Respawn changed legacy physics")
	game._reset_run()
	_check(game.skier.physics_revision == Skier.PHYSICS_REVISION and not game.skier.legacy_brake,
			"Legacy physics leaked out of replay")
	game.auto_trick = {"grab": "rtip"}


## All trick classes: the autopilot performs each one on the first park kicker
## and lands it cleanly on PRO; Tricks.describe names each class correctly.
func _test_trick_classes() -> void:
	game.assist = 0
	game.skier.assist = 0
	var saved := game.auto_trick
	var reports: Array = []
	var cb := func(info: Dictionary): reports.append(info)
	game.skier.trick_done.connect(cb)
	var cases := [
		[{"flip": "-1", "flips": "1"}, "Backflip"],
		[{"flip": "1", "flips": "1"}, "Frontflip"],
		[{"spin": "1", "spinto": "360", "roll": "1"}, "Cork 360"],
		[{"spin": "1", "spinto": "180", "flip": "-1", "flips": "1"}, "Rodeo 180"],
		[{"spin": "1", "spinto": "180", "flip": "1", "flips": "1"}, "Misty 180"],
		[{"spin": "1", "spinto": "180"}, "Switch Right 180"],
		# Existing autopilot combinations must keep their grab/shifty inputs
		# when a tracked spin is requested.
		[{"spin": "1", "spinto": "360"}, "Right 360"],
		[{"spin": "1", "spinto": "360", "grab": "rjapan"}, "Right 360 Japan"],
		[{"grab": "rtip"}, "Tip"],
		[{"shifty": "1", "pop": "1"}, "Shifty"],
	]
	game.autopilot = true
	for c in cases:
		var trick: Dictionary = c[0]
		reports.clear()
		game.auto_trick = trick
		game._reset_run()
		game.game_t = 0.0
		game.jump_log.clear()
		game._start_countdown()
		game.count_t = 0.0
		game.count_n = 0
		for i in 60 * 12:
			game._process(1.0 / 60.0)
			if not reports.is_empty():
				break
		_check(not reports.is_empty(), "Trick %s was not recognised" % str(trick))
		if reports.is_empty():
			continue
		var info: Dictionary = reports[reports.size() - 1]
		var res := Tricks.describe(info)
		_check(res.name == c[1], "Trick %s named '%s' (expected '%s')" % [str(trick), res.name, c[1]])
		_check(bool(info.get("clean", false)) and bool(res.clean), "Trick %s did not land clean" % str(trick))
		_check(game.skier.grounded and not game.skier.is_crashed, "Trick %s did not land safely" % str(trick))
	game.skier.trick_done.disconnect(cb)
	# Direct naming recognition for the variants.
	_check(Tricks.describe({"kind": "air", "air": 1.0, "spin": 180.0, "flip": 0.0,
		"max_tilt": 10.0, "switch": true, "clean": true}).name == "Switch Left 180",
		"Switch 180 (left) naming failed")
	_check(Tricks.describe({"kind": "air", "air": 1.0, "spin": 0.0, "flip": -1.0,
		"max_tilt": 10.0, "clean": true}).name == "Backflip", "Backflip naming failed")
	_check(Tricks.describe({"kind": "air", "air": 1.0, "spin": -720.0, "flip": 0.0,
		"max_tilt": 60.0, "clean": true}).name == "Cork 720", "Cork N naming failed")
	game.autopilot = false
	game.auto_trick = saved
	game._reset_run()
	game.state = game.State.TITLE
	game.skier.controls = false
	for input in ["in_lx", "in_ly", "in_rx", "in_ry", "in_pop", "in_tuck", "in_brake"]:
		game.skier.set(input, 0.0)


## Input shaping: radial dead zone, soft centre, full rim, and frame-rate-
## independent smoothing that ramps keyboard-style step inputs in.
func _test_input_shaping() -> void:
	_check(Game.shape_stick(Vector2(0.05, 0.05), Game.STICK_DEAD_LEG) == Vector2.ZERO, "Stick dead zone leaked")
	var full := Game.shape_stick(Vector2(1.0, 0.0), Game.STICK_DEAD_LEG)
	_check(full.is_equal_approx(Vector2(1.0, 0.0)), "Full stick did not reach full deflection")
	var half := Game.shape_stick(Vector2(0.5, 0.0), Game.STICK_DEAD_LEG)
	_check(half.x > 0.0 and half.x < 0.5, "Stick curve did not soften the centre")
	var diag := Game.shape_stick(Vector2(0.4, 0.4), Game.STICK_DEAD_LEG)
	var axis := Game.shape_stick(Vector2(sqrt(2.0) * 0.4, 0.0), Game.STICK_DEAD_LEG)
	_check(absf(diag.length() - axis.length()) < 0.001, "Stick dead zone is not radial")
	_check(diag.normalized().is_equal_approx(Vector2(1, 1).normalized()), "Stick shaping bent the diagonal")
	var a := Game.smooth_stick(Vector2.ZERO, Vector2.RIGHT, 1.0 / 60.0)
	var b := Game.smooth_stick(Game.smooth_stick(Vector2.ZERO, Vector2.RIGHT, 1.0 / 120.0), Vector2.RIGHT, 1.0 / 120.0)
	_check(a.x > 0.0 and a.x < 1.0 and a.distance_to(b) < 0.001, "Stick smoothing is not frame-rate independent")
	var r := Vector2.ZERO
	for i in 6:
		r = Game.smooth_stick(r, Vector2.RIGHT, 1.0 / 240.0)
	_check(r.x > 0.1 and r.x < 0.9, "Stick smoothing did not ramp a step input")


## A park stance selected before the drop applies immediately, survives the
## first tick and replays from the same downhill heading.
func _test_park_stance() -> void:
	game.jump_log.clear()  # Compare this run's telemetry, not earlier test jumps.
	var stance := InputEventKey.new()
	stance.physical_keycode = KEY_Z
	stance.pressed = true
	game._start_countdown()
	game._unhandled_input(stance)
	_check(game.skier.riding_switch and game.skier.speed == 0.0, "Countdown ignored switch stance")
	game._unhandled_input(stance)
	_check(not game.skier.riding_switch, "Countdown did not return to regular")
	game._unhandled_input(stance)
	game.count_t = 0.0
	game.count_n = 0
	for i in 60:
		game._process(1.0 / 60.0)
	_check(game.skier.riding_switch and game.skier.vel.z > 0.0
			and game.skier._ground_basis().z.dot(game.skier.vel.normalized()) < -0.99,
			"Switch drop-in must face uphill and travel downhill")
	var live := _snapshot()
	# A change after the start is for the next spawn, not an instant 180.
	game._unhandled_input(stance)
	_check(game.skier.riding_switch and not game.spawn_switch, "Stance flipped mid-run")
	game._reset_run()
	var replay := Replay.load_file(Game.LAST_REPLAY)
	_check(replay != null and replay.header.start[3], "Recording lost the starting switch stance")
	if replay != null:
		game.start_replay(replay)
		for i in 60:
			game._process(1.0 / 60.0)
		_check(game.skier.riding_switch and _snapshot() == live, "Switch replay diverged")
	game._reset_run()
	game.spawn_switch = false
	game._enter_title()


func _test_quality() -> void:
	var keep := game.quality
	for q in 3:
		game.quality = q
		game._apply_quality()
		_check((game.get_viewport().msaa_3d != Viewport.MSAA_DISABLED) == (q == 2), "MSAA preset %d" % q)
		_check(game.env.ssao_enabled == (q == 2), "SSAO preset %d" % q)
		_check(game.valley_mist.visible == (q > 0), "Valley mist preset %d" % q)
	game.quality = keep
	game._apply_quality()


## Exactly one detail level per tile is drawn from any viewpoint (no holes,
## no overlap), and the snow under the skier is always the full-detail mesh.
func _test_terrain_lod() -> void:
	var tiles := {}
	for c in game.world.get_children():
		if String(c.name).begins_with("TerrainChunk"):
			var key := String(c.name).get_slice("_", 0)
			if not tiles.has(key):
				tiles[key] = []
			tiles[key].append(c)
	_check(tiles.size() > 100, "Terrain tiles missing")
	var t := game.terrain
	for z in [-10.0, 180.0, 700.0, 920.0, 1300.0]:
		for d in [-30.0, 0.0, 30.0]:
			var skier_pos := t.course_point(z, d)
			var cam := skier_pos - t.course_dir(z) * 7.0 + Vector3.UP * 2.7
			var under := 0
			for key in tiles:
				var active: Array = []
				for mi: MeshInstance3D in tiles[key]:
					var dist := cam.distance_to(mi.custom_aabb.get_center())
					if dist >= mi.visibility_range_begin and (mi.visibility_range_end <= 0.0 or dist < mi.visibility_range_end):
						active.append(mi)
				_check(active.size() == 1, "%s draws %d levels from z=%.0f" % [key, active.size(), z])
				for mi: MeshInstance3D in active:
					var box := mi.get_aabb()
					if skier_pos.x > box.position.x and skier_pos.x < box.end.x \
							and skier_pos.z > box.position.z and skier_pos.z < box.end.z:
						under += 1
						_check(String(mi.name).ends_with("_LOD0"), "Coarse terrain under the skier at z=%.0f d=%.0f" % [z, d])
			_check(under >= 1, "No terrain under the skier at z=%.0f d=%.0f" % [z, d])


func _test_pop(s: Skier) -> void:
	s.controls = true
	s.in_pop = 0.0
	s.respawn(s.terrain.course_point(20.0), 0.0, 8.0)
	s.in_pop = 1.0
	for i in 100:
		s.step(DT)
	_check(s.pop_charge > 0.99, "Ground charge failed")
	s.in_pop = 0.0
	s.step(DT)
	_check(s.airborne, "Ground pop failed")
	s.in_pop = 1.0
	for i in 360:
		s.step(DT)
	_check(s.grounded and s.pop_charge == 0.0, "Air hold leaked into ground")
	s.in_pop = 0.0
	s.step(DT)
	_check(s.grounded, "Release after touchdown caused a second pop")
	s.in_pop = 1.0
	for i in 40:
		s.step(DT)
	s.controls = false
	s.step(DT)
	_check(s.grounded and s.pop_charge == 0.0, "Disabling controls fired a pop")
	s.controls = true
	s.in_pop = 0.0
	s.step(DT)
	s.in_pop = 1.0
	for i in 50:
		s.step(DT)
	s._takeoff()
	var before := s.vel.dot(s.ground_n)
	s.in_pop = 0.0
	s.step(DT)
	_check(s.airborne and s.vel.dot(s.ground_n) > before + 2.0, "Coyote pop failed")


func _test_grabs(s: Skier) -> void:
	for grip in ["Safety", "Mute", "Tip", "Japan", "Tail", "Blunt", "Truck Driver"]:
		for side in [-1, 1]:
			s.respawn(s.terrain.course_point(30.0), 0.0, 10.0)
			s._takeoff()
			s.grab_name = grip
			s.grab_side = 0 if grip == "Truck Driver" else side
			for i in 240:
				s._advance_pose(DT)
			s.update_visual()
			var hand: Vector3 = s.joints.hand_r if side == 1 else s.joints.hand_l
			var cross: bool = grip in ["Mute", "Japan", "Blunt"]
			var ski := s.ski_r if (side == 1) != cross else s.ski_l
			var local := ski.transform.affine_inverse() * hand
			_check(absf(local.x) < 0.04 and local.y <= 0.076 and absf(local.z) < 0.72,
					"%s missed ski at %s" % [grip, local])


## Visual-only drivers: the takeoff extension plays and finishes, a shifty
## swings the skis across, and respawn clears every driver.
func _test_animation(s: Skier) -> void:
	s.respawn(s.terrain.course_point(30.0), 0.0, 10.0)
	s._takeoff()
	for i in 12:
		s._advance_pose(DT)
	_check(s._extend > 0.5, "Takeoff extension did not play")
	for i in 120:
		s._advance_pose(DT)
	_check(s._extend == 0.0, "Takeoff extension lingered")
	s.shifty_amt = 1.0
	for i in 120:
		s._advance_pose(DT)
	s.update_visual()
	var ski_dir := s.ski_l.transform.basis.z
	_check(absf(atan2(ski_dir.x, ski_dir.z)) > 0.8, "Shifty did not swing the skis")
	# Linked turns plant the pole on the new inside, and the hands lag.
	for input in ["in_lx", "in_ly", "in_rx", "in_ry", "in_pop", "in_tuck", "in_brake"]:
		s.set(input, 0.0)
	s.respawn(s.terrain.course_point(30.0), 0.0, 10.0)
	s.controls = true
	var planted := false
	var swayed := false
	for i in 720:
		s.in_lx = 0.85 if (i / 180) % 2 == 0 else -0.85
		s.step(DT)
		planted = planted or s._plant_t < 1.0
		swayed = swayed or s._sway.length() > 0.004
	s.in_lx = 0.0
	_check(planted, "Linked turns never planted a pole")
	_check(swayed, "Turn changes did not move the arms")
	# A hockey stop turns the upper body to face the slide.
	s.respawn(s.terrain.course_point(30.0), 0.0, 12.0)
	s.in_brake = 1.0
	for i in 120:
		s.step(DT)
	s.in_brake = 0.0
	_check(absf(s._counter) > 0.25, "Hockey stop did not counter-rotate")
	s._spin_fire = 0.5
	s._coil_fired = true
	s._coil_fire_z = 12.0
	s.respawn(s.terrain.course_point(30.0), 0.0, 10.0)
	_check(s._shift == 0.0 and s._extend == 0.0 and s._tweak == 0.0 and s._lead == 0.0
			and s._sway == Vector3.ZERO and s._plant_t == 1.0 and s._counter == 0.0
			and s._spin_fire == 0.0 and not s._coil_fired and is_nan(s._coil_fire_z),
			"Respawn kept animation state")
	s.respawn(s.terrain.course_point(30.0), 0.0, 0.0)
	_check(s._still == 1.0, "Standing start is not idle")
	# Stopping at the finish raises the poles, then relaxes.
	s.auto_brake = true
	for i in 120:
		s.step(DT)
	s.update_visual()
	_check(s.joints.hand_l.y > s.joints.head.y and s.joints.hand_r.y > s.joints.head.y, "No finish celebration")
	for i in 720:
		s.step(DT)
	s.update_visual()
	_check(s.joints.hand_l.y < s.joints.chest.y, "Finish celebration never relaxed")
	s.auto_brake = false


## One natural-lip jump with the spin wind-up held, then released `release_d`
## metres before the kicker lip (negative = still held at takeoff).
func _spin_jump(s: Skier, lip: float, release_d: float) -> Dictionary:
	game.jump_log.clear()
	for input in ["in_lx", "in_ly", "in_rx", "in_ry", "in_pop", "in_tuck", "in_brake"]:
		s.set(input, 0.0)
	s.in_grab_l = false
	s.in_grab_r = false
	var z := lip - 45.0
	s.respawn(s.terrain.course_point(z, 0.0), atan2(s.terrain.center_slope(z), 1.0), 11.5)
	s.controls = true
	var released := false
	var got_air := false
	var rate := 0.0
	var twist := 0.0
	for i in 240 * 10:
		if not released and s.pos.z >= lip - release_d:
			released = true
		s.in_rx = 0.0 if released else 1.0
		s.step(DT)
		if s.airborne and not got_air:
			got_air = true
			rate = s.air_rates().y
			var fwd := Vector3(sin(s.yaw), 0.0, cos(s.yaw))
			var ski := s.body_basis.z
			twist = fwd.signed_angle_to(Vector3(ski.x, 0.0, ski.z), Vector3.UP)
		if got_air and (s.grounded or s.is_crashed):
			break
	s.in_rx = 0.0
	var info: Dictionary = game.jump_log[game.jump_log.size() - 1] if not game.jump_log.is_empty() else {}
	return {"rate": rate, "twist": twist, "info": info}


## Spin timing: letting go near the lip fires the full spin, an early release
## leaks away on the snow, and taking off still coiled twists the skis.
func _test_spin_timing(s: Skier) -> void:
	var lip := 1e9
	for f in game.terrain.features:
		if f.kind == "kicker" and float(f.lip) > 0.0:
			lip = minf(lip, float(f.lip))
	_check(lip < 1e8, "No park kicker to test spin timing on")
	if lip >= 1e8:
		return
	var near := _spin_jump(s, lip, 0.3)
	var early := _spin_jump(s, lip, 3.0)
	var held := _spin_jump(s, lip, -2.0)
	var full: float = absf(float(near.rate))
	_check(full > Skier.SPIN_OPEN * 0.8, "Spin released at the lip did not fire (%+.2f rad/s)" % float(near.rate))
	_check(absf(float(near.twist)) < 0.05, "Released spin started twisted (%.2f rad)" % float(near.twist))
	_check(absf(float(early.rate)) < full * 0.65, "Early spin release did not leak away (%+.2f vs %+.2f)" % [float(early.rate), float(near.rate)])
	_check(absf(float(held.rate)) > Skier.SPIN_OPEN * 0.8, "Held coil did not keep the spin (%+.2f rad/s)" % float(held.rate))
	_check(absf(float(held.twist)) > Skier.HOLD_TWIST * 0.75, "Held coil did not twist the takeoff (%.2f rad)" % float(held.twist))
	var near_info: Dictionary = near.info
	_check(not is_nan(float(near_info.get("spin_timing", NAN))) and float(near_info.spin_timing) < 0.0, "Near-lip spin timing missing")
	_check(float(near_info.get("spin_q", 0.0)) > 0.8, "Near-lip spin charge too small")
	_check(float(held.info.get("coil", 0.0)) > 0.8, "Held coil not reported")
	_check(absf(float(early.info.get("spin_timing", 0.0))) > 0.15, "Early spin timing not reported")


## Drop the skier onto the snow at p with a chosen ski yaw, tuck and impact.
func _drop_in(s: Skier, p: Vector3, n: Vector3, speed: float, yaw_deg: float, tuck: float, impact: float) -> void:
	s.respawn(p, 0.0, 0.0)
	s._takeoff()
	var f0 := Vector3(sin(s.yaw), 0.0, cos(s.yaw))
	var f := (f0 - n * f0.dot(n)).normalized()
	var basis := Basis(n.cross(f).normalized(), n, f)
	if yaw_deg != 0.0:
		basis = Basis(n, deg_to_rad(yaw_deg)) * basis
	s.body_basis = basis
	s.pos = Vector3(p.x, s.terrain.height(p.x, p.z) + 0.02, p.z)
	s.vel = f * speed - n * impact
	s.tuck_s = tuck
	s.air_t = 1.0
	s._land(s.terrain.height(p.x, p.z))


## Pumping: tucking absorbs terrain compression and landings; releasing tuck
## extends the legs and pushes off along the snow.
func _test_pump(s: Skier) -> void:
	for input in ["in_lx", "in_ly", "in_rx", "in_ry", "in_pop", "in_tuck", "in_brake"]:
		s.set(input, 0.0)
	s.in_grab_l = false
	s.in_grab_r = false
	s.controls = true
	var p := s.terrain.course_point(30.0, 0.0)
	var n := s.terrain.normal(p.x, p.z)
	# Landing tucked loads the legs.
	_drop_in(s, p, n, 8.0, 0.0, 1.0, 6.0)
	_check(s.grounded and not s.is_crashed, "Tucked landing failed")
	_check(s._pump > 0.3 and s._pump_armed, "Tucked landing did not load the pump (%.2f)" % s._pump)
	var pumped: Array = []
	var cb := func(power: float): pumped.append(power)
	s.pumped.connect(cb)
	s.in_tuck = 1.0
	for i in 6:
		s.step(DT)
	_check(s._pump_armed and s._pump > 0.2, "Pump fired while still tucked")
	var before := s.speed
	s.in_tuck = 0.0
	s.step(DT)
	s.pumped.disconnect(cb)
	_check(s.speed > before + 0.25, "Extending did not pump speed (%.2f -> %.2f)" % [before, s.speed])
	_check(pumped.size() == 1 and float(pumped[0]) > 0.1, "Pump event did not fire")
	_check(s._pump == 0.0 and not s._pump_armed, "Pump did not reset after extending")
	# Untucked landing: nothing stored.
	_drop_in(s, p, n, 8.0, 0.0, 0.0, 6.0)
	_check(s._pump == 0.0 and not s._pump_armed, "Untucked landing loaded the pump")
	# Riding the kicker ramp transition tucked loads the legs too.
	s.in_tuck = 0.0
	s.respawn(s.terrain.course_point(80.0, 0.0), atan2(s.terrain.center_slope(80.0), 1.0), 12.0)
	s.controls = true
	s.in_tuck = 1.0
	for i in 240 * 4:
		s.step(DT)
		if s.pos.z >= 88.5 or s._pump >= 0.5 or s.airborne:
			break
	s.in_tuck = 0.0
	_check(s._pump > 0.2 and s._pump_armed, "Tucked ramp compression did not load the pump (%.2f)" % s._pump)


## Graded landings: a clean one keeps speed and control; a sketchy one scrubs
## speed, staggers the rider, catches edges on sideways landings and breaks the
## combo multiplier.
func _test_landings(s: Skier) -> void:
	for input in ["in_lx", "in_ly", "in_rx", "in_ry", "in_pop", "in_tuck", "in_brake"]:
		s.set(input, 0.0)
	s.in_grab_l = false
	s.in_grab_r = false
	s.controls = true
	var reports: Array = []
	var cb := func(info: Dictionary): reports.append(info)
	s.trick_done.connect(cb)
	var landed_ev: Array = []
	var lcb := func(impact: float, clean: bool, _has_trick_report: bool): landed_ev.append([impact, clean])
	s.landed.connect(lcb)
	var p := s.terrain.course_point(30.0, 0.0)
	var n := s.terrain.normal(p.x, p.z)
	_drop_in(s, p, n, 8.0, 0.0, 0.0, 3.0)
	_check(s.grounded and not s.is_crashed and s._stagger == 0.0, "Clean landing staggered the rider")
	_check(s._pump == 0.0, "Clean untucked landing loaded the pump")
	var clean_speed := s.vel.length()
	_check(not reports.is_empty() and bool(reports[0].get("clean", false)), "Clean landing reported sketchy")
	_check(landed_ev.size() == 1 and bool(landed_ev[0][1]), "Clean landing event missing")
	# 15 degrees of yaw at PRO tolerance (20) is sketchy.
	_drop_in(s, p, n, 8.0, 15.0, 0.0, 3.0)
	_check(s.grounded and not s.is_crashed, "15 degree landing crashed")
	_check(reports.size() > 1 and not bool(reports[1].get("clean", true)), "Sketchy landing reported clean")
	_check(landed_ev.size() == 2 and not bool(landed_ev[1][1]), "Sketchy landing event missing")
	_check(s._stagger > 0.2, "Sketchy landing did not stagger the rider (%.2f)" % s._stagger)
	_check(s.vel.length() < clean_speed - 0.5, "Sketchy landing did not scrub speed (%.2f vs %.2f)" % [s.vel.length(), clean_speed])
	var ski_dir := s.body_basis.z
	var vt := s.vel - n * s.vel.dot(n)
	var rest_yaw := rad_to_deg(ski_dir.angle_to(vt))
	_check(rest_yaw < 10.0, "Sideways landing did not catch an edge (%.1f deg left)" % rest_yaw)
	# Only a light edge is available at touchdown. Carving recovers
	# smoothly while trick setup and pumping are still locked out.
	s.in_lx = 1.0
	s.in_ly = 1.0
	s.in_rx = 1.0
	s.in_ry = 1.0
	s.in_tuck = 1.0
	s.in_pop = 1.0
	s.step(DT)
	_check(s._lx > 0.0 and s._lx < 0.35 and s._pop_hold == 0.0, "Touchdown needs only a light edge")
	var previous := s._lx
	for i in 240:
		s.step(DT)
		if s._stagger <= 0.0:
			break
		_check(s._lx >= previous and s._lx < 1.0, "Edges did not recover gradually")
		_check(s._ly == 0.0 and s._rx == 0.0 and s._ry == 0.0 and s._tk == 0.0 and s._pop_hold == 0.0,
				"Stagger allowed a trick or pump input")
		previous = s._lx
	_check(s._lx == 1.0, "Full steering did not return after the stagger")
	for input in ["in_lx", "in_ly", "in_rx", "in_ry", "in_pop", "in_tuck"]:
		s.set(input, 0.0)
	s.trick_done.disconnect(cb)
	s.landed.disconnect(lcb)
	# A sketchy landing breaks the park combo; the new trick starts a fresh chain.
	game.mode = game.Mode.PARK
	game.state = game.State.RACE
	game.combo_pts = 500
	game.combo_n = 2
	game.combo_t = 1.0
	game._on_trick({"kind": "air", "air": 1.0, "spin": 180.0, "clean": false})
	_check(game.combo_n == 1 and game.combo_pts < 500, "Sketchy landing did not break the combo (n=%d pts=%d)" % [game.combo_n, game.combo_pts])
	game._on_trick({"kind": "air", "air": 1.0, "spin": 180.0, "clean": true})
	_check(game.combo_n == 2, "Combo did not continue after a clean landing")
	game.combo_pts = 0
	game.combo_n = 0
	game.combo_t = 0.0
	game.best_trick = ""
	game.best_trick_pts = 0
	game.hud.combo(0, 0)
	game.state = game.State.TITLE


## Each ski fits the snow under its own footprint: no sinking across the body
## on a lip, local roll/height per ski, and the flight pose still wins in air.
func _test_ski_follow(s: Skier) -> void:
	for input in ["in_lx", "in_ly", "in_rx", "in_ry", "in_pop", "in_tuck", "in_brake"]:
		s.set(input, 0.0)
	s.in_grab_l = false
	s.in_grab_r = false
	s.controls = false
	var t := s.terrain
	var lip := 1e9
	for f in t.features:
		if f.kind == "kicker" and float(f.lip) > 10.0:
			lip = minf(lip, float(f.lip))
	_check(lip < 1e8, "No kicker lip for ski follow test")
	if lip >= 1e8:
		return
	var z := lip - 0.2
	s.respawn(t.course_point(z, 0.0), atan2(t.center_slope(z), 1.0), 0.0)
	s.update_visual(1.0, 1.0 / 60.0)
	s.update_visual(1.0, 1.0 / 60.0)
	var root_fwd_y := s._pose_transform().basis.z.y
	for ski: Node3D in [s.ski_l, s.ski_r]:
		var xf := ski.global_transform
		var margin := 1e9
		for i in 25:
			var q: Vector3 = xf * Vector3(0.0, 0.003, -0.72 + 0.06 * i)
			margin = minf(margin, q.y - t.height(q.x, q.z))
		_check(margin > -0.002, "Ski sank into the snow at the lip (%.4f m)" % margin)
		_check(absf(xf.basis.y.dot(t.normal(xf.origin.x, xf.origin.z))) > 0.97,
			"Ski up axis does not follow the local terrain normal")
		_check(xf.basis.z.y < root_fwd_y - 0.05, "Ski did not pitch over the lip chord")
	# On a cross-slope the two skis sit at their own heights.
	s.respawn(t.course_point(87.0, 0.0), atan2(t.center_slope(87.0), 1.0), 0.0)
	s.update_visual(1.0, 1.0 / 60.0)
	s.update_visual(1.0, 1.0 / 60.0)
	_check(absf(s.ski_l.global_position.y - s.ski_r.global_position.y) > 0.002,
		"Skis did not take independent terrain heights")
	s.controls = true


## Rail style: entry angle scrubs speed, throws balance or bails when sideways;
## aligned entries lock cleanly; approach anticipation, exit pretzel and
## switch-up re-lock drivers fire.
func _test_rail_style(s: Skier) -> void:
	for input in ["in_lx", "in_ly", "in_rx", "in_ry", "in_pop", "in_tuck", "in_brake"]:
		s.set(input, 0.0)
	s.in_grab_l = false
	s.in_grab_r = false
	s.controls = false
	var r := {}
	var r_idx := -1
	for idx in s.rails.size():
		var rr: Dictionary = s.rails[idx]
		if rr.kind == "rail" and not rr.has("next") and not rr.has("prev"):
			r = rr
			r_idx = idx
			break
	_check(not r.is_empty(), "No flat rail for entry angle test")
	if r.is_empty():
		return
	var a: Vector3 = r.a
	var b: Vector3 = r.b
	var dir := (b - a).normalized()
	var mid := a.lerp(b, 0.5)
	var flat := Vector3(dir.x, 0.0, dir.z).normalized()
	var side := flat.cross(Vector3.UP).normalized()
	var rail_yaw := atan2(flat.x, flat.z)
	# Sideways entry catches an edge.
	s.respawn(s.terrain.point(mid.x, mid.z), rail_yaw, 0.0)
	s._takeoff()
	s.pos = mid + Vector3.UP * 0.25
	s.vel = side * 7.0
	s.body_basis = Basis(Vector3.UP.cross(side).normalized(), Vector3.UP, side)
	s._try_rail()
	_check(s.is_crashed and s.crash_reason.begins_with("rail entry"),
		"Sideways rail entry did not bail (%s)" % s.crash_reason)
	# Aligned entry locks cleanly; a 30-degree entry scrubs speed and kicks balance.
	s.respawn(s.terrain.point(mid.x, mid.z), rail_yaw, 0.0)
	s._takeoff()
	s.pos = mid + Vector3.UP * 0.25
	s.vel = flat * 8.0
	s.body_basis = Basis(Vector3.UP.cross(flat).normalized(), Vector3.UP, flat)
	_check(s._try_rail() and s.on_rail, "Aligned rail entry did not lock")
	var clean_speed := s.rail_speed
	var clean_bal := absf(s.rail_bal_v)
	var clean_entry := s._rail_entry
	_check(clean_entry > 0.0 and clean_entry < 0.5, "Aligned entry jolt too big (%.2f)" % clean_entry)
	# Leave cleanly: pretzel-out envelope should rise on the first air ticks.
	s._leave_rail(false)
	_check(s._rail_leave_side != 0.0 and s._rail_leave_t == 0.0, "Rail exit driver missing")
	for i in 10:
		s.step(DT)
	_check(s._rail_leave_amp > 0.15, "Pretzel-out animation did not play (%.2f)" % s._rail_leave_amp)
	# Re-lock the same rail facing the opposite way after a half-turn.
	s._rail_exit_t = 0.0
	s._pending_rail = {"idx": r_idx, "kind": r.kind, "rel": 0.0, "rel2": 0.0,
		"dist": 0.0, "switchups": 0, "spin_on": 0.0}
	s.state = Skier.St.AIR
	s.pos = mid + Vector3.UP * 0.25
	s.vel = dir * 6.0 - Vector3.UP
	s.takeoff_switch = false
	s.air_yaw = PI
	s.body_basis = Basis(Vector3.UP.cross(-flat).normalized(), Vector3.UP, -flat)
	s._try_rail()
	_check(s.on_rail and int(s._pending_rail.get("switchups", 0)) == 1 and s._switchup_t <= 0.001,
		"Switch-up re-lock did not register")
	# Oblique entry scrubs speed and throws the balance.
	s.respawn(s.terrain.point(mid.x, mid.z), rail_yaw, 0.0)
	s._takeoff()
	var ang := deg_to_rad(30.0)
	var vdir := (flat * cos(ang) + side * sin(ang)).normalized()
	s.pos = mid + Vector3.UP * 0.25
	s.vel = vdir * 8.0
	s.body_basis = Basis(Vector3.UP.cross(vdir).normalized(), Vector3.UP, vdir)
	_check(s._try_rail() and s.on_rail, "Oblique rail entry did not lock")
	_check(s.rail_speed < clean_speed - 0.4, "Oblique entry did not scrub speed (%.2f vs %.2f)" % [s.rail_speed, clean_speed])
	_check(absf(s.rail_bal_v) > clean_bal + 0.1, "Oblique entry did not throw balance (%.2f vs %.2f)" % [s.rail_bal_v, clean_bal])
	_check(s._rail_entry > clean_entry + 0.1, "Oblique entry jolt not stronger (%.2f vs %.2f)" % [s._rail_entry, clean_entry])
	# Approaching a rail on the snow wakes the anticipation driver.
	s.controls = true
	var pre := a - flat * 3.0
	s.respawn(s.terrain.point(pre.x, pre.z), rail_yaw, 7.0)
	for i in 30:
		s.step(DT)
	_check(s._rail_antic > 0.3, "Approaching a rail did not anticipate (%.2f)" % s._rail_antic)
	for input in ["in_lx", "in_ly", "in_rx", "in_ry", "in_pop", "in_tuck", "in_brake"]:
		s.set(input, 0.0)
	s.controls = true


## Longest straight box or rail for the switch-up and entry-grade tests.
func _longest_rail(s: Skier, kind: String) -> Dictionary:
	var best := {}
	var best_len := -1.0
	for r in s.rails:
		if r.kind == kind and not r.has("next") and not r.has("prev"):
			var length: float = (r.b - r.a).length()
			if length > best_len:
				best = r
				best_len = length
	return best


## Mount a rail at t0 with a chosen entry skew (degrees off the rail line).
func _mount_rail(s: Skier, r: Dictionary, t0: float, speed: float, skew_deg := 0.0) -> bool:
	for input in ["in_lx", "in_ly", "in_rx", "in_ry", "in_pop", "in_tuck", "in_brake"]:
		s.set(input, 0.0)
	s.in_grab_l = false
	s.in_grab_r = false
	s.controls = true
	var a: Vector3 = r.a
	var b: Vector3 = r.b
	var dir := (b - a).normalized()
	var flat := Vector3(dir.x, 0.0, dir.z).normalized()
	var side := flat.cross(Vector3.UP).normalized()
	var p := a.lerp(b, t0)
	var rail_yaw := atan2(flat.x, flat.z)
	s.respawn(s.terrain.point(p.x, p.z), rail_yaw, 0.0)
	s._takeoff()
	var ang := deg_to_rad(skew_deg)
	var vdir := (flat * cos(ang) + side * sin(ang)).normalized()
	s.pos = p + Vector3.UP * 0.25
	s.vel = vdir * speed
	s.body_basis = Basis(Vector3.UP.cross(vdir).normalized(), Vector3.UP, vdir)
	return s._try_rail() and s.on_rail


## Deliberate switch-up: brake taps on a rail or box swap facing, count the
## move, fire the flourish and respect the cooldown without cheating balance.
func _test_rail_switchup(s: Skier) -> void:
	for kind in ["rail", "box"]:
		var r := _longest_rail(s, kind)
		_check(not r.is_empty(), "No straight %s for switch-up test" % kind)
		if r.is_empty():
			continue
		_check(_mount_rail(s, r, 0.08, 5.0), "Failed to mount %s for switch-up" % kind)
		if not s.on_rail:
			continue
		s.rail_bal = 0.10
		s.rail_bal_v = 0.18
		var yaw0 := s.yaw
		s.in_brake = 1.0
		s.step(DT)
		s.in_brake = 0.0
		s.step(DT)
		_check(s.on_rail, "Switch-up left the %s" % kind)
		_check(int(s._pending_rail.get("switchups", 0)) == 1,
			"Brake tap did not add a switch-up on %s" % kind)
		var flip := absf(wrapf(s.yaw - yaw0, -PI, PI))
		_check(absf(flip - PI) < 0.05, "Switch-up did not reverse facing on %s (%.2f rad)" % [kind, flip])
		_check(s._switchup_t < 0.05, "Switch-up flourish did not reset on %s" % kind)
		_check(absf(s.rail_bal - 0.10) < 0.03 and absf(s.rail_bal_v - 0.18) < 0.08,
			"Switch-up altered rail balance on %s (%.2f, %.2f)" % [kind, s.rail_bal, s.rail_bal_v])
		# Tapping again inside the cooldown must not register another move.
		s.in_brake = 1.0
		s.step(DT)
		s.in_brake = 0.0
		s.step(DT)
		_check(int(s._pending_rail.get("switchups", 0)) == 1,
			"Switch-up cooldown ignored on %s" % kind)
		var guard := 0
		while s.on_rail and s._rail_switch_cd > 0.0 and guard < 240:
			s.in_lx = clampf(-s.rail_bal * 4.0 - s.rail_bal_v * 1.2, -1.0, 1.0)
			s.step(DT)
			guard += 1
		s.in_lx = 0.0
		_check(s.on_rail, "Rail ended before the switch-up cooldown on %s" % kind)
		if s.on_rail:
			var yaw1 := s.yaw
			s.in_brake = 1.0
			s.step(DT)
			s.in_brake = 0.0
			s.step(DT)
			_check(int(s._pending_rail.get("switchups", 0)) == 2,
				"Second switch-up after cooldown did not register on %s" % kind)
			var flip2 := absf(wrapf(s.yaw - yaw1, -PI, PI))
			_check(absf(flip2 - PI) < 0.05, "Second switch-up did not flip back on %s" % kind)
	for input in ["in_lx", "in_ly", "in_rx", "in_ry", "in_pop", "in_tuck", "in_brake"]:
		s.set(input, 0.0)
	s.respawn(s.terrain.course_point(30.0), 0.0, 0.0)


## Land with a chosen pending rail record to check entry-grade scoring and clean handling.
func _land_with_rail(s: Skier, pending: Dictionary) -> Dictionary:
	var reports: Array = []
	var cb := func(info: Dictionary): reports.append(info)
	s.trick_done.connect(cb)
	var p := s.terrain.course_point(30.0, 0.0)
	var n := s.terrain.normal(p.x, p.z)
	s.respawn(p, 0.0, 0.0)
	s._takeoff()
	var f := Vector3(sin(s.yaw), 0.0, cos(s.yaw))
	f = (f - n * f.dot(n)).normalized()
	s.body_basis = Basis(n.cross(f).normalized(), n, f)
	s.pos = Vector3(p.x, s.terrain.height(p.x, p.z) + 0.02, p.z)
	s.vel = f * 8.0 - n * 3.0
	s.tuck_s = 0.0
	s.air_t = 1.0
	s._pending_rail = pending.duplicate(true)
	s._land(s.terrain.height(p.x, p.z))
	s.trick_done.disconnect(cb)
	return reports[0] if not reports.is_empty() else {}


## Rail entry-angle grading: aligned mounts stay clean with their old names and
## full score; oblique mounts are sketchy, renamed/penalised and break combos.
func _test_rail_entry_grade(s: Skier) -> void:
	var r := _longest_rail(s, "box")
	_check(not r.is_empty(), "No straight box for entry grading test")
	if r.is_empty():
		return
	_check(_mount_rail(s, r, 0.25, 6.0, 0.0), "Aligned box mount failed")
	_check(float(s._pending_rail.get("entry_deg", 99.0)) < 5.0 and bool(s._pending_rail.get("clean_entry", false)),
		"Aligned box mount was not graded clean (%s)" % str(s._pending_rail))
	var aligned_pending: Dictionary = s._pending_rail.duplicate(true)
	s._pending_rail = {}
	_check(_mount_rail(s, r, 0.25, 6.0, 40.0), "Oblique box mount failed")
	_check(float(s._pending_rail.get("entry_deg", 0.0)) > 30.0 and not bool(s._pending_rail.get("clean_entry", true)),
		"Oblique box mount was not graded sketchy (%s)" % str(s._pending_rail))
	var oblique_pending: Dictionary = s._pending_rail.duplicate(true)
	s._pending_rail = {}
	var base := {"kind": "air", "air": 1.0, "spin": 0.0, "flip": 0.0, "max_tilt": 10.0, "clean": true}
	var ai := base.duplicate()
	ai["rail"] = aligned_pending
	var bi := base.duplicate()
	bi["rail"] = oblique_pending
	var ares := Tricks.describe(ai)
	var bres := Tricks.describe(bi)
	_check(ares.name == "Box 50-50" and bool(ares.clean), "Clean aligned box trick changed (%s)" % ares.name)
	_check(not bool(bres.clean) and String(bres.name).begins_with("Sketchy Box "),
		"Sketchy oblique box trick not graded/renamed (%s, clean=%s)" % [bres.name, str(bres.clean)])
	_check(int(bres.points) < int(ares.points) * 0.8,
		"Sketchy rail mount did not lose points (%d vs %d)" % [int(bres.points), int(ares.points)])
	# The skier's landing report carries the rail sketchiness into info.clean.
	var aligned_info := _land_with_rail(s, aligned_pending)
	var oblique_info := _land_with_rail(s, oblique_pending)
	_check(not aligned_info.is_empty() and bool(aligned_info.get("clean", false)),
		"Clean aligned rail landing lost clean flag")
	_check(not oblique_info.is_empty() and not bool(oblique_info.get("clean", true)),
		"Sketchy rail mount landing reported clean")
	var ores := Tricks.describe(oblique_info) if not oblique_info.is_empty() else {}
	_check(not oblique_info.is_empty() and String(ores.get("name", "")) == String(bres.name),
		"Landing report trick name mismatch (%s vs %s)" % [str(ores.get("name", "")), bres.name])
	# A sketchy rail mount breaks an active park combo like a sketchy landing.
	game.mode = game.Mode.PARK
	game.state = game.State.RACE
	game.combo_pts = 500
	game.combo_n = 2
	game.combo_t = 1.0
	if not oblique_info.is_empty():
		game._on_trick(oblique_info)
	_check(game.combo_n == 1 and game.combo_pts < 500,
		"Sketchy rail mount did not break the combo (n=%d pts=%d)" % [game.combo_n, game.combo_pts])
	game.combo_pts = 0
	game.combo_n = 0
	game.combo_t = 0.0
	game.best_trick = ""
	game.best_trick_pts = 0
	game.hud.combo(0, 0)
	game.state = game.State.TITLE
	for input in ["in_lx", "in_ly", "in_rx", "in_ry", "in_pop", "in_tuck", "in_brake"]:
		s.set(input, 0.0)
	s.respawn(s.terrain.course_point(30.0), 0.0, 0.0)


func _test_rails(s: Skier) -> void:
	var kink := -1
	for i in s.rails.size():
		if s.rails[i].has("next"):
			kink = i
	_check(kink >= 0, "Missing kink")
	if kink < 0:
		return
	var rail := s.rails[kink]
	s.respawn(rail.a.lerp(rail.b, 0.03), 0.0, 12.0)
	_check(s._try_rail(), "Failed to mount kink")
	for i in 200:
		s.in_lx = clampf(-s.rail_bal * 4.0 - s.rail_bal_v * 1.2, -1.0, 1.0)
		s.step(DT)
	_check(s.on_rail and s.rail_i == rail.next and s._pending_rail.dist > 9.0
			and s._pending_rail.switchups == 0, "Kink lost slide distance or added a switch-up")
	s.in_lx = 0.0
	s.in_pop = 0.5
	s.step(DT)
	s.in_pop = 0.0
	s.step(DT)
	_check(s.airborne, "Rail magnet cancelled a short ollie")
	# Riding into a rail below the binding catches the legs.
	for r in s.rails:
		if r.kind == "rail" and not r.has("next") and not r.has("prev"):
			var mid: Vector3 = r.a.lerp(r.b, 0.5)
			s.respawn(s.terrain.point(mid.x, mid.z), 0.0, 6.0)
			s._try_rail()
			_check(s.is_crashed and s.crash_reason == "rail clip", "Skier passed through a rail")
			break


func _test_crash(s: Skier) -> void:
	var box := s.rails[0]
	var mid: Vector3 = box.a.lerp(box.b, 0.5)
	s.respawn(s.terrain.point(mid.x, mid.z), 0.0, 10.0)
	s._try_rail()
	_check(s.is_crashed, "Skier passed through box")
	if not s.is_crashed:
		return
	_check(s.rag_p[Skier.R_PELVIS].distance_to(s.pos) < 1.2, "Stale ragdoll pose")
	for i in 240:
		s.step(DT)
	for k in Skier.R_COUNT:
		var p := s.rag_p[k]
		_check(p.is_finite() and p.y >= s.terrain.height(p.x, p.z) + Skier.RAG_RADIUS[k] - 0.0001,
				"Ragdoll particle %d penetrated snow" % k)
	# Limbs, skis and poles rest on the snow along their length as well.
	for seg in Skier.RAG_SEGMENTS:
		for at: float in seg[4]:
			var q: Vector3 = s.rag_p[seg[0]].lerp(s.rag_p[seg[1]], at)
			_check(q.y >= s.terrain.height(q.x, q.z) + float(seg[2]) * 0.5,
					"Ragdoll segment %d-%d sank into snow" % [seg[0], seg[1]])
	# Only a slow body may be respawned before it settles.
	s.rag_asleep = false
	s.rag_still_t = 0.0
	s.rag_t = 5.0
	s.speed = 6.0
	_check(not s.rag_finished(), "Respawned a ragdoll that was still sliding")
	s.speed = 1.0
	_check(s.rag_finished(), "Slow ragdoll never finished")


## Rig/pose gates: joint limits, foot-ski pin, grab reach, transition smoothness,
## skin weights, frame cost, determinism and the checked-in golden snapshot.
func _test_pose_checks() -> void:
	var lab := PoseChecks.new_lab_skier(root)
	var res: Dictionary = PoseChecks.run_suite(lab, {"golden": PoseChecks.GOLDEN_PATH})
	for f in res.failures:
		_check(false, "Pose: " + str(f))
	lab.free()
