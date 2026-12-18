extends SceneTree
## Actual title controls, fixed-step ski physics and normal scoring.
const Game := preload("res://scripts/main.gd")
const Poses := preload("res://tests/pose_checks.gd")
const FRAME := 1.0 / 60.0
const LEGACY := 4
const CURRENT := Skier.PHYSICS_REVISION

var game: Game = preload("res://main.tscn").instantiate()
var failed := false
var reports: Array[Dictionary] = []
var scored: Array[Dictionary] = []
var report_path := ""
var evidence := {}


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func tap(code: Key) -> void:
	key(code, true)
	key(code, false)


func title() -> void:
	for code: Key in [KEY_A, KEY_D, KEY_W, KEY_Q, KEY_E, KEY_RIGHT, KEY_SPACE]:
		key(code, false)
	if game.state != Game.State.TITLE:
		tap(KEY_BACKSPACE)


func revision(value: int) -> void:
	game.skier.physics_revision = value
	game._rec.header.physics = value
	game.course.set_transfer_visible(value >= Skier.SKI_FLOW_REVISION)


func jump_session(size: int, value: int) -> float:
	title()
	tap(KEY_J)
	for i in wrapi(size - game.jumps.selected, 0, JumpSession.SIZES.size()):
		tap(KEY_RIGHT)
	tap(KEY_ENTER)
	check(game.jumps.active and game.jumps.selected == size, "Could not enter Jump Sessions through title")
	revision(value)
	reports.clear()
	scored.clear()
	return float(game.jumps.ramp.lip)


## Charge during the normal short run-in and release at the existing lip stripe.
func charge_on_approach(lip: float, step: int) -> int:
	var z := game.skier.pos.z
	if step == 0 and z >= lip - 20.0:
		key(KEY_SPACE, true)
		return 1
	if step == 1 and z >= lip:
		key(KEY_SPACE, false)
		return 2
	return step


func grab_combo(value: int, rig: String, right: bool) -> Dictionary:
	var lip := jump_session(1, value)
	var s := game.skier
	s.set_rig_mode(rig)
	var hand: Key = KEY_E if right else KEY_Q
	var grip := "hand_r" if right else "hand_l"
	var step := 0
	var phase := 0
	var contact_at := INF
	var gap := INF
	var clearance := INF
	var trace := []
	var curve := []
	for frame in 600:
		step = charge_on_approach(lip, step)
		if step == 2 and s.airborne:
			if phase == 0 and s.air_t > 0.05:
				key(hand, true)
				phase = 1
			elif phase == 1 and s.air_t > 0.64:
				key(KEY_W, true)  # Safety becomes Tip without swapping hands.
				phase = 2
			elif phase == 2 and s.grab_name == "Tip" and s.grab_t >= 0.275 - 0.00001:
				key(hand, false)
				key(KEY_W, false)
				phase = 3
		game._process(FRAME)
		trace.append([s.pos, s.vel, s.body_basis, s.state])
		if s.grab_name == "Tip":
			var ski := s.ski_r if right else s.ski_l
			var tip := ski.transform * Vector3(0, 0.07, 0.5)
			var distance := tip.distance_to(s.joints[grip])
			if report_path != "":
				curve.append([s.grab_t * 1000.0, distance * 100.0])
			gap = minf(gap, distance)
			clearance = minf(clearance, Poses.evaluate(s).clearance)
			if s._pose_grab == "Tip" and distance <= Poses.GATES.grab:
				contact_at = minf(contact_at, s.grab_t)
		if game.state == Game.State.FINISHED or s.is_crashed:
			break
	check(phase == 3 and game.jumps.trick == "Safety / Tip" and game.jumps.outcome == "CLEAN",
			"Expected a clean Safety / Tip using ordinary keyboard inputs")
	return {"gap": gap, "contact": contact_at, "clearance": clearance,
		"trace": trace, "curve": curve, "points": game.jumps.points, "tricks": scored.duplicate(true)}


func check_grabs() -> void:
	for rig in ["segmented", "skeletal"]:
		for right in [true, false]:
			var old := grab_combo(LEGACY, rig, right)
			var new := grab_combo(CURRENT, rig, right)
			check(old.gap > 0.10, "Legacy trace no longer exercises the delayed handoff")
			check(new.contact <= Tricks.GRAB_MIN_HOLD, "Tip glove did not connect before the hold qualified")
			check(new.clearance >= Poses.CLEARANCE_MIN, "The new glove path intersects a joint")
			check(new.trace == old.trace and new.points == old.points and new.tricks == old.tricks,
					"The visual handoff changed flight or scoring")
			if report_path != "" and rig == "segmented" and right:
				evidence.grab = {"before": old.curve, "after": new.curve, "contact_ms": new.contact * 1000.0,
					"clearance_cm": new.clearance * 100.0, "points": new.points}
			print("Grab %s/%s: closest %.1f → %.1f cm, %.0f ms to contact, %.1f cm joint clearance" %
					[rig, "right" if right else "left", old.gap * 100.0, new.gap * 100.0,
					new.contact * 1000.0, new.clearance * 100.0])


## The same legal S jump. The short in-air twist is enough to land off-axis
## in Pro; a longer one crosses the original crash threshold.
func sketch(value: int, side: float, turn_frames := 16) -> Dictionary:
	var lip := jump_session(0, value)
	var s := game.skier
	var step := 0
	var turn_at := -1
	var touch := -1
	var first_steer := -1
	var contact: Array = []
	var curve := []
	var regained := INF
	var steer := KEY_A if side < 0.0 else KEY_D
	for frame in 600:
		step = charge_on_approach(lip, step)
		if turn_at < 0 and step == 2 and s.airborne:
			key(KEY_RIGHT, true)
			turn_at = frame
		elif turn_at >= 0 and frame == turn_at + turn_frames:
			key(KEY_RIGHT, false)
		game._process(FRAME)
		if touch < 0 and not reports.is_empty():
			touch = frame
			contact = [s.pos, s.vel, s.yaw, s._stagger,
				reports[0].result, reports[0].yaw_err, reports[0].tilt]
			check(s.state != Skier.St.GROUND or not scored.is_empty(), "Missing landing reward report")
			key(steer, true)
		elif touch >= 0 and first_steer < 0 and absf(s._lx) > 0.005:
			first_steer = frame - touch
		if touch >= 0:
			var yaw_change := rad_to_deg(wrapf(s.yaw - float(contact[2]), -PI, PI))
			if report_path != "" and frame - touch <= 20 and not s.is_crashed:
				curve.append([(frame - touch) * FRAME * 1000.0, yaw_change])
			if frame - touch == 12:
				regained = yaw_change
		if s.is_crashed or (touch >= 0 and frame - touch >= 42):
			break
	key(steer, false)
	key(KEY_RIGHT, false)
	check(not contact.is_empty(), "S jump failed to land")
	return {"contact": contact, "first": first_steer, "turned": regained, "crashed": s.is_crashed,
		"curve": curve, "points": game.jumps.points, "tricks": scored.duplicate(true)}


func check_landing() -> void:
	var legacy_left := sketch(LEGACY, -1.0)
	var legacy_right := sketch(LEGACY, 1.0)
	var left := sketch(CURRENT, -1.0)
	var right := sketch(CURRENT, 1.0)
	if left.contact.is_empty() or right.contact.is_empty():
		return
	check(left.contact[4] == "sketchy" and left.contact == right.contact
			and left.contact == legacy_left.contact and left.contact == legacy_right.contact,
			"Initial landing, speed loss, or grade changed")
	check(left.points == right.points and left.points == legacy_left.points and not left.tricks[0].clean,
			"Countersteer removed the sketchy scoring penalty")
	check(legacy_left.turned == legacy_right.turned and legacy_left.first >= 16, "Legacy landing started steering early")
	check(left.first <= 2 and right.first <= 2 and left.turned > 2.0 and right.turned < -2.0,
			"Opposing edges did not help during the same recovery window")
	var legacy_bail := sketch(LEGACY, 1.0, 33)
	var bail := sketch(CURRENT, 1.0, 33)
	check(bail.crashed and legacy_bail.crashed and bail.contact == legacy_bail.contact,
			"A sideways crash was softened")
	if report_path != "":
		evidence.landing = {"before_left": legacy_left.curve, "before_right": legacy_right.curve,
			"after_left": left.curve, "after_right": right.curve, "old_ms": legacy_left.first * FRAME * 1000.0,
			"new_ms": left.first * FRAME * 1000.0, "yaw_error": left.contact[5], "points": left.points}
	print("Sketchy touchdown: steering %.0f → %.0f ms, ±%.1f° after 200 ms, penalty and crash unchanged" %
			[legacy_left.first * FRAME * 1000.0, left.first * FRAME * 1000.0, left.turned])


func hold(action: String, amount: float) -> void:
	if amount > 0.001:
		Input.action_press(action, clampf(amount, 0.0, 1.0))
	else:
		Input.action_release(action)


## Follow the real long-box fork (as in the Park Jam suite), without placing
## the skier on a rail, altering speed, or invoking a private pop function.
func follow_box() -> void:
	var s := game.skier
	var z := s.pos.z
	var lane := 11.0 if z > 263.0 and z < 349.0 else 0.0
	var goal := game.terrain.center_x(z + 13.0) + lane
	var err := wrapf(atan2(goal - s.pos.x, 13.0) - atan2(s.vel.x, s.vel.z), -PI, PI)
	var steer := clampf(-err * 4.5, -1.0, 1.0)
	if s.airborne or z < 270.0:
		steer = 0.0
	elif s.on_rail:
		steer = clampf(-s.rail_bal * 3.0 - s.rail_bal_v, -0.8, 0.8)
	var raw := (0.14 + 0.86 * sqrt(absf(steer))) * signf(steer) if absf(steer) > 0.005 else 0.0
	hold("lower_left", -raw)
	hold("lower_right", raw)
	hold("brake", 1.0 if s.grounded and s.speed > 17.0 and z > 269.0 and z < 409.0 else 0.0)
	hold("grab_l", 1.0 if s.airborne and s.air_t > 0.1 and s.air_t < 0.6 else 0.0)


func jam_snapshot() -> Array:
	var s := game.skier
	return [s.state, s.pos, s.vel, game.jam.points.duplicate(), game.jam.route,
			game.jam.landed.duplicate(), game.score, s.crash_reason]


func box(value: int, side: float, release_at: float, charge := 1.0) -> Dictionary:
	title()
	tap(KEY_K)
	revision(value)
	var s := game.skier
	scored.clear()
	var phase := 0
	var launch: Array = []
	var track := []
	var caught := ""
	for tick in 9000:
		if game.state != Game.State.RACE or s.is_crashed:
			break
		if phase == 0:
			follow_box()
			if s.on_rail and s.rail_t >= 0.18:
				check(s.rails[s.rail_i].name == "long box", "Reached the wrong Park Jam fork")
				phase = 1
				hold("pop", charge)
		elif phase == 1 and s.rail_t < release_at - 0.06:
			follow_box()
		elif phase < 3 and s.rail_t < release_at:
			phase = 2
			hold("lower_left", -side)
			hold("lower_right", side)
		elif phase < 3:
			var departure := s.pos
			var velocity := s.vel
			hold("pop", 0.0)
			game._tick(Game.SUBSTEP)
			launch = [s.pos, s.vel, s.vel - velocity, s.pos.distance_to(departure)]
			if report_path != "":
				track.append([s.pos.z, s.pos.x])
			check(s.airborne, "Pop teleported onto the next rail")
			phase = 3
			hold("lower_left", 0.0)
			hold("lower_right", 0.0)
			continue
		elif phase == 3:
			if report_path != "" and (tick % 8 == 0 or s.grounded):
				track.append([s.pos.z, s.pos.x])
			if s.on_rail:
				if caught == "":
					caught = s.rails[s.rail_i].name
				var balance := clampf(-s.rail_bal * 6.0 - s.rail_bal_v, -1.0, 1.0)
				hold("lower_left", -balance)
				hold("lower_right", balance)
			elif s.grounded:
				break
			else:
				hold("lower_left", 0.0)
				hold("lower_right", 0.0)
		game._tick(Game.SUBSTEP)
	for action in ["pop", "lower_left", "lower_right", "brake", "grab_l"]:
		hold(action, 0.0)
	check(phase == 3 and not launch.is_empty(), "The Box never launched a pop")
	var recording := game._rec
	game._rec = null
	var line := scored.filter(func(info): return info.has("rail"))
	return {"launch": launch, "caught": caught, "end": jam_snapshot(), "replay": recording,
		"line": line, "track": track}


func check_box_replay(run: Dictionary, visible: bool) -> void:
	var recording: Replay = run.replay
	check(recording != null and recording.length > 0, "Missing real Box input recording")
	if recording == null:
		return
	game.start_replay(recording)
	var geometry: Node3D = game.course.get_node("BoxTransfer")
	check(geometry.visible == visible, "Replay used the wrong park geometry")
	for tick in recording.length:
		game._tick(Game.SUBSTEP)
	check(jam_snapshot() == run.end, "Rail playback did not reproduce the line exactly")
	tap(KEY_BACKSPACE)
	check(geometry.visible, "Live Park left the transfer hidden after replay")


func check_transfer() -> void:
	var neutral4 := box(LEGACY, 0.0, 0.74)
	var neutral := box(CURRENT, 0.0, 0.74)
	var earlier := box(CURRENT, 1.0, 0.49)
	var left := box(CURRENT, -1.0, 0.74)
	var weak := box(CURRENT, 1.0, 0.74, 0.40)
	var legacy_right := box(LEGACY, 1.0, 0.74)
	var short := box(CURRENT, 1.0, 0.74, 0.51)
	var right := box(CURRENT, 1.0, 0.74)
	if neutral.launch.is_empty() or right.launch.is_empty():
		return
	check(neutral.launch == neutral4.launch and neutral.end == neutral4.end,
			"The same neutral pop did not take the exact old straight exit")
	for no_transfer in [earlier, left, weak, legacy_right]:
		check(not no_transfer.launch.is_empty() and absf(no_transfer.launch[2].x) < 0.03
				and no_transfer.caught != "transfer rail", "An unintended pop sent the player toward the transfer")
	check(not short.launch.is_empty() and short.launch[2].x < -2.9 and short.caught == ""
			and short.end[0] == Skier.St.GROUND and short.line.size() == 1
			and not short.line[0].rail.get("transferred", false),
			"An actual sideways pop with too little height must miss and settle on the snow")
	check(right.launch[3] < 0.10 and right.launch[2].x < -2.9 and right.launch[2].x > -3.2,
			"The pop should add a bounded side push without moving the player")
	check(right.caught == "transfer rail" and right.end[0] == Skier.St.GROUND
			and right.end[4] == "long box" and right.line.size() == 1
			and right.line[0].rail.transferred and right.line[0].clean,
			"The offset rail did not catch and land as one clean box line")
	if right.line.size() == 1:
		check("rail transfer" in Tricks.describe(right.line[0]).name and right.end[3][1] > neutral.end[3][1],
				"The transfer did not credit the actual added slide")
	if report_path != "":
		var rails := game.terrain.rails
		var end_rail := rails.back() as Dictionary
		var takeoff_box := rails[int(end_rail.transfer_from)]
		evidence.transfer = {"straight": neutral.track, "short": short.track, "catch": right.track,
			"box": [[takeoff_box.a.z, takeoff_box.a.x], [takeoff_box.b.z, takeoff_box.b.x]],
			"rail": [[end_rail.a.z, end_rail.a.x], [end_rail.b.z, end_rail.b.x]],
			"straight_points": neutral.end[3][1], "short_points": short.end[3][1], "catch_points": right.end[3][1]}
	check_box_replay(right, true)
	check_box_replay(legacy_right, false)
	print("Long box: straight exit unchanged; right pop adds %.2f m/s and catches the staggered rail" %
			absf(right.launch[2].x))


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--flow-report="):
			report_path = arg.trim_prefix("--flow-report=")
	# Standalone runs also keep the player's preferences and replays untouched.
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name",
			"Summit Line ski flow QA %d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	root.size = Vector2i(1600, 900)
	root.add_child(game)
	game.set_process(false)
	game.skier.jump_report.connect(func(info: Dictionary): reports.append(info))
	game.skier.trick_done.connect(func(info: Dictionary): scored.append(info))
	await process_frame
	check_grabs()
	check_landing()
	check_transfer()
	if report_path != "" and not failed:
		var out := FileAccess.open(report_path, FileAccess.WRITE)
		check(out != null, "Unable to write the requested report")
		if out != null:
			out.store_string(JSON.stringify(evidence, "  ") + "\n")
			out.close()
	game.free()
	print("Ski flow ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
