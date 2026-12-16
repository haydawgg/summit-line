extends SceneTree
## Godot --headless --path ski_game --script res://tests/speed_check.gd

const DT := preload("res://scripts/main.gd").SUBSTEP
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
		var start := s.terrain.course_point(25.0 if park else 120.0)
		for switch in [false, true]:
			# Tap for 300 ms, then either let the skis run or set a new edge.
			for steer in [0.0, -1.0, 1.0]:
				s.respawn(start, 0.0, 16.0, switch)
				s.in_lx = 0.0
				s.in_brake = 1.0
				for i in 72:
					s.step(DT)
				_check(s.skid > 0.8 and s.speed < 15.9, "Speed check did not scrub speed")
				s.in_brake = 0.0
				s.in_lx = steer
				for i in 144:
					var before := s.yaw
					s.step(DT)
					_check(absf(angle_difference(before, s.yaw)) < 0.045, "Skis snapped on release")
				_check(s.grounded and s.riding_switch == switch, "Check changed stance or lost the snow")
				var heading := atan2(s.vel.x, s.vel.z)
				if steer == 0.0:
					_check(absf(heading) < deg_to_rad(6.0) and absf(s.pos.x - start.x) < 1.0
							and s.speed > 11.0, "Neutral brake tap sent the rider across the slope")
				else:
					var turn := heading * float(steer) * (1.0 if switch else -1.0)
					_check(turn > deg_to_rad(10.0), "Release fought the next carve")

			# Holding the same button still digs the edges in to stop.
			s.respawn(start, 0.0, 16.0, switch)
			s.in_lx = 0.0
			s.in_brake = 1.0
			for i in 720:
				s.step(DT)
			var stopped := s.pos
			for i in 120:
				s.step(DT)
			_check(s.speed == 0.0 and s.pos == stopped, "Held hockey stop crept downhill")
	_test_legacy_check(s)
	s.free()
	print("Speed checks ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)


## Compare the same recorded inputs with the original 414c024 trajectory.
func _test_legacy_check(s: Skier) -> void:
	s.terrain = Terrain.new(true)
	s.legacy_brake = true
	s.respawn(s.terrain.course_point(25.0), 0.0, 16.0, false)
	var replay := Replay.new()
	for tick in 312:
		s.in_brake = 1.0 if tick < 72 else 0.0
		replay.record(tick, s)
	for tick in replay.length:
		replay.play(tick, s)
		s.step(DT)
		if tick == 95:
			_check(is_equal_approx(s.brake_s, 0.5) and absf(s.yaw - 1.36459) < 0.001,
					"Legacy replay changed during brake release")
	_check(s.pos.distance_to(Vector3(8.97361, -3.63840, 36.33654)) < 0.02
			and s.vel.distance_to(Vector3(10.01176, -0.13807, 1.53076)) < 0.02,
			"Legacy brake replay diverged from original run")
