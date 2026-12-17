extends SceneTree
## Godot --headless --path ski_game --script res://tests/rider_motion.gd
## The pose snapshots are body-local. Also check the world-facing arc, and
## step a real jump so the landing prediction and contact pose run together.

const Core = preload("res://tests/pose_lab_core.gd")
const Checks = preload("res://tests/pose_checks.gd")
const DT := Core.DT

var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _check_rig(s: Skier) -> void:
	var m := Checks.evaluate(s)
	_check(m.non_finite == 0 and m.clearance >= 0.0, "Non-finite or intersecting rider")
	for key in ["foot_pin", "boot_ski", "leg_chain", "arm_chain", "joint_anchor", "ortho"]:
		_check(m[key] <= Checks.GATES[key], "Lost " + key + " through transition")


func _rail(s: Skier, turn: float, early_exit: bool) -> void:
	if not Core._mount_rail(s, Core._longest_rail(s), 0.1, 5.0):
		_check(false, "Could not mount test rail")
		return
	Core._steps(s, 58)
	s.update_visual()
	var before := s.global_basis.z
	var prev := before
	var stance := s.riding_switch
	var yaw := s.yaw
	var worst := 0.0
	for i in 72:
		if early_exit and i == 12:
			s._leave_rail(true)
		s.in_lx = clampf(-4.0 * s.rail_bal - 1.2 * s.rail_bal_v, -1.0, 1.0)
		s.in_brake = 1.0 if i == 0 else 0.0
		s.in_rx = turn if i == 0 else 0.0
		s.step(DT)
		s.update_visual(1.0, DT)
		if i == 0:
			_check(s.riding_switch != stance and absf(angle_difference(yaw, s.yaw)) > 3.1
					and s._pending_rail.switchups == 1, "Tap must still change stance and score immediately")
		var facing := s.global_basis.z
		worst = maxf(worst, prev.angle_to(facing))
		prev = facing
		if i == 29:
			var half := before.signed_angle_to(facing, Vector3.UP)
			_check(absf(absf(half) - PI * 0.5) < 0.08 and half * turn <= 0.0,
					"Pivot missed the halfway pose or fought the twist stick")
		_check_rig(s)
	_check(worst < deg_to_rad(5.0), "One-tick switch-up snap")
	_check(not s.is_crashed and before.angle_to(prev) > deg_to_rad(175.0),
			"Switch-up failed to settle in the new stance")
	print("  switch-up input %.1f exit=%s peak %.2f deg/tick" % [turn, early_exit, rad_to_deg(worst)])


func _remount_and_reset(s: Skier) -> void:
	if not Core._mount_rail(s, Core._longest_rail(s), 0.1, 5.0):
		_check(false, "Could not mount test rail")
		return
	s.update_visual()
	var before := s.global_basis.z
	s._leave_rail(true)
	for i in 80:
		s.step(DT)
		if s.on_rail:
			break
	s.update_visual()
	_check(s.on_rail and before.angle_to(s.global_basis.z) < 0.05,
			"A same-stance re-lock started a false pivot")
	s.in_brake = 1.0
	Core._steps(s, 15)
	Core._spawn(s)
	s.update_visual()
	_check(s.global_basis.z.angle_to(s._ground_basis().z) < 0.01, "Pivot leaked through respawn")


func _landing(s: Skier, park: bool) -> void:
	s.terrain = Terrain.new(park)
	s.rails = s.terrain.rails
	Core._spawn(s, 10.0)
	s.controls = true
	s._do_pop(1.0)
	var contact := false
	var span := 0.0
	var height := 0.0
	var recovery := 0.0
	var last_hip := Vector3.ZERO
	for i in 360:
		s.step(DT)
		s.update_visual(1.0, DT)
		if s.is_crashed:
			_check(false, "Straight pop crashed")
			return
		var hip: Vector3 = s.joints.pelvis
		var left: Vector3 = s.joints.hand_l
		var right: Vector3 = s.joints.hand_r
		if s.airborne:
			span = left.x - right.x
			height = left.y - hip.y
		elif s.grounded and not contact:
			contact = true
			var step_m := last_hip.distance_to(hip)
			print("  landing park=%s span %.3f m, hip step %.4f m" % [park, span, step_m])
			_check(span > 1.05 and height < 0.34, "Hands did not open and lower before touchdown")
			_check(step_m < 0.023, "Knees waited for contact to set")
		recovery = left.x - right.x
		last_hip = hip
		_check_rig(s)
	_check(contact and absf(recovery - 0.9) < 0.03, "Arms did not recover to the skiing stance")


func _run() -> void:
	var s := Checks.new_lab_skier(root)
	_rail(s, 0.0, true)
	_rail(s, 1.0, false)
	_rail(s, -1.0, false)
	_remount_and_reset(s)
	_landing(s, true)
	_landing(s, false)
	s.free()
	if not failed:
		print("Rider motion checks passed")
	quit(1 if failed else 0)
