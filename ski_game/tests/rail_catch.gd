extends SceneTree
## godot --headless --path ski_game --script res://tests/rail_catch.gd
## A body-local pose snapshot cannot see the world-space jump into a slide.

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


func _approach(s: Skier, r: Dictionary, offset: float, power: float) -> void:
	var dir: Vector3 = (r.b - r.a).normalized()
	var pre: Vector3 = r.a - dir * 6.5 + dir.cross(Vector3.UP).normalized() * offset
	Core._clear(s)
	s.respawn(s.terrain.point(pre.x, pre.z), atan2(dir.x, dir.z), 12.0)
	s.controls = true
	s.in_pop = power
	Core._steps(s, 92)
	s.in_pop = 0.0


func _catch(s: Skier, r: Dictionary, offset: float, power: float) -> void:
	_approach(s, r, offset, power)
	var lock := -1
	var step := 0.0
	var tilt := 0.0
	var focus := 0.0
	var error := INF
	var spray := false
	for i in 400:
		var before := s.global_transform
		var camera := s.render_focus
		var was_air := s.airborne
		s.step(DT)
		if s.on_rail and lock < 0:
			lock = i
			_check(was_air and not s._pending_rail.is_empty(), "Missed the aerial lock")
			s.update_visual(0.0, DT)
			_check(s.global_transform.is_equal_approx(before) and s.render_focus.is_equal_approx(camera),
					"Render interpolation lost the previous pose")
		s.update_visual(1.0, DT)
		if lock < 0:
			continue
		if i == lock:
			_check(s.global_position.distance_to(s.pos) > 0.35 and not s.spray.emitting,
					"Snapped to the feature or started throwing spray in the air")
		step = maxf(step, before.origin.distance_to(s.global_position))
		tilt = maxf(tilt, rad_to_deg(before.basis.y.angle_to(s.global_basis.y)))
		focus = maxf(focus, camera.distance_to(s.render_focus))
		var gap := s.global_position.distance_to(s.pos)
		_check(gap <= error + 0.0001, "Caught skis moved away from the rail")
		error = gap
		spray = spray or s.spray.emitting
		if i - lock == 36:
			break
	_check(lock >= 0 and error < 0.001 and spray, "Never settled into the slide")
	_check(step < 0.10 and focus < 0.10 and tilt < 1.8, "Rider or camera jumped at rail contact")
	print("  %s: peak %.4f m, %.2f deg, focus %.4f m per tick" % [r.name, step, tilt, focus])


func _crash_history(s: Skier, raw: Skier) -> void:
	for rider: Skier in [s, raw]:
		_approach(rider, Core._longest_rail(rider), 0.45, 0.7)
	var ticks := 0
	for i in 400:
		s.step(DT)
		raw.step(DT)
		raw._catch_weight = 0.0
		s.update_visual(1.0, DT)
		raw.update_visual(1.0, DT)
		if s.on_rail:
			ticks += 1
			if ticks == 8:
				break
	_check(ticks == 8 and s.global_position.distance_to(raw.global_position) > 0.10
			and s.pos == raw.pos and s.vel == raw.vel and s._pending_rail == raw._pending_rail,
			"Catch blend did not stay separate from the live slide")
	s._crash()
	raw._crash()
	for i in 24:
		_check(s.rag_p == raw.rag_p and s.rag_prev == raw.rag_prev, "Catch changed a crash seed")
		s.step(DT)
		raw.step(DT)
	Core._spawn(s)
	s.update_visual()
	_check(s.global_position == s.pos and s.render_focus == s.focus(), "Catch survived respawn")


func _run() -> void:
	var s := Checks.new_lab_skier(root)
	var raw := Checks.new_lab_skier(root)
	_catch(s, Core._longest_rail(s), 0.45, 0.7)
	for r in s.rails:
		if r.name == "down rail":
			_catch(s, r, 0.2, 1.0)
		if r.name == "down box":
			_catch(s, r, 0.45, 1.0)
	_crash_history(s, raw)
	s.free()
	raw.free()
	if not failed:
		print("Rail catch checks passed")
	quit(1 if failed else 0)
