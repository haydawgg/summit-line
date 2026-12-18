extends SceneTree
## Numeric pose-quality checks for the skier rig.
##
## Run standalone:
##   Godot --headless --path ski_game --script res://tests/pose_checks.gd -- [--golden=path]
##
## Also imported by tests/regression.gd, which calls run_suite(). The suite is
## deterministic (fixed 240 Hz pose clock) and checks:
##   - foot/ski pin through knee and ankle chain
##   - limb lengths, anchors and joint angle / arm-extension ranges
##   - self-intersection clearance between head, hands, knees and shins
##   - orthonormal bone bases and finite values
##   - grab hand to binding contact error and silhouette differentiation
##   - frame-to-frame pose discontinuity across real transitions
##   - skin weight sanity and renderer toggling
##   - ragdoll rig-pose integrity and joint sync
##   - per-frame pose CPU cost
##   - determinism and the checked-in golden pose snapshot

const Core = preload("res://tests/pose_lab_core.gd")
const DT := Core.DT
const GOLDEN_PATH := "res://tests/golden/pose_golden.json"

const BONE_NAMES := [
	"pelvis", "spine_01", "spine_02", "chest", "neck", "head",
	"clavicle_l", "upperarm_l", "forearm_l", "clavicle_r", "upperarm_r", "forearm_r",
	"thigh_l", "shin_l", "thigh_r", "shin_r",
]
const JOINT_NAMES := [
	"head", "chest", "pelvis", "sh_l", "sh_r", "el_l", "el_r", "hand_l", "hand_r",
	"hip_l", "hip_r", "knee_l", "knee_r", "ankle_l", "ankle_r",
	"toe_l", "toe_r", "tip_l", "tip_r", "tail_l", "tail_r", "pole_l", "pole_r",
]
const THIGH := 0.46
const SHIN := 0.46
const UPPER_ARM := 0.30
const FOREARM := 0.28
const SPINE_LEN := 0.50

const GATES := {
	"foot_pin": 0.0005,
	"boot_ski": 0.0005,
	"leg_chain": 0.0005,
	"arm_chain": 0.0005,
	"joint_anchor": 0.0005,
	"spine_chord": 0.008,
	"spine_bone": 0.014,
	"ortho": 0.002,
	"reach": 0.002,
	"grab": 0.03,
	"knee_max_deg": 142.0,
	"elbow_max_deg": 125.0,
}
const STEP_MAX_M := 0.09
const ANGLE_MAX_DEG := 38.0
const FRAME_COST_MAX_US := 2500.0
const GOLDEN_TOL := 0.002
# Minimum clearance for the approximate collision spheres (negative = overlap).
const CLEARANCE_MIN := 0.0
# Hands must stay at least this fraction of full arm span from the shoulder.
const ARM_EXT_MIN := 0.48
# Every pair of grab poses must differ by at least this much across leg/ski
# joints so grabs read as distinct silhouettes instead of a shared body fold.
const GRAB_DIFF_MIN := 0.15
const GRAB_NAMES := [
	"grab_safety", "grab_mute", "grab_tip", "grab_japan",
	"grab_tail", "grab_blunt", "grab_truck",
]
const GRAB_CORE_JOINTS := [
	"hip_l", "hip_r", "knee_l", "knee_r", "ankle_l", "ankle_r",
	"toe_l", "toe_r", "tip_l", "tail_l", "tip_r", "tail_r",
]
const RAGDOLL_CHAIN_MAX := 0.05


func _initialize() -> void:
	_cli.call_deferred()


func _cli() -> void:
	var golden := GOLDEN_PATH
	var verbose := false
	var no_golden := false
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		var value := kv[1] if kv.size() > 1 else ""
		match kv[0]:
			"golden":
				if value == "none":
					no_golden = true
				else:
					golden = value
			"verbose":
				verbose = value != "0"
	var skier := new_lab_skier(root)
	var res := run_suite(skier, {"verbose": verbose, "golden": "" if no_golden else golden})
	for f in res.failures:
		print("  FAIL: ", f)
	var m: Dictionary = res.metrics
	print("  scenarios=%d pose_us=%.1f golden_diff=%.5f" % [
		int(m.get("scenario_count", 0)), float(m.get("pose_us", 0.0)), float(m.get("golden_diff", -1.0))])
	print("Pose checks ", "FAILED" if not res.failures.is_empty() else "passed")
	quit(0 if res.failures.is_empty() else 1)


static func new_lab_skier(parent: Node) -> Skier:
	var terrain := Terrain.new(true)
	var s := Skier.new()
	s.terrain = terrain
	s.rails = terrain.rails
	parent.add_child(s)
	return s


static func _ortho_err(b: Basis) -> float:
	var e := 0.0
	e = maxf(e, absf(b.x.length() - 1.0))
	e = maxf(e, absf(b.y.length() - 1.0))
	e = maxf(e, absf(b.z.length() - 1.0))
	e = maxf(e, absf(b.x.dot(b.y)))
	e = maxf(e, absf(b.y.dot(b.z)))
	e = maxf(e, absf(b.z.dot(b.x)))
	return e


static func _finite_xf(xf: Transform3D) -> bool:
	var b := xf.basis
	var o := xf.origin
	for v: Vector3 in [o, b.x, b.y, b.z]:
		if not (is_finite(v.x) and is_finite(v.y) and is_finite(v.z)):
			return false
	return true


static func _point_seg_dist(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 1e-12:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


static func _grab_reach_error(s: Skier) -> float:
	if s._grab_weight <= 0.98 or s._pose_grab == "":
		return 0.0
	var grip: String = s._pose_grab
	if grip == "Truck Driver":
		var e_l: float = (s.joints["hand_l"] as Vector3).distance_to(
			(s.ski_l.transform as Transform3D) * Vector3(0, 0.07, 0.58))
		var e_r: float = (s.joints["hand_r"] as Vector3).distance_to(
			(s.ski_r.transform as Transform3D) * Vector3(0, 0.07, 0.58))
		return maxf(e_l, e_r)
	var cross := grip in ["Mute", "Japan", "Blunt"]
	var held: Transform3D = s.ski_r.transform if ((s._pose_side > 0) != cross) else s.ski_l.transform
	var reach := 0.23
	match grip:
		"Tip":
			reach = 0.5
		"Japan":
			reach = 0.35
		"Tail", "Blunt":
			reach = -0.43
	var target: Vector3 = held * Vector3(0, 0.07, reach)
	var hand: Vector3 = s.joints["hand_r"] if s._pose_side > 0 else s.joints["hand_l"]
	return hand.distance_to(target)


## Metrics for the current posed skier. All values are non-negative error
## magnitudes (or degrees for joint angles) so callers can gate and report.
static func evaluate(s: Skier) -> Dictionary:
	var rp: Dictionary = s.rig_pose
	var j: Dictionary = s.joints
	var m := {}
	m["missing_bones"] = 0
	for b in BONE_NAMES:
		if not rp.has(b):
			m["missing_bones"] = int(m["missing_bones"]) + 1
	m["missing_joints"] = 0
	for k in JOINT_NAMES:
		if not j.has(k):
			m["missing_joints"] = int(m["missing_joints"]) + 1
	m["non_finite"] = 0
	for k in j:
		var v: Vector3 = j[k]
		if not (is_finite(v.x) and is_finite(v.y) and is_finite(v.z)):
			m["non_finite"] = int(m["non_finite"]) + 1
	for b in rp:
		if not _finite_xf(rp[b] as Transform3D):
			m["non_finite"] = int(m["non_finite"]) + 1
	if int(m["missing_bones"]) > 0 or int(m["missing_joints"]) > 0:
		return m
	var ortho := 0.0
	for b in BONE_NAMES:
		ortho = maxf(ortho, _ortho_err((rp[b] as Transform3D).basis))
	m["ortho"] = ortho
	var pelvis: Transform3D = rp["pelvis"]
	var chest: Transform3D = rp["chest"]
	var sp1: Transform3D = rp["spine_01"]
	var sp2: Transform3D = rp["spine_02"]
	m["spine_chord"] = pelvis.origin.distance_to(chest.origin) - SPINE_LEN
	var seg := SPINE_LEN / 3.0
	var bow := maxf(
		absf(pelvis.origin.distance_to(sp1.origin) - seg),
		maxf(absf(sp1.origin.distance_to(sp2.origin) - seg),
			absf(sp2.origin.distance_to(chest.origin) - seg)))
	m["spine_bone"] = bow
	var anchor := 0.0
	anchor = maxf(anchor, pelvis.origin.distance_to(j["pelvis"]))
	anchor = maxf(anchor, chest.origin.distance_to(j["chest"]))
	var foot_pin := 0.0
	var boot_ski := 0.0
	var leg_chain := 0.0
	var arm_chain := 0.0
	var leg_sides := [["l", s.ski_l.transform, s.boot_l.transform], ["r", s.ski_r.transform, s.boot_r.transform]]
	for e in leg_sides:
		var suf: String = e[0]
		var ski_xf: Transform3D = e[1]
		var boot_xf: Transform3D = e[2]
		var pin: Vector3 = ski_xf * Vector3(0.0, 0.2, -0.02)
		foot_pin = maxf(foot_pin, pin.distance_to(j["ankle_" + suf]))
		# Boots and skis must share one rigid transform.
		boot_ski = maxf(boot_ski, boot_xf.origin.distance_to(ski_xf.origin))
		boot_ski = maxf(boot_ski, (boot_xf.basis.x - ski_xf.basis.x).length())
		boot_ski = maxf(boot_ski, (boot_xf.basis.y - ski_xf.basis.y).length())
		boot_ski = maxf(boot_ski, (boot_xf.basis.z - ski_xf.basis.z).length())
		var thigh: Transform3D = rp["thigh_" + suf]
		var shin: Transform3D = rp["shin_" + suf]
		anchor = maxf(anchor, thigh.origin.distance_to(j["hip_" + suf]))
		anchor = maxf(anchor, shin.origin.distance_to(j["knee_" + suf]))
		leg_chain = maxf(leg_chain, (thigh.origin + thigh.basis.y * THIGH).distance_to(shin.origin))
		leg_chain = maxf(leg_chain, (shin.origin + shin.basis.y * SHIN).distance_to(pin))
		leg_chain = maxf(leg_chain, (thigh.origin + thigh.basis.y * THIGH).distance_to(j["knee_" + suf]))
		leg_chain = maxf(leg_chain, (shin.origin + shin.basis.y * SHIN).distance_to(j["ankle_" + suf]))
		var ua: Transform3D = rp["upperarm_" + suf]
		var fa: Transform3D = rp["forearm_" + suf]
		anchor = maxf(anchor, ua.origin.distance_to(j["sh_" + suf]))
		anchor = maxf(anchor, fa.origin.distance_to(j["el_" + suf]))
		arm_chain = maxf(arm_chain, (ua.origin + ua.basis.y * UPPER_ARM).distance_to(fa.origin))
		arm_chain = maxf(arm_chain, (fa.origin + fa.basis.y * FOREARM).distance_to(j["hand_" + suf]))
		arm_chain = maxf(arm_chain, (ua.origin + ua.basis.y * UPPER_ARM).distance_to(j["el_" + suf]))
		arm_chain = maxf(arm_chain, (fa.origin + fa.basis.y * FOREARM).distance_to(j["hand_" + suf]))
	m["foot_pin"] = foot_pin
	m["boot_ski"] = boot_ski
	m["leg_chain"] = leg_chain
	m["arm_chain"] = arm_chain
	m["joint_anchor"] = anchor
	var knee_max := 0.0
	var elbow_max := 0.0
	var reach := 0.0
	var arm_ext := 1.0
	for suf in ["l", "r"]:
		var thigh: Transform3D = rp["thigh_" + suf]
		var shin: Transform3D = rp["shin_" + suf]
		var ua: Transform3D = rp["upperarm_" + suf]
		var fa: Transform3D = rp["forearm_" + suf]
		var knee := rad_to_deg(acos(clampf(thigh.basis.y.dot(shin.basis.y), -1.0, 1.0)))
		var elbow := rad_to_deg(acos(clampf(ua.basis.y.dot(fa.basis.y), -1.0, 1.0)))
		knee_max = maxf(knee_max, knee)
		elbow_max = maxf(elbow_max, elbow)
		var arm_len: float = ua.origin.distance_to(j["hand_" + suf])
		# Overshoot past full arm span; 0 while the hand stays inside reach.
		reach = maxf(reach, arm_len - (UPPER_ARM + FOREARM))
		arm_ext = minf(arm_ext, arm_len / (UPPER_ARM + FOREARM))
	m["knee_max_deg"] = knee_max
	m["elbow_max_deg"] = elbow_max
	m["reach"] = reach
	m["arm_ext_min"] = arm_ext
	m["grab"] = _grab_reach_error(s)
	# Self-intersection clearance of the major colliding shapes: helmet (0.135),
	# hand (0.055), knee (0.085) and shin (0.070) radii, plus a hand on its shin.
	var clearance := 1e9
	var head_j: Vector3 = j["head"]
	for suf in ["l", "r"]:
		clearance = minf(clearance, head_j.distance_to(j["knee_" + suf]) - (0.135 + 0.085))
		clearance = minf(clearance, head_j.distance_to(j["hand_" + suf]) - (0.135 + 0.055))
	for h in ["l", "r"]:
		var hand: Vector3 = j["hand_" + h]
		for suf in ["l", "r"]:
			clearance = minf(clearance, hand.distance_to(j["knee_" + suf]) - (0.055 + 0.085))
			clearance = minf(clearance, _point_seg_dist(hand, j["knee_" + suf], j["ankle_" + suf]) - (0.055 + 0.070))
	m["clearance"] = clearance
	return m


static func _points(s: Skier) -> Array:
	var pts := []
	for k in JOINT_NAMES:
		pts.append(s.joints.get(k, Vector3.ZERO) as Vector3)
	for b in BONE_NAMES:
		pts.append((s.rig_pose.get(b, Transform3D.IDENTITY) as Transform3D).origin)
	return pts


static func _basis_list(s: Skier) -> Array:
	var out := []
	for b in BONE_NAMES:
		out.append((s.rig_pose.get(b, Transform3D.IDENTITY) as Transform3D).basis.orthonormalized())
	return out


static func _frame_delta(prev_p: Array, next_p: Array, prev_b: Array, next_b: Array, info: Dictionary) -> Vector2:
	var step := 0.0
	for i in mini(prev_p.size(), next_p.size()):
		var d: float = (prev_p[i] as Vector3).distance_to(next_p[i])
		if d > step:
			step = d
			info["step_name"] = JOINT_NAMES[i % JOINT_NAMES.size()] if i < JOINT_NAMES.size() else BONE_NAMES[(i - JOINT_NAMES.size()) % BONE_NAMES.size()]
	var ang := 0.0
	for i in mini(prev_b.size(), next_b.size()):
		var qa := Quaternion((prev_b[i] as Basis).orthonormalized()).normalized()
		var qb := Quaternion((next_b[i] as Basis).orthonormalized()).normalized()
		var a := rad_to_deg(qa.angle_to(qb))
		if a > ang:
			ang = a
			info["angle_name"] = BONE_NAMES[i % BONE_NAMES.size()]
	return Vector2(step, ang)


## Walk a sequence of (advance_pose, update_visual) or (step, update_visual)
## frames and return the worst joint displacement and bone rotation per frame.
## Verbose context (which joint/bone and frame) is stored in `last_trace`.
static var last_trace := {}


static func _track(s: Skier, frames: int, full_step := false) -> Vector2:
	var prev_p := _points(s)
	var prev_b := _basis_list(s)
	var worst := Vector2.ZERO
	var trace := {}
	for i in frames:
		if full_step:
			s.step(DT)
		else:
			s._advance_pose(DT)
		s.update_visual(1.0, DT)
		var next_p := _points(s)
		var next_b := _basis_list(s)
		var info := {}
		var dv := _frame_delta(prev_p, next_p, prev_b, next_b, info)
		if dv.x > worst.x:
			trace["step_frame"] = i
			trace["step_name"] = info.get("step_name", "")
		if dv.y > worst.y:
			trace["angle_frame"] = i
			trace["angle_name"] = info.get("angle_name", "")
		worst = Vector2(maxf(worst.x, dv.x), maxf(worst.y, dv.y))
		prev_p = next_p
		prev_b = next_b
	last_trace = trace
	return worst


## Transitions that must not pop: pop release into takeoff extension, landing
## compression, grab entry and release, a real grounded rail approach and
## mount, rail switch-up/exit, and finish celebration entry/exit. Values are
## the worst per-frame joint displacement (m at 240 Hz) and bone rotation.
static var last_traces := {}


static func _tracked(out: Dictionary, key: String, s: Skier, frames: int, full_step := false) -> void:
	out[key] = _track(s, frames, full_step)
	last_traces[key] = last_trace


## Grounded approach along the longest rail and onto it, tracking every frame
## across the mount. Unlike a respawn-level mount this exercises the real
## in-game hand-off from approach anticipation to rail balance.
static func _track_rail_mount(s: Skier) -> Vector2:
	var r: Dictionary = Core._longest_rail(s)
	if r.is_empty():
		last_trace = {}
		return Vector2(9.0, 180.0)
	var a: Vector3 = r.a
	var b: Vector3 = r.b
	var dir := (b - a).normalized()
	var flat := Vector3(dir.x, 0.0, dir.z).normalized()
	var rail_yaw := atan2(flat.x, flat.z)
	var pre := a - flat * 2.5
	Core._clear(s)
	s.controls = true
	s.respawn(s.terrain.point(pre.x, pre.z), rail_yaw, 7.0)
	s.update_visual(1.0, DT)
	var prev_p := _points(s)
	var prev_b := _basis_list(s)
	var worst := Vector2.ZERO
	var trace := {}
	var mounted := false
	var post := 0
	for i in 300:
		s.step(DT)
		s.update_visual(1.0, DT)
		var next_p := _points(s)
		var next_b := _basis_list(s)
		var info := {}
		var dv := _frame_delta(prev_p, next_p, prev_b, next_b, info)
		if s.on_rail:
			mounted = true
			if dv.x > worst.x:
				trace["step_frame"] = post
				trace["step_name"] = info.get("step_name", "")
			if dv.y > worst.y:
				trace["angle_frame"] = post
				trace["angle_name"] = info.get("angle_name", "")
			worst = Vector2(maxf(worst.x, dv.x), maxf(worst.y, dv.y))
			post += 1
			if post >= 60:
				break
		prev_p = next_p
		prev_b = next_b
	last_trace = trace
	return worst if mounted else Vector2(9.0, 180.0)


## Finish celebration entered the way gameplay does: braking from speed on the
## snow with auto_brake on, through the overhead swing and first pumps.
static func _track_cheer_entry(s: Skier) -> Vector2:
	Core._spawn(s, 8.0)
	s.controls = false
	s.auto_brake = true
	s.update_visual(1.0, DT)
	var prev_p := _points(s)
	var prev_b := _basis_list(s)
	var worst := Vector2.ZERO
	var trace := {}
	for i in 520:
		s.step(DT)
		s.update_visual(1.0, DT)
		var next_p := _points(s)
		var next_b := _basis_list(s)
		var info := {}
		var dv := _frame_delta(prev_p, next_p, prev_b, next_b, info)
		if dv.x > worst.x:
			trace["step_frame"] = i
			trace["step_name"] = info.get("step_name", "")
		if dv.y > worst.y:
			trace["angle_frame"] = i
			trace["angle_name"] = info.get("angle_name", "")
		worst = Vector2(maxf(worst.x, dv.x), maxf(worst.y, dv.y))
		prev_p = next_p
		prev_b = next_b
	last_trace = trace
	return worst


static func transition_checks(s: Skier) -> Dictionary:
	var out := {}
	last_traces = {}
	# Pop release: coil on snow then let go into the air extension.
	Core._spawn(s, 10.0)
	s.controls = true
	s.in_pop = 1.0
	for i in 110:
		s.step(DT)
	s.update_visual(1.0, DT)
	s.in_pop = 0.0
	_tracked(out, "pop_release", s, 70, true)
	# Landing compression applied in one frame like _to_ground().
	Core._spawn(s, 12.0)
	s.controls = true
	for i in 20:
		s.step(DT)
	s.update_visual(1.0, DT)
	s.compression = 1.0
	_tracked(out, "landing", s, 70, false)
	# Grab entry from neutral flight, then release.
	Core._spawn(s, 10.0)
	s._takeoff()
	for i in 40:
		s._advance_pose(DT)
	s.update_visual(1.0, DT)
	s.grab_name = "Mute"
	s.grab_side = 1
	_tracked(out, "grab_entry", s, 100, false)
	s.grab_name = ""
	_tracked(out, "grab_release", s, 70, false)
	# Real grounded approach onto the rail, then switch-up and exit.
	out["rail_mount"] = _track_rail_mount(s)
	last_traces["rail_mount"] = last_trace
	if float((out["rail_mount"] as Vector2).x) < 9.0 and s.on_rail:
		s._rail_switchup()
		_tracked(out, "rail_switchup", s, 100, false)
		s._leave_rail(false)
		_tracked(out, "rail_leave", s, 100, false)
	else:
		out["rail_switchup"] = Vector2(9.0, 180.0)
		out["rail_leave"] = Vector2(9.0, 180.0)
	# Finish celebration: real braking entry, cancel fade, and rest entry.
	out["cheer_entry"] = _track_cheer_entry(s)
	last_traces["cheer_entry"] = last_trace
	s.auto_brake = false
	s.update_visual(1.0, DT)
	_tracked(out, "cheer_exit", s, 120, false)
	Core._spawn(s, 0.0)
	for i in 60:
		s._advance_pose(DT)
	s.update_visual(1.0, DT)
	s.auto_brake = true
	_tracked(out, "cheer_rest", s, 200, false)
	return out


## The golden poses show one hand per grab. Catch a wrong-ski tweak on
## either side, including cross-body grabs, and follow it back to neutral.
static func _check_single_grabs(s: Skier, failures: Array[String], verbose: bool) -> void:
	for g in Core.GRABS:
		var grip: String = g[0]
		var side: int = g[1]
		if side == 0:
			continue
		var label := "%s %s" % [grip, "right" if side > 0 else "left"]
		Core._spawn(s, 10.0)
		s._takeoff()
		Core._pose_steps(s, 40)
		s.update_visual(1.0, DT)
		s._land_eta = 1.0
		s.grab_name = grip
		s.grab_side = side
		var entry := _track(s, 180)
		var cross := grip in ["Mute", "Japan", "Blunt"]
		var held_right := (side > 0) != cross
		var held := s.ski_r if held_right else s.ski_l
		var free_ski := s.ski_l if held_right else s.ski_r
		var lift := held.position.y - free_ski.position.y
		var split := rad_to_deg(held.basis.z.angle_to(free_ski.basis.z))
		if lift < 0.08 or split < 8.0:
			failures.append("%s: held ski lift %.3f m, split %.1f deg" % [label, lift, split])
		if _grab_reach_error(s) > float(GATES.grab):
			failures.append("%s: lost hand contact at full tweak" % label)
		s.grab_name = ""
		var release := _track(s, 96)
		if maxf(entry.x, release.x) > STEP_MAX_M or maxf(entry.y, release.y) > ANGLE_MAX_DEG:
			failures.append("%s: grab discontinuity (entry %s, release %s)" % [label, entry, release])
		var l := s.ski_l.transform
		var r := s.ski_r.transform
		if absf(l.origin.y - r.origin.y) > 0.002 or l.basis.z.angle_to(r.basis.z) > deg_to_rad(0.5):
			failures.append("%s: skis failed to settle after release" % label)
		# A late release should not leave the free tip hanging below the
		# contact plane or drag the other ski out of the grabbing hand.
		Core.apply_grab(s, grip, side)
		s.update_visual(1.0, DT)
		for i in 72:
			s._land_eta = (72 - i) * DT
			s._advance_pose(DT)
			s.update_visual(1.0, DT)
		if free_ski.position.y < 0.0 or free_ski.basis.z.angle_to(Vector3.BACK) > deg_to_rad(1.0):
			failures.append("%s: free ski did not level for touchdown" % label)
		if _grab_reach_error(s) > float(GATES.grab):
			failures.append("%s: lost hand contact before touchdown" % label)
		if verbose:
			print("  %-18s held lift=%.3f m, split=%.1f deg" % [label, lift, split])


## Crash into the ragdoll and verify the ragdoll rig seam: joints stay in sync
## with rig_pose, bones keep their rest lengths within the particle slack, and
## the spine/orthonormality/finiteness invariants still hold.
static func ragdoll_checks(s: Skier) -> Dictionary:
	Core._spawn(s, 14.0)
	s.controls = true
	for i in 90:
		s.step(DT)
	s.update_visual(1.0, DT)
	s._crash()
	for i in 2:
		s.update_visual(1.0, DT)
	for i in 120:
		s.step(DT)
	s.update_visual(1.0, DT)
	var ev := evaluate(s)
	var out := {}
	out["crashed"] = 1.0 if s.is_crashed else 0.0
	out["non_finite"] = int(ev.get("non_finite", 0))
	out["ortho"] = float(ev.get("ortho", 0.0))
	out["joint_anchor"] = float(ev.get("joint_anchor", 0.0))
	out["spine_chord"] = absf(float(ev.get("spine_chord", 0.0)))
	out["spine_bone"] = float(ev.get("spine_bone", 0.0))
	var chain := 0.0
	var rp: Dictionary = s.rig_pose
	var j: Dictionary = s.joints
	if rp.has("head") and j.has("head"):
		chain = maxf(chain, (rp["head"] as Transform3D).origin.distance_to(j["head"]))
	for suf in ["l", "r"]:
		if not (rp.has("thigh_" + suf) and rp.has("shin_" + suf)
				and rp.has("upperarm_" + suf) and rp.has("forearm_" + suf)):
			chain = 9.0
			continue
		var th: Transform3D = rp["thigh_" + suf]
		var sh: Transform3D = rp["shin_" + suf]
		var ua: Transform3D = rp["upperarm_" + suf]
		var fa: Transform3D = rp["forearm_" + suf]
		chain = maxf(chain, (th.origin + th.basis.y * THIGH).distance_to(sh.origin))
		chain = maxf(chain, (sh.origin + sh.basis.y * SHIN).distance_to(j["ankle_" + suf]))
		chain = maxf(chain, (ua.origin + ua.basis.y * UPPER_ARM).distance_to(fa.origin))
		chain = maxf(chain, (fa.origin + fa.basis.y * FOREARM).distance_to(j["hand_" + suf]))
	out["chain"] = chain
	return out


static func skin_and_mode_checks(s: Skier) -> Dictionary:
	var out := {"errors": {}, "checks": {}}
	var errs := {}
	var datasets := {
		"jacket": s._rig_jacket_data(),
		"leg_l": s._rig_leg_data(1.0, 12, 13),
		"leg_r": s._rig_leg_data(-1.0, 14, 15),
	}
	var sum_err := 0.0
	var range_err := 0.0
	var weight_err := 0.0
	var bad_verts := 0
	for name in datasets:
		var d: Dictionary = datasets[name]
		var verts: PackedVector3Array = d.verts
		var indices: PackedInt32Array = d.indices
		var bones: PackedInt32Array = d.bones
		var weights: PackedFloat32Array = d.weights
		if bones.size() != verts.size() * 4 or weights.size() != verts.size() * 4:
			bad_verts += 1
			continue
		for i in verts.size():
			var sum := 0.0
			for k in 4:
				var bi := bones[i * 4 + k]
				var w := weights[i * 4 + k]
				if bi < 0 or bi >= BONE_NAMES.size():
					range_err = maxf(range_err, 1.0)
				if w < -0.0001 or w > 1.0001:
					weight_err = maxf(weight_err, absf(w))
				sum += w
			sum_err = maxf(sum_err, absf(sum - 1.0))
		for ix in indices:
			if ix < 0 or ix >= verts.size():
				range_err = maxf(range_err, 1.0)
		for v in verts:
			if not (is_finite(v.x) and is_finite(v.y) and is_finite(v.z)):
				bad_verts += 1
	errs["skin_weight_sum"] = sum_err
	errs["skin_bone_range"] = range_err
	errs["skin_weight_range"] = weight_err
	errs["skin_bad_verts"] = float(bad_verts)
	# Bone hierarchy and skeleton agree with the rig table.
	var skeleton_ok := true
	if s._rig_skeleton == null:
		skeleton_ok = false
	elif s._rig_skeleton.get_bone_count() != BONE_NAMES.size():
		skeleton_ok = false
	else:
		for i in BONE_NAMES.size():
			if s._rig_skeleton.get_bone_name(i) != BONE_NAMES[i]:
				skeleton_ok = false
	errs["skeleton_table"] = 0.0 if skeleton_ok else 1.0
	# Every skinned mesh binds all 16 bones in the same order as the skeleton.
	var binds_ok := true
	for mi in s._rig_meshes:
		var skin := mi.skin
		if skin == null or skin.get_bind_count() != BONE_NAMES.size():
			binds_ok = false
			continue
		for i in BONE_NAMES.size():
			if skin.get_bind_bone(i) != i:
				binds_ok = false
	errs["skin_binds"] = 0.0 if binds_ok else 1.0
	# Renderer switch toggles skinned and segmented parts and restores.
	var before: String = s.rig_mode
	s.set_rig_mode("segmented")
	Core.capture(s, "grab_mute")
	s.set_rig_mode("skeletal")
	# Switching between visual frames must immediately show this pose, not rest.
	var visible_ok := true
	if skeleton_ok:
		for i in BONE_NAMES.size():
			var actual := s._rig_skeleton.get_bone_global_pose(i)
			var expected: Transform3D = s.rig_pose[BONE_NAMES[i]]
			if not actual.is_equal_approx(expected):
				visible_ok = false
	for key in s._RIG_HIDE:
		if s.m.has(key) and (s.m[key] as MeshInstance3D).visible:
			visible_ok = false
	for mi in s._rig_meshes:
		if not mi.visible:
			visible_ok = false
	if s._rig_meshes.size() != 3:
		visible_ok = false
	s.set_rig_mode("segmented")
	if s.m.has("torso") and not (s.m["torso"] as MeshInstance3D).visible:
		visible_ok = false
	for mi in s._rig_meshes:
		if mi.visible:
			visible_ok = false
	s.set_rig_mode(before)
	errs["rig_toggle"] = 0.0 if visible_ok else 1.0
	# The number now lives on the cloth, not on rigid labels outside the rig.
	errs["shell_on_both_rigs"] = 0.0 if s.m.torso.material_override == s._rig_meshes[0].material_override else 1.0
	out["errors"] = errs
	return out


static func _snapshot_joint_distance(a: Dictionary, b: Dictionary, keys: Array) -> float:
	if not (a.has("joints") and b.has("joints")):
		return 999.0
	var ja: Dictionary = a["joints"]
	var jb: Dictionary = b["joints"]
	var worst := 0.0
	for k in keys:
		if not (ja.has(k) and jb.has(k)):
			return 999.0
		var va: Array = ja[k]
		var vb: Array = jb[k]
		if va.size() < 3 or vb.size() < 3:
			return 999.0
		worst = maxf(worst, Vector3(float(va[0]), float(va[1]), float(va[2])).distance_to(
			Vector3(float(vb[0]), float(vb[1]), float(vb[2]))))
	return worst


static func _compare_snapshot(golden: Dictionary, current: Dictionary) -> float:
	var worst := 0.0
	for group in ["joints", "rig"]:
		if not golden.has(group) or not current.has(group):
			return 999.0
		var g: Dictionary = golden[group]
		var c: Dictionary = current[group]
		for k in g.keys():
			if not c.has(k):
				return 999.0
			var ga: Array = g[k]
			var ca: Array = c[k]
			if ga.size() != ca.size():
				return 999.0
			for i in ga.size():
				worst = maxf(worst, absf(float(ga[i]) - float(ca[i])))
	return worst


## Run every pose scenario and numeric check. Returns
## {"failures": PackedStringArray, "snapshots": Dictionary, "metrics": Dictionary}.
static func run_suite(s: Skier, opts := {}) -> Dictionary:
	var verbose: bool = bool(opts.get("verbose", false))
	var golden_path: String = str(opts.get("golden", ""))
	var failures: Array[String] = []
	var snapshots := {}
	var worst := {}
	for k in GATES:
		worst[k] = 0.0
	var clearance_min := 1e9
	var arm_ext_min := 1.0
	var names: Array = Core.scenario_names()
	for name in names:
		s.set_rig_mode("segmented")
		Core.capture(s, name)
		var ev := evaluate(s)
		if int(ev.get("missing_bones", 0)) > 0 or int(ev.get("missing_joints", 0)) > 0:
			failures.append("%s: missing rig data" % name)
			continue
		for k in GATES:
			var v: float = float(ev.get(k, 0.0))
			worst[k] = maxf(worst[k], absf(v) if k == "spine_chord" else v)
			var limit: float = float(GATES[k])
			if k == "spine_chord":
				if absf(v) > limit:
					failures.append("%s: %s=%.5f > %.5f" % [name, k, v, limit])
			elif v > limit:
				failures.append("%s: %s=%.5f > %.5f" % [name, k, v, limit])
		var cl: float = float(ev.get("clearance", 0.0))
		clearance_min = minf(clearance_min, cl)
		if cl < CLEARANCE_MIN:
			failures.append("%s: self-clearance=%.4f < %.3f" % [name, cl, CLEARANCE_MIN])
		var ae: float = float(ev.get("arm_ext_min", 1.0))
		arm_ext_min = minf(arm_ext_min, ae)
		if ae < ARM_EXT_MIN:
			failures.append("%s: arm extension=%.3f < %.2f" % [name, ae, ARM_EXT_MIN])
		if int(ev.get("non_finite", 0)) > 0:
			failures.append("%s: non-finite pose values" % name)
		if name in ["rail_enter", "rail_balance", "rail_switchup"] and not s.on_rail:
			failures.append("%s: failed to mount rail" % name)
		snapshots[name] = Core.snapshot(s)
		if verbose:
			print("  %-18s grab=%.4f knee=%.1f elbow=%.1f clear=%+.3f ext=%.2f spine_bone=%.4f" % [
				name, float(ev.get("grab", 0.0)), float(ev.get("knee_max_deg", 0.0)),
				float(ev.get("elbow_max_deg", 0.0)), cl, ae, float(ev.get("spine_bone", 0.0))])
	# Grab silhouettes must be distinct, not one shared body fold with a
	# different arm/ski tweak.
	var grab_min := 1e9
	var grab_min_pair := ""
	for i in GRAB_NAMES.size():
		for j in range(i + 1, GRAB_NAMES.size()):
			var na: String = GRAB_NAMES[i]
			var nb: String = GRAB_NAMES[j]
			if not (snapshots.has(na) and snapshots.has(nb)):
				failures.append("grab similarity: missing scenario %s/%s" % [na, nb])
				continue
			var gd := _snapshot_joint_distance(snapshots[na], snapshots[nb], GRAB_CORE_JOINTS)
			if gd < grab_min:
				grab_min = gd
				grab_min_pair = "%s/%s" % [na, nb]
			if gd < GRAB_DIFF_MIN:
				failures.append("grab similarity %s/%s: %.3f < %.2f" % [na, nb, gd, GRAB_DIFF_MIN])
	if verbose:
		print("  grab differentiation min=%.3f (%s)" % [grab_min, grab_min_pair])
	# Determinism: recapture a representative subset and compare exactly.
	for name in ["idle", "carve_l", "grab_tail", "grab_safety", "flip_tuck", "rail_balance", "landing_compress", "cheer"]:
		Core.capture(s, name)
		var again := Core.snapshot(s)
		var d := _compare_snapshot(snapshots[name], again)
		if d > 1e-9:
			failures.append("%s: non-deterministic (%.6f)" % [name, d])
	# Transitions.
	var trans := transition_checks(s)
	var trans_worst := {"step": 0.0, "angle": 0.0}
	for name in trans:
		var tv: Vector2 = trans[name]
		trans_worst["step"] = maxf(float(trans_worst["step"]), tv.x)
		trans_worst["angle"] = maxf(float(trans_worst["angle"]), tv.y)
		if tv.x > STEP_MAX_M:
			failures.append("transition %s: step=%.4f m/frame > %.3f" % [name, tv.x, STEP_MAX_M])
		if tv.y > ANGLE_MAX_DEG:
			failures.append("transition %s: rotation=%.1f deg/frame > %.1f" % [name, tv.y, ANGLE_MAX_DEG])
		if verbose:
			var tr: Dictionary = last_traces.get(name, {})
			print("  transition %-12s step=%.4f m/frame (%s @%s) rot=%.1f deg/frame (%s @%s)" % [
				name, tv.x, tr.get("step_name", "?"), tr.get("step_frame", "?"),
				tv.y, tr.get("angle_name", "?"), tr.get("angle_frame", "?")])
	_check_single_grabs(s, failures, verbose)
	# Skin data and renderer toggle.
	var skin := skin_and_mode_checks(s)
	for k in skin.errors:
		var sv: float = float(skin.errors[k])
		if sv > 0.0005:
			failures.append("skin/mode %s: %.5f" % [k, sv])
	# Pose CPU cost (headless, default segmented rider).
	Core.capture(s, "grab_mute")
	var t0 := Time.get_ticks_usec()
	for i in 600:
		s.update_visual(1.0, DT)
	var pose_us := float(Time.get_ticks_usec() - t0) / 600.0
	if pose_us > FRAME_COST_MAX_US:
		failures.append("pose cost: %.1f us/frame > %.1f" % [pose_us, FRAME_COST_MAX_US])
	# Golden snapshot.
	var golden_diff := -1.0
	if golden_path != "" and not FileAccess.file_exists(golden_path):
		failures.append("golden: missing " + golden_path)
	elif golden_path != "":
		var f := FileAccess.open(golden_path, FileAccess.READ)
		if f == null:
			failures.append("golden: cannot read " + golden_path)
		else:
			var parsed = JSON.parse_string(f.get_as_text())
			f.close()
			if typeof(parsed) != TYPE_DICTIONARY or not parsed.has("scenarios"):
				failures.append("golden: malformed " + golden_path)
			else:
				golden_diff = 0.0
				var gs: Dictionary = parsed["scenarios"]
				var over := 0
				for name in snapshots:
					if not gs.has(name):
						failures.append("golden: missing scenario " + name)
						continue
					var d := _compare_snapshot(gs[name], snapshots[name])
					golden_diff = maxf(golden_diff, d)
					if d > GOLDEN_TOL:
						over += 1
						if over <= 6:
							failures.append("golden drift %s: %.5f > %.4f" % [name, d, GOLDEN_TOL])
				if over > 6:
					failures.append("golden drift in %d scenarios total" % over)
	# Ragdoll rig seam (runs last because it leaves the skier crashed).
	var rag := ragdoll_checks(s)
	if int(rag.get("crashed", 0)) != 1:
		failures.append("ragdoll: did not enter crash state")
	if int(rag.get("non_finite", 0)) > 0:
		failures.append("ragdoll: non-finite pose values")
	if float(rag.get("ortho", 0.0)) > float(GATES["ortho"]):
		failures.append("ragdoll: ortho=%.5f > %.5f" % [float(rag.get("ortho", 0.0)), float(GATES["ortho"])])
	if float(rag.get("joint_anchor", 0.0)) > 0.002:
		failures.append("ragdoll: joint_anchor=%.5f > 0.0020" % float(rag.get("joint_anchor", 0.0)))
	if float(rag.get("spine_chord", 0.0)) > float(GATES["spine_chord"]):
		failures.append("ragdoll: spine_chord=%.5f > %.5f" % [float(rag.get("spine_chord", 0.0)), float(GATES["spine_chord"])])
	if float(rag.get("spine_bone", 0.0)) > float(GATES["spine_bone"]):
		failures.append("ragdoll: spine_bone=%.5f > %.5f" % [float(rag.get("spine_bone", 0.0)), float(GATES["spine_bone"])])
	if float(rag.get("chain", 0.0)) > RAGDOLL_CHAIN_MAX:
		failures.append("ragdoll: chain=%.4f > %.3f" % [float(rag.get("chain", 0.0)), RAGDOLL_CHAIN_MAX])
	if verbose:
		print("  ragdoll anchor=%.4f chain=%.4f chord=%.4f bone=%.4f" % [
			float(rag.get("joint_anchor", 0.0)), float(rag.get("chain", 0.0)),
			float(rag.get("spine_chord", 0.0)), float(rag.get("spine_bone", 0.0))])
	var summary := {
		"worst": worst,
		"transitions": trans_worst,
		"clearance_min": clearance_min,
		"arm_ext_min": arm_ext_min,
		"grab_diff_min": grab_min,
		"ragdoll": rag,
		"pose_us": pose_us,
		"golden_diff": golden_diff,
		"skin": skin.errors,
		"scenario_count": snapshots.size(),
	}
	return {"failures": failures, "snapshots": snapshots, "metrics": summary}
