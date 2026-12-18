class_name Autopilot
extends RefCounted
## Automation rider for screenshots and tests: holds a lane, carves gates,
## and flies scripted Park tricks with a reference-tracking air controller.
## Split out of main.gd; it reads and drives the game's skier directly.

var game: SummitGame
var _auto_R0 := Basis()     # takeoff body orientation for the air reference tracker
var _auto_ref_ready := false
var _auto_ref_q: Array[Quaternion] = []
var _auto_ref_wb: Array[Vector3] = []
const AUTO_T_NOM := 2.4     # nominal park kicker air time
const AUTO_GY := 0.028      # ground carve yaw carried into the park kicker takeoff
const AUTO_TRACK_KP := 2.6  # attitude error -> desired rate (1/s)
const AUTO_TRACK_KL := 4.0  # momentum error -> torque gain (1/s), clamped by stick torque
# Takeoff body rates (rad/s, before the neutral slope-matching rotation) and
# tuck/spot/stick schedules (tuck, right-x, right-y, left-y) optimised for the
# park kicker flight so the flight needs only small real-authority corrections.
# They use the rider's real inertia changes (tuck/spot) and stick torques.
const AUTO_CORK_W := Vector3(-1.676, -5.099, -0.295)
const AUTO_CORK_SEGS := [
	[0.79, 0.0, 0.0, 0.0], [0.51, 0.0, 0.0, 0.0], [0.42, 0.0, 0.0, 0.0],
	[0.15, 0.0, 0.0, 0.0], [0.13, 0.0, 0.0, 0.0], [0.20, 0.0, 0.0, 0.0]]
const AUTO_RODEO_W := Vector3(-3.115, -4.053, -0.203)
const AUTO_RODEO_SEGS := [
	[0.37, -0.64, 0.90, -0.74], [0.01, -0.62, 0.22, -0.57],
	[0.04, 0.69, 0.88, 0.24], [0.04, -0.01, 0.80, 0.08]]
const AUTO_MISTY_W := Vector3(2.751, -4.145, -0.426)
const AUTO_MISTY_SEGS := [
	[0.31, -0.78, -0.87, -0.03], [0.02, -0.32, -0.00, 0.46],
	[0.04, 0.66, -0.43, 0.13], [0.19, 0.70, -0.64, -0.20]]


func _init(g: SummitGame) -> void:
	game = g


## A new run: forget the last flight's reference.
func reset() -> void:
	_auto_R0 = Basis()
	_auto_ref_ready = false
	_auto_ref_q.clear()
	_auto_ref_wb.clear()


func on_takeoff() -> void:
	_auto_R0 = game.skier.body_basis
	_auto_ref_ready = false


func step() -> void:
	game.skier.in_lx = 0.0
	game.skier.in_ly = 0.0
	game.skier.in_rx = 0.0
	game.skier.in_ry = 0.0
	game.skier.in_tuck = 0.0
	game.skier.in_brake = 0.0
	game.skier.in_pop = 0.0
	game.skier.in_grab_l = false
	game.skier.in_grab_r = false
	if game.skier.airborne:
		game._autopilot_air()  # an overridable hook in main.gd (tests replace it)
		return
	if game.skier.on_rail:
		# balance: lean against the drift
		game.skier.in_lx = clampf(-game.skier.rail_bal * 4.0 - game.skier.rail_bal_v * 1.2, -1.0, 1.0)
		return
	var tz := game.skier.pos.z + 26.0
	var td := game.auto_lane
	if game.mode == SummitGame.Mode.RACE:
		td = 0.0
		if game.next_gate < game.course.gates.size():
			var g: Dictionary = game.course.gates[game.next_gate]
			if float(g.z) - game.skier.pos.z < 70.0:
				tz = g.z
				td = g.d * 0.85
	var tx := game.terrain.center_x(tz) + td
	var desired := atan2(tx - game.skier.pos.x, tz - game.skier.pos.z)
	var vf := Vector3(game.skier.vel.x, 0, game.skier.vel.z)
	var cur := atan2(vf.x, vf.z) if vf.length() > 1.0 else game.skier.yaw
	if game.skier.riding_switch:
		pass
	var err := wrapf(desired - cur, -PI, PI)
	game.skier.in_lx = clampf(-err * 3.5, -1.0, 1.0)
	if game.auto_trick.has("butter"):
		# Nose (1) or tail (-1) press, spinning on it.
		game.skier.in_ly = float(game.auto_trick.butter)
		game.skier.in_rx = float(game.auto_trick.get("spin", "0"))
		return
	if game.auto_trick.has("weave"):
		# Linked turns for animation review: alternate edges every period.
		game.skier.in_lx = 0.85 * signf(sin(game.game_t * TAU / float(game.auto_trick.weave)))
		if absf(game.skier.pos.x - game.terrain.center_x(game.skier.pos.z)) > 14.0:
			game.skier.in_lx = clampf(-err * 3.5, -1.0, 1.0)
		return
	if game.mode == SummitGame.Mode.RACE:
		game.skier.in_tuck = 1.0 if absf(err) < 0.1 else 0.0
		return
	# park: hold a target speed, then perform the requested trick at the next lip
	var nf := next_feature()
	var lip: float = nf.get("lip", 1e9)
	var dist := lip - game.skier.pos.z
	var target := game.auto_speed
	if nf.has("h") and game.auto_speed <= 0.0:
		var v_lip := {"S": 9.5, "M": 11.5, "L": 12.5, "XL": 13.5}.get(nf.size, 11.0) as float
		target = sqrt(v_lip * v_lip + 2.0 * 9.81 * float(nf.h)) + 0.6
	if dist > 14.0 or dist < -2.0:
		if game.skier.speed > target + 0.3:
			game.skier.in_brake = 0.6
		elif game.skier.speed < target - 1.0:
			game.skier.in_tuck = 1.0
	else:
		# Wind up the spin on the approach, then let go just before the lip so
		# the coil fires as the skis leave the snow. Partial spins and
		# cork/rodeo/misty hold a partial coil and release on the pop frame so
		# the takeoff rate matches the planned flight.
		var plan := _auto_plan()
		var spin_in := float(plan.get("spin_in", game.auto_trick.get("spin", "0")))
		var popv := float(game.auto_trick.get("pop", "1"))
		if String(plan.kind) != "straight":
			if absf(spin_in) > 0.0 and String(plan.kind) != "flip":
				if game._spin_dist_set:
					if dist > game.auto_spin_dist:
						game.skier.in_rx = spin_in
				else:
					# Hold the coil at the partial charge the trick needs and
					# let go on the pop-release frame so it fires with almost
					# no leak. The one-frame leak at release and the small
					# ground carve yaw are included in the stick target.
					if dist > game.auto_pop_dist:
						var charge := (absf((plan.w_cmd as Vector3).y)
							+ signf(spin_in) * AUTO_GY * 0.7) / Skier.SPIN_OPEN
						charge = clampf(charge + Skier.SPIN_LEAK * SummitGame.SUBSTEP, 0.0, 1.0)
						game.skier.in_rx = signf(spin_in) * charge
			game.skier.in_ry = float(plan.flip_cmd)
			if float(plan.tuck) > 0.0 and dist < 3.5:
				game.skier.in_tuck = float(plan.tuck)
			if absf(float(plan.roll_cmd)) > 0.001 and dist <= game.auto_pop_dist:
				game.skier.in_lx = float(plan.roll_cmd)
		else:
			if spin_in != 0.0 and dist > game.auto_spin_dist:
				game.skier.in_rx = spin_in
			game.skier.in_ry = float(game.auto_trick.get("flip", "0"))
		if popv > 0.0 and dist < 7.0 and dist > game.auto_pop_dist:
			game.skier.in_pop = popv
	# Rails that need a direct ollie; the offset transfer isn't a ride-on lane.
	for r in game.terrain.rails:
		if r.has("transfer_from"):
			continue
		var a: Vector3 = r.a
		if r.kind == "rail" and absf(a.x - game.terrain.center_x(a.z) - game.auto_lane) < 2.0:
			var dz := a.z - game.skier.pos.z
			if dz > 0.6 and dz < 5.0:
				game.skier.in_pop = 0.8
				game.skier.in_brake = 0.0


## Trick plan for the game.autopilot: maps the CLI trick request onto takeoff
## commands (partial coil charge, flip lean and roll) whose flight loop is
## close to the takeoff angular momentum. Backflip/frontflip and spins use
## free loops trimmed to the landing attitude; cork/rodeo/misty use tuned
## tuck/spot/stick schedules so only the real inertia and stick authority are
## needed. Cork peaks past 55 deg tilt; rodeo/misty finish upright forward.
func _auto_plan() -> Dictionary:
	var spin_raw := float(game.auto_trick.get("spin", "0"))
	var spinto := absf(float(game.auto_trick.get("spinto", "0")))
	var flip_raw := float(game.auto_trick.get("flip", "0"))
	var flips := absf(float(game.auto_trick.get("flips", "0")))
	var roll_raw := float(game.auto_trick.get("roll", "0"))
	if game.auto_trick.has("cork") and not game.auto_trick.has("roll"):
		roll_raw = float(game.auto_trick.get("cork", "0"))
		if absf(roll_raw) > 0.0:
			if not game.auto_trick.has("spin"):
				spin_raw = 1.0
			if not game.auto_trick.has("spinto"):
				spinto = 360.0
	var yaw_dir := -signf(spin_raw) if absf(spin_raw) > 0.001 else 0.0
	var flip_dir := signf(flip_raw) if absf(flip_raw) > 0.001 else 0.0
	var roll_dir := signf(roll_raw) if absf(roll_raw) > 0.001 else 0.0
	var kind := "straight"
	var w_cmd := Vector3.ZERO
	var segs: Array = []
	var switch_target := false
	if flips > 0.0 and spinto > 0.001:
		kind = "flipspin"
		if flip_dir < 0.0:
			w_cmd = Vector3(AUTO_RODEO_W.x, yaw_dir * absf(AUTO_RODEO_W.y), AUTO_RODEO_W.z)
			segs = AUTO_RODEO_SEGS
		else:
			w_cmd = Vector3(AUTO_MISTY_W.x, yaw_dir * absf(AUTO_MISTY_W.y), AUTO_MISTY_W.z)
			segs = AUTO_MISTY_SEGS
	elif flips > 0.0:
		kind = "flip"
		w_cmd = Vector3(flip_dir * TAU * flips / AUTO_T_NOM, 0.0, 0.0)
	elif roll_dir != 0.0 and spinto >= 359.0:
		kind = "cork"
		w_cmd = Vector3(AUTO_CORK_W.x, yaw_dir * absf(AUTO_CORK_W.y), roll_dir * AUTO_CORK_W.z)
		segs = AUTO_CORK_SEGS
	elif spinto > 0.001:
		kind = "spin"
		var theta := PI if absf(spinto - 180.0) < 1.0 else TAU * (spinto / 360.0)
		switch_target = absf(spinto - 180.0) < 1.0
		w_cmd = Vector3(0.0, yaw_dir * theta / AUTO_T_NOM, 0.0)
	if kind == "straight":
		return {"kind": kind, "w_cmd": Vector3.ZERO, "segs": [], "switch": false,
			"charge": 0.0, "flip_cmd": 0.0, "roll_cmd": 0.0, "tuck": 0.0,
			"spin_in": spin_raw, "flip_in": flip_raw}
	var charge := clampf(absf(w_cmd.y) / Skier.SPIN_OPEN, 0.0, 1.0)
	var flip_cmd := clampf(w_cmd.x / Skier.FLIP_OPEN, -1.0, 1.0)
	var roll_cmd := 0.0
	if absf(w_cmd.z) > 0.0001:
		var cork_k := clampf(2.0 * charge, 0.0, 1.0)
		if cork_k > 0.01:
			roll_cmd = clampf(w_cmd.z / (Skier.ROLL_OPEN * cork_k), -1.0, 1.0)
	if absf(w_cmd.y) > 0.001 and absf(spin_raw) < 0.001:
		spin_raw = 1.0
	return {"kind": kind, "w_cmd": w_cmd, "segs": segs, "switch": switch_target,
		"charge": charge, "flip_cmd": flip_cmd, "roll_cmd": roll_cmd, "tuck": 0.0,
		"spin_in": spin_raw, "flip_in": flip_raw}


func _auto_predict_land() -> Array:
	var p := game.skier.pos
	var v := game.skier.vel
	var t := 0.0
	while t < 4.0:
		v = game.skier._flight_velocity(v, 0.02)
		p += v * 0.02
		t += 0.02
		if p.y <= game.terrain.height(p.x, p.z):
			return [t, p, v]
	return [t, p, v]


func _auto_inertia(tuck: float, spot: float) -> Vector3:
	var I: Vector3 = Skier.I_OPEN.lerp(Skier.I_TUCK, clampf(tuck, 0.0, 1.0))
	I.y *= 1.0 + 1.1 * spot
	I.x *= 1.0 + 0.45 * spot
	return I


func _auto_mul(v: Vector3, d: Vector3) -> Vector3:
	return Vector3(v.x * d.x, v.y * d.y, v.z * d.z)


func _auto_div(v: Vector3, d: Vector3) -> Vector3:
	return Vector3(v.x / d.x, v.y / d.y, v.z / d.z)


func _auto_sched_at(plan: Dictionary, t: float) -> Vector4:
	var segs: Array = plan.get("segs", [])
	if segs.is_empty():
		return Vector4(0.0, 0.0, 0.0, 0.0)
	var n := segs.size()
	var idx := clampi(int(floor(clampf(t, 0.0, AUTO_T_NOM - 0.0001) / AUTO_T_NOM * float(n))), 0, n - 1)
	var s: Array = segs[idx]
	return Vector4(float(s[0]), float(s[1]), float(s[2]), float(s[3]))


## Build the flight reference from the takeoff attitude, planned rates and the
## neutral slope-matching rotation. Flip/spin references are free loops with a
## small smooth endpoint correction to the landing attitude; cork/rodeo/misty
## use the tuned tuck/spot/stick schedule and its feed-forward torque.
func _auto_ref_init(plan: Dictionary) -> void:
	_auto_ref_q.clear()
	_auto_ref_wb.clear()
	var I0: Vector3 = game.skier._inertia(0.0)
	var L_nb := _auto_R0.transposed() * game.skier._neutral_L
	var w_nb := _auto_div(L_nb, I0)
	var w_total: Vector3 = plan.w_cmd + w_nb
	var Lw := _auto_R0 * _auto_mul(I0, w_total)
	# landing attitude target
	var pred := _auto_predict_land()
	var p_land: Vector3 = pred[1]
	var v_land: Vector3 = pred[2]
	var n_land := game.terrain.normal(p_land.x, p_land.z)
	var vt := v_land - n_land * v_land.dot(n_land)
	var fwd := vt.normalized() if vt.length() > 0.5 else Vector3.FORWARD
	var B_target := Basis(n_land.cross(fwd).normalized(), n_land, fwd)
	if bool(plan.get("switch", false)):
		B_target = Basis(n_land, PI) * B_target
	var n := int(ceil(AUTO_T_NOM / SummitGame.SUBSTEP)) + 2
	var last_q := Quaternion.IDENTITY
	var segs: Array = plan.get("segs", [])
	if not segs.is_empty():
		var B := _auto_R0
		var Lw_ref := Lw
		var tuck_s := 0.0
		var spot := 0.0
		var wx := 0.0
		var wy := 0.0
		for i in n:
			var t := float(i) * SummitGame.SUBSTEP
			var sched := _auto_sched_at(plan, t)
			var Icur := _auto_inertia(tuck_s, spot)
			var wb := _auto_div(B.transposed() * Lw_ref, Icur)
			var q := B.get_rotation_quaternion()
			if i > 0 and q.dot(last_q) < 0.0:
				q = -q
			last_q = q
			_auto_ref_q.append(q)
			_auto_ref_wb.append(wb)
			tuck_s = move_toward(tuck_s, sched.x, SummitGame.SUBSTEP * 6.0)
			var spot_t := 0.0
			if absf(wy) > 0.5:
				spot_t = clampf(sched.y * signf(wy), 0.0, 1.0)
			if absf(wx) > 0.5:
				spot_t = maxf(spot_t, clampf(-sched.z * signf(wx), 0.0, 1.0))
			spot = move_toward(spot, spot_t, SummitGame.SUBSTEP * 6.0)
			Icur = _auto_inertia(tuck_s, spot)
			var tau_ff := Vector3(sched.z * Skier.AIR_TORQUE.x, -sched.y * Skier.AIR_TORQUE.y,
				sched.w * Skier.ROLL_TORQUE)
			Lw_ref += B * tau_ff * SummitGame.SUBSTEP
			wb = _auto_div(B.transposed() * Lw_ref, Icur)
			wx = wb.x
			wy = wb.y
			var w := B * wb
			var wl := w.length()
			if wl > 0.00001:
				B = (Basis(w / wl, wl * SummitGame.SUBSTEP) * B).orthonormalized()
		_auto_ref_ready = true
		return
	# free loop reference, then distribute the endpoint correction to B_target
	var qfree: Array[Quaternion] = []
	var wbfree: Array[Vector3] = []
	var B := _auto_R0
	for i in n:
		var wb := _auto_div(B.transposed() * Lw, I0)
		var q := B.get_rotation_quaternion()
		if i > 0 and q.dot(last_q) < 0.0:
			q = -q
		last_q = q
		qfree.append(q)
		wbfree.append(wb)
		var w := B * wb
		var wl := w.length()
		if wl > 0.00001:
			B = (Basis(w / wl, wl * SummitGame.SUBSTEP) * B).orthonormalized()
	var Bf := Basis(qfree[qfree.size() - 1]).orthonormalized()
	var Cend := B_target * Bf.transposed()
	var qc := Cend.get_rotation_quaternion()
	if qc.w < 0.0:
		qc = -qc
	var cang := 2.0 * acos(clampf(qc.w, -1.0, 1.0))
	var caxis := Vector3.ZERO
	var csv := sqrt(maxf(1.0 - qc.w * qc.w, 0.0))
	if csv > 1e-5:
		caxis = qc.get_axis().normalized()
	var omega_c := caxis * (cang / AUTO_T_NOM)
	last_q = Quaternion.IDENTITY
	for i in n:
		var t := float(i) * SummitGame.SUBSTEP
		var s := clampf(t / AUTO_T_NOM, 0.0, 1.0)
		var Bfree := Basis(qfree[i]).orthonormalized()
		var C := Basis.IDENTITY
		if cang > 1e-5 and caxis.length_squared() > 0.5:
			C = Basis(caxis, cang * s)
		var B_ref := (C * Bfree).orthonormalized()
		var wb_ref: Vector3 = wbfree[i] + Bfree.transposed() * (C.transposed() * omega_c)
		var q := B_ref.get_rotation_quaternion()
		if i > 0 and q.dot(last_q) < 0.0:
			q = -q
		last_q = q
		_auto_ref_q.append(q)
		_auto_ref_wb.append(wb_ref)
	_auto_ref_ready = true


## Reference-tracking air controller for recognised tricks: feed-forward the
## planned tuck/spot/stick schedule and trim the residual attitude and rate
## error with the real stick torques (clamped to their authority).
func _autopilot_tracked_air(plan: Dictionary) -> void:
	if not _auto_ref_ready:
		_auto_ref_init(plan)
	var t_eff := clampf(game.skier.air_t, 0.0, AUTO_T_NOM)
	var ft := clampf(t_eff / SummitGame.SUBSTEP, 0.0, float(_auto_ref_q.size() - 1))
	var i0 := int(floor(ft))
	var i1 := mini(i0 + 1, _auto_ref_q.size() - 1)
	var frac := ft - float(i0)
	var q_ref: Quaternion = _auto_ref_q[i0].slerp(_auto_ref_q[i1], frac)
	var B_ref := Basis(q_ref).orthonormalized()
	var wb_ref: Vector3 = _auto_ref_wb[i0].lerp(_auto_ref_wb[i1], frac)
	var sched := _auto_sched_at(plan, t_eff)
	var qe := (game.skier.body_basis.transposed() * B_ref).get_rotation_quaternion()
	if qe.w < 0.0:
		qe = -qe
	var e_ang := 2.0 * acos(clampf(qe.w, -1.0, 1.0))
	var e_b := Vector3.ZERO
	var esv := sqrt(maxf(1.0 - qe.w * qe.w, 0.0))
	if esv > 1e-5:
		e_b = qe.get_axis() * e_ang
	var w_des := wb_ref + e_b * AUTO_TRACK_KP
	var I_cur := game.skier._flight_inertia()
	var L_act := game.skier.body_basis.transposed() * game.skier.ang_mom
	var L_des := _auto_mul(I_cur, w_des)
	var tau_fb := (L_des - L_act) * AUTO_TRACK_KL
	# Cork's tuck-only loop keeps spot at zero; let the tuned tuck schedule
	# and takeoff charge carry it, so the sticks stay untouched (spot stays off).
	if String(plan.kind) == "cork":
		tau_fb = Vector3.ZERO
	var tau_ff := Vector3(sched.z * Skier.AIR_TORQUE.x, -sched.y * Skier.AIR_TORQUE.y,
		sched.w * Skier.ROLL_TORQUE)
	var tau := tau_ff + tau_fb
	game.skier.in_ry = clampf(tau.x / Skier.AIR_TORQUE.x, -1.0, 1.0)
	game.skier.in_rx = clampf(-tau.y / Skier.AIR_TORQUE.y, -1.0, 1.0)
	game.skier.in_ly = clampf(tau.z / Skier.ROLL_TORQUE, -1.0, 1.0)
	game.skier.in_tuck = sched.x
	game.skier.in_pop = 0.0


func air() -> void:
	var plan := _auto_plan()
	var t_rem := maxf(game.skier.time_to_land(), 0.05)
	var g := String(game.auto_trick.get("grab", ""))
	var grab_active := g != "" and game.skier.air_t > 0.2 and t_rem > float(game.auto_trick.get("grabrelease", "0.45"))
	if String(plan.kind) == "straight":
		# A "skilled rider": tuck to speed rotation up, spot (open up) to slow it,
		# aiming to finish the requested rotation exactly at touchdown.
		var rates := game.skier.air_rates()
		var want_spin := deg_to_rad(float(game.auto_trick.get("spinto", "0")))
		var want_flip := TAU * absf(float(game.auto_trick.get("flips", "0")))
		var tuck := 0.0
		if want_flip > 0.0:
			var rem := want_flip - absf(game.skier.air_flip)
			var need := rem / t_rem
			var fdir := signf(rates.x) if absf(rates.x) > 0.1 else -1.0
			if absf(rates.x) < need * 0.97 and rem > 0.3:
				tuck = 1.0
				game.skier.in_ry = fdir
			elif absf(rates.x) > need * 1.03 or rem < 0.3:
				game.skier.in_ry = -fdir
				tuck = 1.0 if absf(rates.x) < need else 0.0
			else:
				tuck = 1.0 if absf(rates.x) < need else 0.0
			if rem < 0.35:
				tuck = 0.0
		if want_spin > 0.0:
			var rem_s := want_spin - absf(game.skier.air_yaw)
			var need_s := rem_s / t_rem
			var dir := signf(rates.y) if absf(rates.y) > 0.1 else 1.0
			if absf(rates.y) < need_s * 0.97 and rem_s > 0.3:
				tuck = maxf(tuck, 1.0)
				game.skier.in_rx = -dir
			elif absf(rates.y) > need_s * 1.03 or rem_s < 0.3:
				game.skier.in_rx = dir
		game.skier.in_tuck = tuck
	else:
		_autopilot_tracked_air(plan)
	if game.auto_trick.has("shifty") and game.skier.air_t > 0.15 and t_rem > 0.35:
		var sdir := float(game.auto_trick.shifty)
		game.skier.in_lx = sdir
		game.skier.in_rx = -sdir
	if grab_active:
		# The first letters pick the hand: r, l, or lr for both.
		var both := g.begins_with("lr") or g.begins_with("rl")
		game.skier.in_grab_r = both or g.begins_with("r")
		game.skier.in_grab_l = both or g.begins_with("l")
		# e.g. rtip, rtail, rmute, rjapan, rblunt, r (safety), lr (truck driver).
		# Left-stick up/down/forward select the grab; no roll torque while grabbing.
		game.skier.in_ly = 0.0
		var side := 1.0 if g.begins_with("r") else -1.0
		if g.contains("tip") or g.contains("japan"):
			game.skier.in_ly = 1.0
		if g.contains("tail") or g.contains("blunt"):
			game.skier.in_ly = -1.0
		if g.contains("mute") or g.contains("japan") or g.contains("blunt"):
			game.skier.in_lx = -side


func next_feature() -> Dictionary:
	var best := {}
	for f in game.terrain.features:
		if f.kind == "kicker" and absf(float(f.d) - game.auto_lane) < 3.0 and float(f.lip) > game.skier.pos.z - 2.0:
			if best.is_empty() or float(f.lip) < float(best.lip):
				best = f
	return best
