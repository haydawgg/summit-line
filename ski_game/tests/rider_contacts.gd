extends SceneTree
## Godot --headless --path ski_game --script res://tests/rider_contacts.gd
## Live held grabs and edge changes, not just the settled pose snapshots.

const Core = preload("res://tests/pose_lab_core.gd")
const Checks = preload("res://tests/pose_checks.gd")
const DT := Core.DT
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok and not failed:
		push_error(message)
		failed = true


func _pop(s: Skier, grip: String, side: int) -> void:
	Core._spawn(s, 10.0)
	s.controls = true
	s._do_pop(1.0)
	s.in_lx = -float(side) if grip in ["Japan", "Mute", "Blunt"] else 0.0
	s.in_ly = 1.0 if grip in ["Japan", "Tip"] else (-1.0 if grip in ["Tail", "Blunt"] else 0.0)
	s.in_grab_l = side <= 0
	s.in_grab_r = side >= 0


func _held_grab(s: Skier, grip: String, side: int) -> void:
	_pop(s, grip, side)
	var held := false
	var landed := false
	var worst := 0.0
	var low := INF
	var label := "%s (%d)" % [grip, side]
	for i in 320:
		s.step(DT)
		s.update_visual(1.0, DT)
		if s.is_crashed:
			_check(false, label + " crashed")
			return
		if s.airborne and s._grab_weight > 0.98:
			worst = maxf(worst, Checks._grab_reach_error(s))
			if s._brace > 0.5:
				held = s.grab_name == grip and s._pose_grab == grip and s._pose_side == side
		if s.grounded and not landed:
			landed = true
			_check(s._grab_weight > 0.95 and held, label + " did not hold through contact")
			_check(s.ski_l.basis.z.angle_to(s.ski_r.basis.z) < deg_to_rad(1.0), label + " stayed split")
		if s._brace > 0.5 or (landed and s._grab_weight > 0.0):
			var m := Checks.evaluate(s)
			_check(m.non_finite == 0 and m.clearance >= 0.0, label + " intersecting or non-finite rider")
			for key in ["foot_pin", "boot_ski", "leg_chain", "arm_chain", "joint_anchor", "ortho"]:
				_check(m[key] <= Checks.GATES[key], label + " lost " + key)
			for key in ["tip_l", "tip_r", "tail_l", "tail_r"]:
				var point: Vector3 = s.body.global_transform * s.joints[key]
				low = minf(low, point.y - s.terrain.height(point.x, point.z))
		if landed and s._grab_weight <= 0.0:
			break
	_check(landed and low >= -0.01 and low < 0.08, label + " missed snow contact")
	_check(worst <= Checks.GATES.grab, label + " lost the binding")
	print("  %s: peak grip error %.3f m; lowest tip/tail %.3f m" % [label, worst, low])


func _turns(s: Skier, speed: float) -> void:
	Core._spawn(s, speed)
	s.controls = true
	s.update_visual(1.0, DT)
	var prev := [s.joints.pole_l, s.joints.pole_r]
	var low := INF
	var peak := 0.0
	var sides := {}
	for i in 720:
		s.in_lx = 0.85 if (i / 180) % 2 == 0 else -0.85
		s.step(DT)
		s.update_visual(1.0, DT)
		for j in 2:
			var pole: Vector3 = s.joints.pole_l if j == 0 else s.joints.pole_r
			var hand: Vector3 = s.joints.hand_l if j == 0 else s.joints.hand_r
			if s._plant_swing > 0.0 and (s._plant_side > 0.0) == (j == 0):
				sides[j] = true
				peak = maxf(peak, pole.distance_to(prev[j]))
				_check(absf(pole.distance_to(hand) - (s.POLE_LEN - 0.06)) < 0.0001, "Pole changed length")
				var p: Vector3 = s.body.global_transform * pole
				low = minf(low, p.y - s.terrain.height(p.x, p.z))
			prev[j] = pole
	_check(sides.size() == 2 and low > -0.12 and low < 0.01, "Missing plant or basket buried in snow")
	_check(peak < 0.10, "Pole snapped during a linked turn or interrupted plant")
	print("  %.0f m/s: pole low %.3f m; peak step %.3f m" % [speed, low, peak])


# Render two identical skiers with and without the cosmetic correction, then
# force a crash at the same tick. The contact filters must never diverge.
func _history(s: Skier, raw: Skier, tick: int) -> void:
	for skier: Skier in [s, raw]:
		if tick < 250:
			_pop(skier, "Truck Driver", 0)
		else:
			Core._spawn(skier, 10.0)
			skier.controls = true
	var changed := false
	for i in tick:
		for skier: Skier in [s, raw]:
			if tick >= 250:
				skier.in_lx = 0.85 if i < 180 else -0.85
			skier.step(DT)
			skier.update_visual(1.0, DT, skier == raw)
		changed = changed or s.joints.pole_l != raw.joints.pole_l
		# ski_contacts() gives the mesh anchors for drawing tracks, not the
		# contacts used by physics. Compare the actual stance and COM here.
		_check(s.state == raw.state and s.vel == raw.vel and s.com == raw.com
				and s._pose_transform() == raw._pose_transform() and s.ground_n == raw.ground_n
				and s.ang_mom == raw.ang_mom and s.render_focus == raw.render_focus,
				"Visual correction changed motion, contact or camera focus")
	_check(changed, "Did not exercise a corrected pose")
	s._crash()
	raw._crash()
	for i in 24:
		_check(s.rag_p == raw.rag_p and s.rag_prev == raw.rag_prev, "Ragdoll diverged after corrected pose")
		s.step(DT)
		raw.step(DT)


func _run() -> void:
	var s := Checks.new_lab_skier(root)
	var raw := Checks.new_lab_skier(root)
	for park in [true, false]:
		s.terrain = Terrain.new(park)
		s.rails = s.terrain.rails
		print("Park" if park else "Race")
		for pair in Core.GRABS:
			_held_grab(s, pair[0], pair[1])
		for speed in [5.0, 10.0, 15.0, 22.0]:
			_turns(s, speed)
	raw.terrain = s.terrain
	raw.rails = s.rails
	for tick in [64, 207, 286]:
		_history(s, raw, tick)
	s.free()
	raw.free()
	if not failed:
		print("Rider contact checks passed")
	quit(1 if failed else 0)
