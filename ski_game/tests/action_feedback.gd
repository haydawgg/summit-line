extends SceneTree
## godot --headless --path ski_game --script res://tests/action_feedback.gd

const Game = preload("res://scripts/main.gd")
const FRAME := 1.0 / 60.0
var game: Game = preload("res://main.tscn").instantiate()
var failed := false


class ContactSpy extends Sfx:
	var cues: Array[String] = []

	func play(cue: String, _volume := 0.0, _pitch := 1.0) -> void:
		cues.append(cue)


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
	game.hud.set_hints(true)
	game.assist = 0
	game.skier.assist = 0
	for mode in [Game.Mode.PARK, Game.Mode.RACE]:
		if game.mode != mode:
			game._switch_mode()
			while game._switching:
				await process_frame
		game._start_countdown()
		game._go()
		game._rec = null
		game.race_time = 5.0
		if mode == Game.Mode.PARK:
			_rails()
		_grabs()
		_landings()
		game._reset_run()
		game._enter_title()
		_check(not game.hud.hint_panel.visible, "Hint on title")
	game.free()
	print("Summit Line action feedback ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)


func _rails() -> void:
	var s := game.skier
	var h := game.hud
	for kind in ["rail", "box"]:
		var idx := s.rails.find_custom(func(r): return r.kind == kind)
		_check(idx >= 0, "No " + kind)
		if idx < 0:
			continue
		var r: Dictionary = s.rails[idx]
		var p: Vector3 = r.a.lerp(r.b, 0.35)
		var dir: Vector3 = (r.b - r.a).normalized()
		s.respawn(p, atan2(dir.x, dir.z), 6.0)
		s._takeoff()
		s.pos = p + Vector3.UP * 0.25
		s.vel = dir * 6.0
		s.body_basis = Basis(Vector3.UP, s.yaw)
		_check(s._try_rail() and s.on_rail, kind + " did not lock")
		game._process(FRAME)
		_check(h.rail_meter.is_visible_in_tree() and not h.hint_track.visible, "Missing signed meter")
		_check("X / B" in h.hint_detail.text, "No switch-up cue")
		var panel := h.hint_panel.get_global_rect()
		_check(panel.encloses(h.rail_meter.get_global_rect()), "Meter leaves panel")
		_check(not h.rail_meter.get_global_rect().intersects(h.hint_detail.get_global_rect()), "Meter covers text")
		_check(not panel.intersects(h.pad.get_global_rect()) and not panel.intersects(h.speed_label.get_global_rect()), "HUD overlap")
		for side in [1.0, -1.0]:
			s.rail_bal = side * 0.48
			s.rail_bal_v = 0.0
			var original := s.rail_bal
			h.update_hints(s, 5.0, true, FRAME)
			_check(h.hint_title.text.begins_with("LEAN LEFT" if side > 0 else "LEAN RIGHT"), "Wrong correction")
			_check(is_equal_approx(h.rail_meter.lean, original / Skier.RAIL_BALANCE_LIMIT), "Meter out of sync")
			_check(s.rail_bal == original, "HUD changed lean")
			s.rail_bal_v = side * -3.0
			h.update_hints(s, 5.0, true, FRAME)
			_check(not h.hint_title.text.begins_with("LEAN"), "Overcorrected returning skier")
		# Act on the cue through the same input path used by the game.
		s.rail_bal = 0.30 if kind == "rail" else -0.30
		s.rail_bal_v = 0.0
		h.update_hints(s, 5.0, true, FRAME)
		var action := "lower_left" if h.hint_title.text.begins_with("LEAN LEFT") else "lower_right"
		Input.action_press(action)
		for i in 10:
			game._process(FRAME)
		Input.action_release(action)
		_check(s.on_rail and absf(s.rail_bal) < 0.30, kind + " correction failed")
		for i in 12:
			game._process(FRAME)
		s._leave_rail(false)
		h.update_hints(s, 5.0, true, FRAME)
		_check(not h.rail_meter.is_visible_in_tree(), "Rail cue lingered in flight")


func _grabs() -> void:
	var h := game.hud
	var s := game.skier
	s.respawn(s.terrain.course_point(30.0, 0.0), 0.0, 8.0)
	s._takeoff()
	s.pos.y += 6.0
	s.com.y += 6.0
	Input.action_press("grab_r")
	for i in 6:
		game._process(FRAME)
	_check(h.hint_track.is_visible_in_tree() and "SAFETY" in h.hint_title.text, "No grab progress")
	_check(is_equal_approx(h.hint_fill.anchor_right, s.grab_t / Tricks.GRAB_MIN_HOLD), "Wrong hold fraction")
	Input.action_press("grab_l")
	game._process(FRAME)
	_check("TRUCK DRIVER" in h.hint_title.text and h.hint_fill.anchor_right < 0.1, "Changing grips should restart progress")
	for i in 16:
		game._process(FRAME)
	_check("HELD" in h.hint_title.text and h.hint_fill.anchor_right == 1.0, "Missing hold confirmation")
	h.show_pause(true)
	_check(not h.hint_panel.visible, "Hint on pause")
	h.show_pause(false)
	h.update_hints(s, 5.0, false, FRAME)
	_check(not h.hint_panel.visible, "Hint during playback")
	h.set_hints(false)
	game._process(FRAME)
	_check(not h.hint_panel.visible, "Hints off did not suppress grab")
	h.set_hints(true)
	Input.action_release("grab_l")
	Input.action_release("grab_r")
	game._process(FRAME)
	_check(not h.hint_panel.visible, "Grab cue lingered on release")


# Go through the real grade, jump_report signal and HUD, including non-kicker jumps.
func _drop(yaw: float, tilt: float, impact := 3.0, grab := false) -> void:
	var s := game.skier
	var p := s.terrain.course_point(30.0, 0.0)
	s.respawn(p, 0.0, 8.0)
	s._takeoff()
	var n := s.terrain.normal(p.x, p.z)
	var fwd := Vector3(0, 0, 1).slide(n).normalized()
	s.body_basis = Basis(n, deg_to_rad(yaw)) * Basis(n.cross(fwd), n, fwd) * Basis(Vector3.RIGHT, deg_to_rad(tilt))
	s.pos = p + Vector3.UP * 0.02
	s.vel = fwd * 8.0 - n * impact
	s.air_t = 1.0
	if grab:
		s.grab_name = "Safety"
		s.grab_t = 0.4
	s._land(p.y)
	game.hud.update_hints(s, 5.0, true, FRAME)


func _landings() -> void:
	var h := game.hud
	var original := game.sfx
	var spy := ContactSpy.new()
	game.sfx = spy
	var park := game.mode == Game.Mode.PARK
	_drop(0, 0)
	_check(spy.cues == (["clean_land", "bonus"] if park else ["land"]), "Wrong clean landing cues")
	spy.cues.clear()
	_drop(15, 0)
	_check(spy.cues == (["land", "miss"] if park else ["land"]), "Conflicting landing cues")
	_check(not park or (game.combo_n == 1 and game.combo_pts > 0), "Recovery must keep the new points")
	game.sfx = original
	spy.free()
	_check(h.hint_panel.visible and "SKETCHY" in h.hint_title.text and "15°" in h.hint_detail.text, "Missing ski angle")
	_check(not h.hint_track.visible and not h.rail_meter.visible, "Stale progress on landing")
	h.update_hints(game.skier, 8.0, true, 2.5)
	_check(not h.hint_panel.visible, "Stale landing advice")
	_drop(0, 20)
	_check("tilted" in h.hint_detail.text, "Tilt mistaken for spin")
	_drop(15, 0, 3.0, true)
	_check(game.skier.is_crashed and h.hint_panel.visible and "Grab" in h.hint_detail.text, "No held-grab explanation")
	_drop(0, 0, 17.0)
	_check(game.skier.is_crashed and "impact" in h.hint_detail.text, "Hard impact mistaken for alignment")
	game._respawn()
	_check(not h.hint_panel.visible, "Advice on respawn")
	game.skier.assist = 2
	_drop(28, 0)
	_check(game.skier.grounded and "SKETCHY" in h.hint_title.text, "Ignored easy landing assist")
	game.skier.assist = 0
	_drop(180, 0)
	_check(not h.hint_panel.visible, "Clean switch landing treated as an error")
