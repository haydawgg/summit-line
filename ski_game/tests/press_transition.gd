extends SceneTree
## Normal Park controls: charge a hop while pressing a tip/tail, then
## release Pop. The balance pose must survive takeoff and not snap back
## on contact if the skier let go of the press in the air.

const Game = preload("res://scripts/main.gd")
const Checks = preload("res://tests/pose_checks.gd")
const TRACE_WINDOW := 0.20

class Session extends Game:
	func _load_best() -> void: pass
	func _save_config() -> void: pass
	func _checkpoint_progress() -> void: pass
	func _begin_recording() -> void:
		_run_tick = 0

var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		push_error(what)
		failed = true


func _ride(g: Game, hz: int, axis: int, release_when: int, early_grab := false) -> void:
	var action := "lower_fwd" if axis > 0 else "lower_back"
	var label := "%d Hz %s / %s" % [hz, "nose" if axis > 0 else ("tail" if axis < 0 else "neutral"),
			"grab" if early_grab else ["release at lift", "release in air", "held"][release_when]]
	g._reset_run()
	g.spawn_i = 1
	g._start_countdown()
	g._go()
	var s := g.skier
	if axis != 0:
		Input.action_press(action)
	var previous_l := Vector3.ZERO
	var previous_r := Vector3.ZERO
	var first_lift := -1
	var first_land := -1
	var lift_step := 0.0
	var land_step := 0.0
	var peak_air_step := 0.0
	var pitch_on_contact := 0.0
	var linked := false
	var valid_rig := true
	var regular_flight := true
	for frame in 3 * hz:
		if frame == roundi(0.25 * hz):
			Input.action_press("pop")
		elif frame == roundi(0.70 * hz):
			Input.action_release("pop")
			if axis != 0 and release_when == 0:
				Input.action_release(action)
			if early_grab:
				Input.action_press("grab_r")
		elif early_grab and s.airborne and s.air_t > 0.36:
			Input.action_release("grab_r")
		if axis != 0 and release_when == 1 and first_lift >= 0 and s.air_t >= 0.14:
			Input.action_release(action)
		g._process(1.0 / hz)
		var left: Vector3 = s.joints.hand_l
		var right: Vector3 = s.joints.hand_r
		var step := maxf(previous_l.distance_to(left), previous_r.distance_to(right))
		if s.airborne:
			if first_lift < 0:
				first_lift = frame
				lift_step = step
				regular_flight = regular_flight and s._jump.get("source") == "ground" \
						and absf(s.butter - axis) < 0.04
			if s.air_t <= TRACE_WINDOW:
				peak_air_step = maxf(peak_air_step, step)
			if early_grab and s.air_t <= 0.205 and s._grab_weight >= 0.98:
				linked = linked or (s.grab_name == ("Tip" if axis > 0 else "Tail")
						and Checks._grab_reach_error(s) < 0.04)
			var rig := Checks.evaluate(s)
			valid_rig = valid_rig and rig.arm_chain < Checks.GATES.arm_chain \
					and rig.leg_chain < Checks.GATES.leg_chain and rig.non_finite == 0
		elif first_lift >= 0 and s.grounded:
			if first_land < 0:
				first_land = frame
				land_step = step
				pitch_on_contact = absf(s.pivot.rotation.x)
			if frame - first_land >= roundi(TRACE_WINDOW * hz):
				break
		elif s.is_crashed:
			regular_flight = false
			break
		previous_l = left
		previous_r = right
	Input.action_release("pop")
	Input.action_release(action)
	Input.action_release("grab_r")
	var dt := ceilf(1.0 / (Game.SUBSTEP * hz) - 0.000001) * Game.SUBSTEP
	_check(first_lift >= 0 and first_land > first_lift and regular_flight
			and not g.jump_log.is_empty() and g.jump_log.back().result == "clean",
			label + ": expected one clean ground pop carrying the original physics press")
	_check(valid_rig, label + ": non-finite pose or broken chain")
	if early_grab:
		_check(linked, label + ": press carry delayed the requested ski contact")
	elif axis != 0:
		_check(lift_step < 7.0 * dt and peak_air_step < 18.0 * dt,
				label + ": hands jump out of the press")
		_check(land_step < 6.0 * dt and pitch_on_contact < 0.065,
				label + ": stale press snaps back at touchdown")
		var pitch := absf(s.pivot.rotation.x)
		_check(pitch > 0.21 if release_when == 2 else pitch < 0.025,
				label + ": contact did not honor the current press input")
	else:
		_check(pitch_on_contact < 0.001, label + ": ordinary hop acquired a press pose")
	print("  %s: lift %.1f cm, first 200ms peak %.1f cm, contact %.1f cm" % [
			label, lift_step * 100.0, peak_air_step * 100.0, land_step * 100.0])


func _run() -> void:
	var normal_dir := ProjectSettings.globalize_path("user://")
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name",
			"Summit Line press test %d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	if ProjectSettings.globalize_path("user://") == normal_dir:
		push_error("Could not isolate the press test from the player's profile")
		quit(1)
		return
	root.size = Vector2i(1600, 900)
	var g := Session.new()
	root.add_child(g)
	g.set_process(false)
	for hz in [30, 60, 144, 240]:
		_ride(g, hz, 0, 0)
		for axis in [1, -1]:
			for release_when in [0, 1, 2]:
				_ride(g, hz, axis, release_when)
			if hz in [60, 240]:
				_ride(g, hz, axis, 2, true)
	g.free()
	print("Press transition ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
