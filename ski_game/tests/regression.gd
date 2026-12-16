extends SceneTree
## Run with Godot --headless --path ski_game --script res://tests/regression.gd

const Game = preload("res://scripts/main.gd")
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
	game.autopilot = true
	game.auto_trick = {"grab": "rtip"}
	var baseline := _jump(60)
	for hz in [75, 144]:
		_check(_jump(hz) == baseline, "Jump changed at %d Hz" % hz)
	_test_replay()
	game.autopilot = false
	_test_quality()
	_test_terrain_lod()
	_test_pop(game.skier)
	_test_grabs(game.skier)
	_test_animation(game.skier)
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
	var live := _snapshot()
	var jumps := game.jump_log.size()
	_check(jumps > 0, "No jump was reported")
	game._reset_run()
	var r := Replay.load_file(Game.LAST_REPLAY)
	_check(r != null and r.length == 900 * 4, "Replay was not saved")
	if r == null:
		return
	_check(r.events.size() == 1, "Replay lost the respawn event")
	game.autopilot = false
	game.jump_log.clear()
	game.start_replay(r)
	for i in 900:
		game._process(1.0 / 60.0)
	var again := _snapshot()
	_check(again == live, "Replay diverged from the run")
	if again != live:
		print("live   ", live)
		print("replay ", again)
	game._process(1.0 / 60.0)
	_check(game.state == game.State.TITLE, "Replay did not end")
	game.auto_trick = {"grab": "rtip"}


func _test_quality() -> void:
	var keep := game.quality
	for q in 3:
		game.quality = q
		game._apply_quality()
		_check((game.get_viewport().msaa_3d != Viewport.MSAA_DISABLED) == (q == 2), "MSAA preset %d" % q)
		_check(game.env.ssao_enabled == (q > 0), "SSAO preset %d" % q)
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
	for z in [-10.0, 180.0, 700.0, 1300.0]:
		for d in [-30.0, 0.0, 30.0]:
			var skier_pos := t.course_point(z, d)
			var cam := skier_pos - t.course_dir(z) * 7.0 + Vector3.UP * 2.7
			var under := 0
			for key in tiles:
				var active: Array = []
				for mi: MeshInstance3D in tiles[key]:
					var dist := cam.distance_to(mi.get_aabb().get_center())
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
	s.respawn(s.terrain.course_point(30.0), 0.0, 10.0)
	_check(s._shift == 0.0 and s._extend == 0.0 and s._tweak == 0.0 and s._lead == 0.0
			and s._sway == Vector3.ZERO and s._plant_t == 1.0 and s._counter == 0.0,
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
