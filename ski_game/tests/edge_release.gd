extends SceneTree
## Godot --headless --path ski_game --script res://tests/edge_release.gd

const Game = preload("res://scripts/main.gd")
const DT := Game.SUBSTEP
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _run() -> void:
	var s := Skier.new()
	root.add_child(s)
	s.controls = true
	for park in [true, false]:
		s.terrain = Terrain.new(park)
		for switch in [false, true]:
			for side in [-1.0, 1.0]:
				for reverse in [false, true]:
					# Revision 2 and older load and release at the same rate.
					s.physics_revision = 2
					var old := _carve(s, switch, side, reverse)
					s.physics_revision = Skier.PHYSICS_REVISION
					var now := _carve(s, switch, side, reverse)
					_check(old.entry == now.entry, "Release tuning changed turn-in or sustained grip")
					_check(old.ticks == 74, "Pre-revision-3 edge timing changed")
					_check(now.ticks >= 36 and now.ticks <= 48, "Deep edge did not roll off in 150–200 ms")
					_check(now.turn < old.turn * 0.7, "Skis kept pulling across the intended line")
	s.free()
	print("Edge release ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)


func _carve(s: Skier, switch: bool, side: float, reverse: bool) -> Dictionary:
	var park := s.terrain.park
	s.respawn(s.terrain.course_point(25.0 if park else 120.0), 0.0, 16.0 if park else 32.0, switch)
	var stick := Vector2.ZERO
	for i in 108:  # Hold a full edge for 450 ms, including stick smoothing.
		stick = Game.smooth_stick(stick, Vector2(side, 0.0), DT)
		s.in_lx = stick.x
		s.step(DT)
	var entry := [s.pos, s.vel, s.yaw, s.edge]
	var sign_in := side * (-1.0 if switch else 1.0)
	var heading := atan2(s.vel.x, s.vel.z)
	var target := Vector2(-side, 0.0) if reverse else Vector2.ZERO
	var ticks := 0
	var turn := 0.0
	for i in 144:
		stick = Game.smooth_stick(stick, target, DT)
		s.in_lx = stick.x
		var before := s.edge
		s.step(DT)
		if ticks == 0 and s.edge * sign_in <= 0.01:
			ticks = i + 1
		turn = maxf(turn, angle_difference(atan2(s.vel.x, s.vel.z), heading) * sign_in)
		_check(absf(s.edge - before) < 0.032, "Edge snapped through transition")
		if absf(before) <= 0.1 or before * sign_in < 0.0:
			_check(absf(s.edge - before) <= 3.5 * DT + 1e-6, "Crossing flat boosted the next turn")
	_check(s.grounded and s.riding_switch == switch, "Carve lost the snow or changed stance")
	if reverse:
		_check(s.edge * sign_in < -0.95, "Opposite edge never set")
	else:
		_check(absf(s.edge) < 0.001, "Neutral stick failed to flatten skis")
	return {"entry": entry, "ticks": ticks, "turn": turn}
