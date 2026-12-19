extends SceneTree
## Run with godot --headless --path ski_game --script res://tests/crash_replay.gd

const Game = preload("res://scripts/main.gd")
var game := Game.new()
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1600, 900)
	root.add_child(game)
	game.set_process(false)
	for jump in [false, true]:
		var reference := _play(jump, 30)
		for hz in [60, 144]:
			if _play(jump, hz) != reference:
				push_error("%s ragdoll changed at %d Hz" % ["Landing" if jump else "Fence", hz])
				failed = true
	_legacy_pose_crash("spin", 316, Vector3(-0.209266, 0.190649, -0.099304), false)
	_legacy_pose_crash("fence", 188, Vector3(-0.000183, -0.100073, 0.282822), false)
	_legacy_pose_crash("late pop", 784, Vector3(0.063686, 0.247078, 0.157791), true)
	game.free()
	print("Crash replay ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)


func _play(jump: bool, hz: int) -> Array:
	# Coast into a hard landing or a fence. Build a fresh replay in memory
	# so the test doesn't overwrite the player's last run.
	var z := 408.0 if jump else 25.0
	var lane := 0.0 if jump else game.terrain.half_width(z) - 3.5
	var yaw := atan2(game.terrain.center_slope(z), 1.0) if jump else 1.15
	var neutral := PackedFloat64Array()
	neutral.resize(Replay.CHANNELS)
	var start := [game.terrain.course_point(z, lane), yaw, 22.0 if jump else 18.0, false, neutral]
	var replay := Replay.new()
	replay.header = {"mode": Game.Mode.PARK, "physics": 4, "assist": 0, "spawn_i": 3,
			"spawn_switch": false, "checkpoint_z": 25.0, "next_gate": 0, "start": start}
	replay.length = roundi(7.0 / Game.SUBSTEP)
	replay.ticks.append(0)
	replay.values = neutral
	game.start_replay(replay)
	var s := game.skier
	var snapshots := []
	for i in (11 if jump else 4) * hz / 2:
		game._process(1.0 / hz)
		if (i + 1) * 2 % hz == 0 and s.is_crashed:
			snapshots.append([game._run_tick, s.rag_p.duplicate(), s.rag_prev.duplicate()])
	if snapshots.size() < 3:
		push_error("Missing sustained crash at %d Hz" % hz)
		failed = true
	return snapshots



## Before revision 4, the last drawn elbow plane was part of the physics
## crash seed. These are revision-3 cases recorded on main before the new
## jump presentation. Compare the existing elbow vectors at impact without
## depending on far-downhill world coordinates or a whole-ragdoll golden.
func _legacy_pose_crash(kind: String, expected_tick: int, elbow: Vector3, left: bool) -> void:
	var z := 25.0
	var speed := 18.0
	var lane := 0.0
	var yaw := atan2(game.terrain.center_slope(z), 1.0)
	var release := 95
	if kind == "fence":
		lane = game.terrain.half_width(z) - 8.5
		yaw = 1.10
		release = 65
	elif kind == "late pop":
		z = float(game.terrain.features[0].lip) - 10.0
		speed = 19.0
		yaw = atan2(game.terrain.center_slope(z), 1.0)
		release = 145
	var neutral := PackedFloat64Array()
	neutral.resize(Replay.CHANNELS)
	var held := neutral.duplicate()
	held[2] = 0.0 if kind == "late pop" else 1.0  # upper-body wind-up
	held[4] = 1.0  # pop
	var r := Replay.new()
	r.header = {"mode": Game.Mode.PARK, "physics": 3, "assist": 0, "spawn_i": 3,
			"spawn_switch": false, "checkpoint_z": z, "next_gate": 0,
			"start": [game.terrain.course_point(z, lane), yaw, speed, false, neutral]}
	r.ticks = PackedInt32Array([0, release])
	r.values = held
	r.values.append_array(neutral)
	r.length = 2000
	game.start_replay(r)
	var s := game.skier
	for frame in 230:
		game._process(1.0 / 60.0)
		if s.is_crashed:
			var shoulder := Skier.R_SH_L if left else Skier.R_SH_R
			var joint := Skier.R_EL_L if left else Skier.R_EL_R
			var arm := s.rag_p[joint] - s.rag_p[shoulder]
			if game._run_tick == expected_tick and arm.distance_to(elbow) < 0.0012:
				return
			break
	push_error("Revision-3 %s no longer reaches its original crash pose" % kind)
	failed = true
