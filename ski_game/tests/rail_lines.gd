extends SceneTree
## Godot --headless --path ski_game --script res://tests/rail_lines.gd
## A full approach, takeoff, slide, optional hop, dismount and snow landing
## on the park's mega box. No injected contacts, grades or scoring events.

class Rider extends "res://scripts/main.gd":
	var trial := ""
	var slide := 0
	var twist := 0.0

	func _read_controls(_dt := SUBSTEP) -> void:
		var s := skier
		var hop := trial in ["hop", "chain", "regrab", "turn"]
		s.in_pop = 1.0 if _run_tick < 96 or (hop and slide > 0 and slide <= 96) else 0.0
		s.in_lx = clampf(-s.rail_bal * 4.0 - s.rail_bal_v * 1.2, -1.0, 1.0) if s.on_rail else 0.0
		s.in_brake = 1.0 if trial == "tap" and slide == 40 else 0.0
		s.in_rx = twist if s.on_rail and slide >= 40 and slide <= 96 else 0.0
		var grip := s.airborne and s.air_t < (0.24 if trial == "short" else 0.30)
		var entry := jump_log.is_empty() and trial in ["safety", "short", "chain", "regrab"]
		s.in_grab_r = grip and (entry or trial in ["chain", "regrab"])
		s.in_grab_l = grip and trial == "chain" and jump_log.size() == 2
		s.in_ly = 1.0 if grip and trial == "chain" and jump_log.size() == 1 else 0.0
		if s.on_rail:
			slide += 1


var game := Rider.new()
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error("%s (v%d, %s, %.1f)" % [message, game.skier.physics_revision, game.trial, game.twist])
		failed = true


func _snapshot() -> Array:
	return [game.skier.state, game.skier.pos, game.skier.vel, game.skier.riding_switch,
		game.best_trick, game.best_trick_pts, game.combo_n, game.combo_pts]


func _ride(trial: String, expected: String, twist := 0.0, revision := Skier.PHYSICS_REVISION) -> int:
	game._reset_run()
	game.trial = trial
	game.twist = twist
	game.slide = 0
	game.jump_log.clear()
	var s := game.skier
	s.physics_revision = revision
	s.legacy_brake = revision < 2
	var box: Dictionary = s.rails.filter(func(r): return r.name == "mega box")[0]
	var dir: Vector3 = box.b - box.a
	dir.y = 0.0
	dir = dir.normalized()
	var p: Vector3 = box.a - dir * 6.2
	var neutral := PackedFloat64Array()
	neutral.resize(Replay.CHANNELS)
	Replay.apply(s, neutral)
	game._start_args = [s.terrain.point(p.x, p.z), atan2(dir.x, dir.z), 8.0, false, Replay.sample(s)]
	s.respawn(game._start_args[0], game._start_args[1], 8.0)
	game._go()
	for tick in 5 * 240:
		game._tick(game.SUBSTEP)
		if (s.grounded and game.slide > 0) or s.is_crashed:
			break
	var replay := game._rec
	game._rec = null  # Leave the player's last replay alone.
	_check(game.slide > 0, "Missed the box")
	_check(game.best_trick == expected, "Expected '%s', got '%s'" % [expected, game.best_trick])
	if expected == "":
		_check(s.is_crashed and game.combo_n == 0, "Sideways catch scored a trick")
	else:
		_check(s.grounded and game.combo_n == 1 and game.combo_pts == game.best_trick_pts,
			"The line must score exactly once at touchdown")
	if trial == "hop":
		_check(game.jump_log.size() == 3 and game.jump_log[1].result == "rail", "Hop did not re-lock")
		if game.jump_log.size() == 3:
			var duration: float = game.jump_log[1].air
			_check(duration > 0.45 if revision >= 4 else duration < 0.2, "Wrong re-lock timing")
	print("  v%d %s %.1f: %s %d" % [revision, trial, twist, game.best_trick, game.best_trick_pts])
	var live := _snapshot()
	if revision == 1:
		replay.header.erase("physics")
	game.jump_log.clear()
	game.start_replay(replay)
	for tick in replay.length:
		game._tick(game.SUBSTEP)
	_check(_snapshot() == live, "Replay changed the rail line")
	return game.best_trick_pts


func _run() -> void:
	root.add_child(game)
	game.set_process(false)
	game.assist = 0
	game.skier.assist = 0
	var bare := _ride("bare", "Box 50-50")
	var safety := _ride("safety", "Safety on Box 50-50")
	_check(safety > bare + 175, "Qualified entry grip lost its points")
	_ride("short", "Box 50-50")
	var hop := _ride("hop", "Box 50-50")
	_ride("tap", "Box 50-50 + 1 switch-up")
	for side in [-1.0, 1.0]:
		var turn := _ride("turn", "Box 50-50 + 1 switch-up", side)
		_check(turn > hop + 175, "Airborne reversal did not earn a switch-up")
		_check(_ride("turn", "Sketchy Box 50-50 + 1 switch-up", side * 0.8) < turn,
			"Oblique re-lock escaped the sketchy penalty")
		_ride("turn", "", side * 0.5)
	var repeat := _ride("regrab", "Safety on Box 50-50")
	_check(repeat > hop + 220 and repeat < hop + 320, "Re-grab did not share one base award")
	_ride("chain", "Safety on Box 50-50 + Tip hop  →  Truck Driver out")
	for revision in [1, 2, 3]:
		_check(_ride("safety", "Box 50-50", 0.0, revision) == 911, "Legacy entry score changed")
		_check(_ride("hop", "Box 50-50 + 1 switch-up", 0.0, revision) == 1037, "Legacy hop score changed")
	game.free()
	print("Rail lines ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
