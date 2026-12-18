extends SceneTree
## godot --headless --path ski_game --script res://tests/kicker_drive.gd
## A charged pop on the first Park kicker, seen through the actual chase lens.
## Inspect the transition, not just the loaded and extended pose snapshots.

const Game = preload("res://scripts/main.gd")
const Checks = preload("res://tests/pose_checks.gd")
var game := Game.new()
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		push_error(what)
		failed = true


func _run() -> void:
	root.size = Vector2i(1600, 900)
	root.add_child(game)
	game.set_process(false)
	_check_lip_normals(game.terrain)
	for hz in [30, 60, 144]:
		_pop(hz)
	game.free()
	print("Kicker drive ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)


## At each takeoff (including lips on bin boundaries), the slope sample on
## the inside must stop at the lip. Outside its width the stencil is centred.
func _check_lip_normals(t: Terrain) -> void:
	for f in t.features:
		for offset: float in [-0.25, 0.0, 0.25]:
			var z := float(f.lip) + offset
			for inside in [true, false]:
				var x := t.center_x(z) + float(f.d)
				if not inside:
					x += float(f.w) * 0.5 + float(f.fall) + 0.01
				var back := Terrain.NORMAL_STEP
				var front := Terrain.NORMAL_STEP
				if inside and offset <= 0.0:
					front = -offset
				elif inside:
					back = offset
				var slope := (t.height(x, z + front) - t.height(x, z - back)) / (front + back)
				var n := t.normal(x, z)
				_check(is_equal_approx(-n.z / n.y, slope), "Wrong slope stencil at lip %s, offset %s" % [f.lip, offset])


func _span(s: Skier) -> float:
	var left := game.cam.unproject_position(s.body.to_global(s.joints.hand_l))
	var right := game.cam.unproject_position(s.body.to_global(s.joints.hand_r))
	return absf(right.x - left.x)


func _pop(hz: int) -> void:
	game._reset_run()
	game._start_countdown()
	game._go()
	game._rec = null
	game.jump_log.clear()
	var s := game.skier
	var lip: float = game.terrain.features[0].lip
	var loaded := 0.0
	var opened := 0.0
	var bend := 0.0
	var held := false
	for frame in 16 * hz:
		game._process(1.0 / hz)
		if not game.jump_log.is_empty():
			break
		if loaded == 0.0:
			if s.pos.z >= lip - 2.0:
				loaded = _span(s)
				Input.action_release("pop")
			elif s.pos.z > lip - 25.0:
				Input.action_press("pop")
		elif s.airborne:
			if s.air_t <= 0.18:
				var m := Checks.evaluate(s)
				opened = maxf(opened, _span(s))
				bend = maxf(bend, m.elbow_max_deg)
				_check(m.arm_chain < Checks.GATES.arm_chain and m.clearance >= 0.0, "Invalid launch pose")
			elif s.air_t < 0.6:
				Input.action_press("grab_l")
				if s.grab_name == "Safety" and s._grab_weight >= 1.0:
					held = true
					_check(Checks.evaluate(s).grab <= Checks.GATES.grab, "Missed the binding")
			else:
				Input.action_release("grab_l")
	Input.action_release("pop")
	Input.action_release("grab_l")
	print("  %d Hz: %.1f → %.1f px, peak bend %.1f°" % [hz, loaded, opened, bend])
	_check(loaded > 0.0 and opened > loaded * 1.25, "Gloves folded inward on the drive")
	_check(bend < 80.0, "Elbows doubled back at release")
	_check(held and not game.jump_log.is_empty() and game.jump_log[0].result == "clean", "Lost the Safety landing")
