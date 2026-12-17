extends SceneTree
## Godot --headless --path ski_game --script res://tests/landing_line.gd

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
		for switch in [false, true]:
			for side in [-1.0, 1.0]:
				_test_exit(s, switch, side)
	s.free()
	print("Landing line ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)


## Touch down diagonally on the first Park or Race landing. Approach and
## skis are aligned unless deliberately testing an under-rotated exit.
func _drop(s: Skier, switch: bool, side: float, tucked := false, twist := 0.0) -> void:
	var park := s.terrain.park
	var p := s.terrain.course_point(99.0 if park else 500.0)
	s.respawn(p, deg_to_rad(32.0 * side), 16.0 if park else 27.0, switch)
	s._takeoff()
	s.body_basis = Basis(s.ground_n, deg_to_rad(twist)) * s.body_basis
	s.vel -= s.ground_n * 4.0
	s.air_t = 0.65
	s.tuck_s = 1.0 if tucked else 0.0
	s._land(p.y)
	_check(s.grounded and s.riding_switch == switch, "Touchdown changed stance or lost the snow")


func _test_exit(s: Skier, switch: bool, side: float) -> void:
	s.physics_revision = 3
	_drop(s, switch, side)
	var travel := s.vel
	_check(s._ground_basis().z.angle_to(s.body_basis.z) > deg_to_rad(4.0),
			"Revision 3 lost its original touchdown projection")
	s.physics_revision = Skier.PHYSICS_REVISION
	_drop(s, switch, side)
	_check(s.vel == travel and s._stagger == 0.0, "Clean landing changed impact loss or control")
	_check(s._ground_basis().z.angle_to(s.body_basis.z) < 0.0001, "Skis turned on touchdown")

	var start := s.pos
	var across := Vector3(travel.z, 0.0, -travel.x).normalized()
	s.step(DT)
	var coast := s.vel
	for i in 95:  # 400 ms total with neutral controls.
		s.step(DT)
	_check(s.grounded and absf((s.pos - start).dot(across)) < 0.15,
			"Clean touchdown pulled the skier off the approach line")

	_drop(s, switch, side, true)
	s.step(DT)  # Let go of tuck immediately to pump out.
	_check(s.vel.length() > coast.length() + 0.3 and s.vel.angle_to(coast) < deg_to_rad(0.05),
			"Pump did not add speed along the travel line")

	_drop(s, switch, side, false, 15.0)
	_check(s._stagger > 0.2 and s._ground_basis().z.angle_to(s.body_basis.z) < 0.0001,
			"Sketchy landing was auto-aligned or forgiven")
