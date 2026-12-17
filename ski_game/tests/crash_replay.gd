extends SceneTree
## Run with godot --headless --path ski_game --script res://tests/crash_replay.gd

const Game = preload("res://scripts/main.gd")
var game := Game.new()
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.add_child(game)
	game.set_process(false)
	for jump in [false, true]:
		var reference := _play(jump, 30)
		for hz in [60, 144]:
			if _play(jump, hz) != reference:
				push_error("%s ragdoll changed at %d Hz" % ["Landing" if jump else "Fence", hz])
				failed = true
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
