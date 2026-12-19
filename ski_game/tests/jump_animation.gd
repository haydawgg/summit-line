extends SceneTree
## Fixed-clock jumps through normal rider/game input and the actual rendered pose.
## tools/run-tests.sh jump_animation

const Game = preload("res://scripts/main.gd")
const Core = preload("res://tests/pose_lab_core.gd")
const Checks = preload("res://tests/pose_checks.gd")
const DT := Core.DT
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		push_error(what)
		failed = true


func _run() -> void:
	var s := Checks.new_lab_skier(root)
	var tap := _hop(s, 10)
	var full := _hop(s, 110)
	_check(tap.peak_t <= 0.067 and tap.peak_t < tap.air * 0.24,
			"A tap still extends near the apex")
	_check(full.peak_t > tap.peak_t + 0.035 and full.peak_t <= 0.125
			and full.peak > tap.peak + 0.25, "Full charge lost its longer, stronger push")
	_check(tap.finished_early and full.finished_early, "The jump drive fought the landing brace")
	_expired_pop(s)
	_late_then_natural(s)
	s.free()

	root.size = Vector2i(1600, 900)
	var game := Game.new()
	root.add_child(game)
	game.set_process(false)
	for hz in [30, 60, 144, 240]:
		_spin(game, hz, false)
		_spin(game, hz, true)
	_spin(game, 60, false, -1.0)
	_spin(game, 240, true, -1.0)
	game.free()
	print("Jump animation ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)


func _hop(s: Skier, charge_ticks: int) -> Dictionary:
	Core._spawn(s, 10.0)
	s.controls = true
	s.in_pop = 1.0
	Core._steps(s, charge_ticks)
	s.in_pop = 0.0
	var peak := 0.0
	var peak_t := 0.0
	var peak_hip := -1.0
	var hip_t := 0.0
	var air := 0.0
	var ext := 0.0
	for i in 260:
		s.step(DT)
		s.update_visual(1.0, DT)
		if not s.airborne:
			break
		air = s.air_t
		ext = s._jump_extension()
		if ext > peak:
			peak = ext
			peak_t = air
		if s.joints.pelvis.y > peak_hip:
			peak_hip = s.joints.pelvis.y
			hip_t = air
	_check(s.grounded and air > 0.25 and peak > 0.4, "Straight test hop did not land cleanly")
	_check(hip_t < 0.18, "The rendered legs still extended late")
	print("  hop %d charge ticks: peak %.0f ms (rendered hips %.0f ms), air %.0f ms" % [
			charge_ticks, peak_t * 1000.0, hip_t * 1000.0, air * 1000.0])
	return {"air": air, "peak": peak, "peak_t": peak_t,
			"finished_early": ext < 0.015 and s._brace > 0.5}


func _expired_pop(s: Skier) -> void:
	var lip: float = s.terrain.features[0].lip
	Core._spawn(s, 14.0, lip - 25.0)
	s.controls = true
	s.in_pop = 1.0
	for i in 1200:
		if s.airborne and s.air_t > Skier.COYOTE:
			var before := s.vel.y
			var strength := s._jump_pose_strength
			s.in_pop = 0.0
			s.step(DT)
			_check(s._jump.pop < 0.0 and s._jump.late == 0.0 and s.vel.y < before
					and s._jump_pose_strength == strength, "Expired pop changed the current jump")
			return
		s.step(DT)
	_check(false, "Did not reach the lip for the expired-pop check")


func _late_then_natural(s: Skier) -> void:
	var lip: float = s.terrain.features[0].lip
	Core._spawn(s, 14.0, lip - 25.0)
	s.controls = true
	s.assist = 1
	s.in_pop = 1.0
	var launched := false
	var accepted := false
	var landed := false
	var natural := false
	for i in 4600:
		var release := launched and not accepted and s.airborne and s.air_t >= 0.054
		var before := s.vel.y
		var weight := s._jump_extension()
		if release:
			s.in_pop = 0.0
		s.step(DT)
		if not launched and s.airborne:
			launched = true
		elif release:
			accepted = true
			_check(s._jump.late > 0.05 and s._jump.late < 0.06 and s.vel.y - before > 3.6,
					"Just-late pop impulse was not applied")
			_check(s._jump_pose_strength > 0.95 and absf(weight - s._jump_extension()) < 0.045,
					"The current pose did not smoothly take the late charge")
			print("  late pop %.1f ms: y-speed %.2f -> %.2f m/s, drive strength %.2f" % [
					s._jump.late * 1000.0, before, s.vel.y, s._jump_pose_strength])
		elif accepted and s.grounded:
			landed = true
		elif landed and s.airborne and s.pos.z >= 245.0:
			natural = true
			_check(s._jump.pop < 0.0 and s._jump_pose_strength <= 0.551,
					"The next natural kicker inherited a late pop")
			print("  natural Park kicker at %.2f m: drive strength %.2f" % [s.pos.z, s._jump_pose_strength])
			break
		if s.is_crashed:
			break
	_check(launched and accepted and landed and natural, "Did not ride both test kickers")
	s.assist = 0


func _spin(game: Game, hz: int, held: bool, direction := 1.0) -> void:
	var spin_action := "upper_right" if direction > 0.0 else "upper_left"
	Input.action_release("pop")
	Input.action_release(spin_action)
	game._reset_run()
	game._start_countdown()
	game._go()
	game._rec = null
	var s := game.skier
	var lip: float = game.terrain.features[0].lip
	var charging := false
	var released := false
	var entered := false
	var max_step := 0.0
	var max_turn := 0.0
	var previous_glove := Vector3.ZERO
	var previous_facing := Vector3.FORWARD
	for i in 15 * hz:
		game._process(1.0 / hz)
		var glove: Vector3 = s.joints.hand_l if direction > 0.0 else s.joints.hand_r
		var facing := s.global_basis.z
		if released and s.airborne:
			var step := glove.distance_to(previous_glove)
			var turn := rad_to_deg(facing.angle_to(previous_facing))
			max_step = maxf(max_step, step)
			max_turn = maxf(max_turn, turn)
			if not entered:
				entered = true
				_check(s._jump.spin_rate * direction < -260.0 \
					and (s._jump.coil * direction > 0.8 if held else s._jump.coil == 0.0),
						"Matched spin lost its original physics")
				print("  spin %d Hz, held=%s, side=%+.0f: first glove %.1f cm" % [hz, held, direction, step * 100.0])
				if hz == 240:
					_check(step < 0.065, "Glove jumped on the first spin tick")
			var m := Checks.evaluate(s)
			_check(m.arm_chain < Checks.GATES.arm_chain and m.clearance >= 0.0,
					"Arm chain or clearance failed during spin handoff")
			if s.air_t > 0.10:
				break
		previous_glove = glove
		previous_facing = facing
		if not charging and s.pos.z >= lip - 25.0:
			charging = true
			Input.action_press("pop")
			Input.action_press(spin_action)
		elif charging and not released and s.pos.z >= lip - 2.0:
			released = true
			Input.action_release("pop")
			if not held:
				Input.action_release(spin_action)
	Input.action_release("pop")
	Input.action_release(spin_action)
	print("  spin %d Hz, held=%s: peak glove %.1f cm, root %.1f deg/frame" % [
			hz, held, max_step * 100.0, max_turn])
	_check(entered, "The rider never entered the spin")
	if hz >= 60:
		_check(max_turn < 10.5, "Held twist snapped the model root")
