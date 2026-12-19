extends SceneTree
## Coast from a slow Park drop-in or Race start with the normal tuck input.
## Check both visible poles over complete strokes, not just the pose at rest.

const Game = preload("res://scripts/main.gd")

# Direct suite runs must not checkpoint synthetic progress or replace the last replay.
class Session extends Game:
	func _load_best() -> void: pass
	func _save_config() -> void: pass
	func _checkpoint_progress() -> void: pass
	func _begin_recording() -> void:
		_run_tick = 0  # Real rider inputs, but nothing for the next reset to save.

var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _ride(g: Game, hz: int) -> void:
	g._reset_run()
	g.spawn_i = 0
	g._start_countdown()
	g._go()
	Input.action_press("tuck")
	var s := g.skier
	var prior := 0.0
	var previous: Array[Vector3] = []
	var prev_steps := [Vector3.ZERO, Vector3.ZERO]
	var wraps := 0
	var wrap_step := 0.0
	var wrap_accel := 0.0
	var worst_step := 0.0
	var length_error := 0.0
	var min_drive := INF
	var min_recovery := INF
	var min_z := INF
	var max_z := -INF
	for frame in 3 * hz:
		g._process(1.0 / hz)
		var u := s._push_ph
		if s._push_w < 0.99:
			previous.clear()
			prior = u
			continue
		var tips: Array[Vector3] = [s.joints.pole_l, s.joints.pole_r]
		var hands := [s.joints.hand_l, s.joints.hand_r]
		var wrapped := u < prior and not previous.is_empty()
		wraps += int(wrapped)
		for i in 2:
			var tip := tips[i]
			length_error = maxf(length_error, absf(tip.distance_to(hands[i]) - (Skier.POLE_LEN - 0.06)))
			var world: Vector3 = s.body.global_transform * tip
			var height := world.y - s.terrain.height(world.x, world.z)
			if u > 0.18 and u < 0.35: min_drive = minf(min_drive, height)
			if u > 0.67 and u < 0.86: min_recovery = minf(min_recovery, height)
			min_z = minf(min_z, tip.z)
			max_z = maxf(max_z, tip.z)
			if not previous.is_empty():
				var step := tip - previous[i]
				worst_step = maxf(worst_step, step.length())
				if wrapped:
					wrap_step = maxf(wrap_step, step.length())
					wrap_accel = maxf(wrap_accel, (step - prev_steps[i]).length() * hz * hz)
				prev_steps[i] = step
		previous = tips
		prior = u
	Input.action_release("tuck")
	# At 144 Hz a rendered frame can span either one or two 240 Hz sim ticks.
	var max_dt := ceilf(1.0 / (Game.SUBSTEP * hz) - 0.000001) * Game.SUBSTEP
	_check(wraps >= 2, "Fixture never repeated the stroke")
	_check(wrap_step < 1.5 * max_dt and wrap_accel < 125.0, "Pole jumped at the recovery/plant seam")
	_check(worst_step < 16.0 * max_dt, "Pole jump moved elsewhere in the stroke")
	_check(length_error < 0.0001 and min_drive < 0.06 and min_recovery > 0.08
			and max_z - min_z > 1.0, "Lost plant, clear recovery, shaft length or stroke sweep")
	print("  %s %d Hz: %d wraps, peak wrap %.1f cm, full stroke %.2f m" % [
			"Park" if g.mode == Game.Mode.PARK else "Race", hz, wraps, wrap_step * 100.0, max_z - min_z])


func _run() -> void:
	var game := Session.new()
	root.add_child(game)
	game.set_process(false)
	for mode in [Game.Mode.PARK, Game.Mode.RACE]:
		if game.mode != mode:
			await game._transition_to(mode)
		for hz in [30, 60, 144, 240]:
			_ride(game, hz)
	game.free()
	print("Double-pole push ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
