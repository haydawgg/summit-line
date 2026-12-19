extends SceneTree
## A tuck held into a Park landing should open the hands without a one-frame pop.
const Game = preload("res://scripts/main.gd")
const Pose = preload("res://tests/pose_checks.gd")
const LEGACY := 4
var game: Game
var failed := false
var capture_dir := ""


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _tap(code: Key) -> void:
	_key(code, true)
	_key(code, false)


func _sample(s: Skier) -> Dictionary:
	var sample := {}
	for key in s.joints:
		var p: Vector3 = s.joints[key]
		sample[key] = [p.x, p.y, p.z]
	return sample


func _hop(hz: int, rev: int, tucked: bool, back: bool, rig: String, capture := false) -> Dictionary:
	_key(KEY_SHIFT, false)
	_key(KEY_SPACE, false)
	if game.state != Game.State.TITLE:
		game._rec = null
		_tap(KEY_BACKSPACE)
	_tap(KEY_ENTER)
	if game.spawn_switch != back:
		_tap(KEY_Z)
	var s := game.skier
	s.set_rig_mode(rig)
	for i in 900:
		if game.state == Game.State.RACE:
			break
		game._tick(Game.SUBSTEP)
	_check(game.state == Game.State.RACE and s.riding_switch == back, "Park drop-in or stance was not ready")
	s.physics_revision = rev
	game._rec.header.physics = rev
	_key(KEY_SHIFT, tucked)
	_key(KEY_SPACE, true)
	var dt := 1.0 / hz
	var charge_frames := roundi(hz * 0.5)
	var trace := []
	var curves := []
	var gloves := []
	var steps := []
	var was_air := false
	var touch := -1
	for frame in 3 * hz:
		if frame == charge_frames:
			_key(KEY_SPACE, false)
		game._process(dt)
		var left: Vector3 = s.joints.hand_l
		var right: Vector3 = s.joints.hand_r
		var step := Vector2.ZERO if gloves.is_empty() else Vector2(
				left.distance_to(gloves[-1][0]), right.distance_to(gloves[-1][1]))
		gloves.append([left, right])
		steps.append(step)
		trace.append([s.state, s.pos, s.vel, s.body_basis, s.ang_mom, s.tuck_s,
				s.compression, s.riding_switch, game.score, game._run_tick])
		if capture:
			curves.append(_sample(s))
		if was_air and s.grounded and touch < 0:
			touch = frame
		if touch >= 0 and frame <= touch + roundi(hz * 0.13):
			var m := Pose.evaluate(s)
			_check(m.non_finite == 0 and m.clearance >= 0.0 and m.arm_chain < Pose.GATES.arm_chain,
					"Tuck recovery lost rig clearance or arm continuity")
		if s.is_crashed or (touch >= 0 and frame - touch >= ceili(hz * 0.25)):
			break
		was_air = s.airborne
	_key(KEY_SHIFT, false)
	_key(KEY_SPACE, false)
	_check(touch > 0 and s.grounded, "Expected a real hop and a clean touchdown")
	if touch < 1:
		return {}
	var worst: float = maxf(steps[touch].x, steps[touch].y)
	var recovery := 0.0
	for frame in range(touch, mini(touch + ceili(hz * 0.14), steps.size())):
		recovery = maxf(recovery, maxf(steps[frame].x, steps[frame].y))
	if capture and capture_dir != "":
		var pack := []
		for index in range(touch - 6, touch + 9):
			pack.append({"frame": index - touch, "ms": 1000.0 * (index - touch) / hz,
					"glove_step_cm": [steps[index].x * 100.0, steps[index].y * 100.0], "joints": curves[index]})
		var f := FileAccess.open(capture_dir.path_join("ground-tucked-%d.json" % rev), FileAccess.WRITE)
		_check(f != null, "Could not write the requested comparison")
		if f != null:
			f.store_string(JSON.stringify(pack))
	return {"touch": touch, "step": worst, "recovery": recovery, "trace": trace, "gloves": gloves}


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			capture_dir = arg.trim_prefix("--capture-dir=")
	var original := ProjectSettings.globalize_path("user://")
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name",
			"Summit Line tuck recovery %d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var dir := ProjectSettings.globalize_path("user://")
	if dir == original or DirAccess.make_dir_recursive_absolute(dir) != OK:
		push_error("Could not isolate the tuck recovery test profile")
		quit(1)
		return
	game = preload("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	await process_frame
	for hz in [30, 60, 120, 240]:
		for back in [false, true]:
			var rig := "skeletal" if back else "segmented"
			var capture: bool = hz == 60 and not back and capture_dir != ""
			var old := _hop(hz, LEGACY, true, back, rig, capture)
			var new := _hop(hz, Skier.PHYSICS_REVISION, true, back, rig, capture)
			if old.is_empty() or new.is_empty():
				continue
			print("  %d Hz, switch=%s: contact %.1f -> %.1f cm, recovery %.1f cm" %
					[hz, back, 100.0 * old.step, 100.0 * new.step, 100.0 * new.recovery])
			_check(old.trace == new.trace and old.touch == new.touch, "Tuck presentation changed the run")
			_check(old.step > 0.10 and new.step < 0.07 and new.recovery < 5.9 / hz,
					"Landing still pops the hands or just delays the snap")
			_check(old.gloves[old.touch - 1] == new.gloves[new.touch - 1]
					and old.gloves[-1] == new.gloves[-1], "Tuck carry leaked past the landing blend")
	var regular := _hop(60, LEGACY, false, false, "segmented")
	var current := _hop(60, Skier.PHYSICS_REVISION, false, false, "segmented")
	if not regular.is_empty() and not current.is_empty():
		_check(regular.trace == current.trace and regular.gloves == current.gloves,
				"The no-tuck control changed")
	game._rec = null
	game.free()
	DirAccess.remove_absolute(dir)
	print("Tucked touchdowns ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
