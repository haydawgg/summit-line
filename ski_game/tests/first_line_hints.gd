extends SceneTree
## godot --headless --path ski_game --script res://tests/first_line_hints.gd
## Real Park terrain and 240 Hz contacts. No injected mounts or landing grades.

const DT := preload("res://scripts/main.gd").SUBSTEP
var s := Skier.new()
var h := Hud.new()
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		push_error(what)
		failed = true


func _frame(live := true) -> void:
	h.update_hints(s, 10.0, live, 4 * DT)


func _run() -> void:
	root.size = Vector2i(1600, 900)
	root.add_child(s)
	root.add_child(h)
	s.terrain = Terrain.new(true)
	s.rails = s.terrain.rails
	s.controls = true
	h.show_title(false, true)
	h.set_hints(true)
	await process_frame
	_aim()
	_check(_box(10.0, false), "Slow ride-on missed")
	_check(not _box(18.0, false), "Fast coast no longer clears the box; recheck the speed cue")
	_check(_box(18.0, true), "Early speed check no longer makes the box")
	_grip(6.0, false)
	_grip(14.0, true)
	s.free()
	h.free()
	print("First line hints ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)


func _aim() -> void:
	s.respawn(s.terrain.course_point(140.0), 0.0, 10.0)
	_frame()
	_check(not h.hint_panel.visible, "Box cue leaked into regular Park")
	h.line_practice = true
	_frame()
	var dot := h.box_aim
	_check(dot.is_visible_in_tree() and dot.miss < 0.0, "Dot should start left of the target")
	_check(not dot.get_global_rect().intersects(h.hint_detail.get_global_rect()), "Aim overlaps text")
	_check(h.hint_panel.get_global_rect().encloses(dot.get_global_rect()), "Aim outside card")
	s.vel.x = -6.0
	_frame()
	_check(dot.miss > 0.0, "Ignored lateral travel across the box")
	s.respawn(s.terrain.course_point(150.0, -11.0), 0.0, 10.0)
	s.vel.x = 0.01
	_frame()
	_check(dot.visible and absf(dot.miss) < dot.half_width, "Near-zero lateral speed lost the deck")
	s.skid = 0.8
	_frame()
	_check(not dot.visible, "Projected a sliding track")
	s.respawn(s.terrain.course_point(140.0, 11.0), 0.0, 10.0)
	_frame()
	_check(not h.hint_panel.visible, "Opposite rail got a box cue")
	s.respawn(s.terrain.course_point(162.0), 0.0, 10.0)
	_frame()
	_check(not h.hint_panel.visible, "Late cut prompted after bypass")
	s.respawn(s.terrain.course_point(140.0), 0.0, 10.0)
	_frame(false)
	_check(not h.hint_panel.visible, "Cue visible during replay")
	h.set_hints(false)
	_frame()
	_check(not h.hint_panel.visible, "Cue visible with hints off")
	h.set_hints(true)


func _box(speed: float, brake: bool) -> bool:
	var box := s.rails[0]
	var dir: Vector3 = box.b - box.a
	dir.y = 0.0
	dir = dir.normalized()
	var p: Vector3 = box.a - dir * 24.0
	s.respawn(s.terrain.point(p.x, p.z), atan2(dir.x, dir.z), speed)
	_frame()
	_check(("CHECK SPEED" in h.hint_title.text) == (speed > 15.0), "Wrong approach advice")
	for tick in 4 * 240:
		s.in_brake = 1.0 if brake and tick < 72 else 0.0
		s.step(DT)
		if tick % 4 == 0:
			_frame()
		if s.on_rail:
			_frame()
			_check(h.rail_meter.is_visible_in_tree() and not h.box_aim.visible, "Aim covered lean")
			_check("switch up" not in h.hint_detail.text, "Taught a switch-up on first contact")
			return true
		if s.is_crashed or s.pos.z > box.b.z:
			break
	return false


func _grip(speed: float, pop: bool) -> void:
	s.respawn(s.terrain.course_point(225.0), atan2(s.terrain.center_slope(225.0), 1.0), speed)
	var prompted := false
	var released := false
	for i in 480:
		for step in 4:
			s.step(DT)
		_frame()
		if h.hint_panel.visible:
			var title := h.hint_title.text
			if pop and title.begins_with("HOLD"):
				s.in_pop = 1.0
			if title.begins_with("RELEASE"):
				s.in_pop = 0.0
			if "HOLD Q" in title:
				_check(not released, "Repeated a completed grab")
				s.in_grab_l = true
				prompted = true
			if "HELD" in title:
				s.in_grab_l = false
				released = true
		if s.is_crashed or (s.grounded and s.pos.z > 250.0):
			break
	_check(s.grounded and prompted == pop and released == pop, "Wrong grip window on M")
	if pop:
		_check(s.grabs.size() == 1 and s.grabs[0][0] == "Safety", "Prompt did not earn Safety")
