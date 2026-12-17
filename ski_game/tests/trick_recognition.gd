extends SceneTree
## Godot --headless --path ski_game --script res://tests/trick_recognition.gd

# Use the real first park jump and scoring. Only the rider's mid-air stick
# and bumper samples vary. A 144-tick grip lasts 0.6s at 240 Hz.
class Rider extends "res://scripts/main.gd":
	var trial := ""
	var hand := 1

	func _autopilot_air() -> void:
		var t := roundi(skier.air_t / SUBSTEP) - 48
		if t < 0 or (t >= 144 and trial != "touchdown"):
			return
		if trial == "release" and t in [72, 73]:
			return
		if trial == "short" and (t == 59 or t >= 119):
			return  # Two separate 59-tick holds must not combine.
		if trial == "minimum" and t >= 60:
			return
		skier.in_grab_l = hand == -1
		skier.in_grab_r = hand == 1
		skier.in_lx = -hand * 0.66
		skier.in_ly = 0.66
		match trial:
			"waver":
				skier.in_lx = -hand * (0.54 if t % 16 < 8 else 0.46)
				skier.in_ly = 0.54 if t % 12 < 6 else 0.46
			"twitch":
				if t in [72, 73]:
					skier.in_ly = 0.47
			"blunt":
				if t >= 72:
					skier.in_ly = -0.66
			"truck":
				if t >= 72:
					skier.in_grab_l = true
					skier.in_grab_r = true
			"transfer":
				if t >= 72:
					skier.in_grab_l = hand == 1
					skier.in_grab_r = hand == -1
					skier.in_lx = hand * 0.46
					skier.in_ly = 0.46


var failed := false
var game := Rider.new()
var recorded: Replay


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error("%s (hand %d, %s)" % [message, game.hand, game.trial])
		failed = true


func _jump(trial: String, expected: String, replay: Replay = null, revision := 0) -> int:
	game.jump_log.clear()
	game.trial = trial
	if replay == null:
		game._reset_run()
		# Generate the legacy approach with its own steering and braking.
		if revision > 0:
			game.skier.physics_revision = revision
			game.skier.legacy_brake = revision < 2
		game._go()
	else:
		game.start_replay(replay)
	for i in 12 * 240:
		game._tick(game.SUBSTEP)
		if not game.jump_log.is_empty():
			break
	if replay == null:
		recorded = game._rec
	game._rec = null  # Do not overwrite the player's last replay.
	_check(game.skier.grounded and game.best_trick == expected, "Expected %s, got %s" % [expected, game.best_trick])
	if not game.jump_log.is_empty():
		_check(game.jump_log.back().held_grab == (trial == "touchdown"), "Incorrect grab state at touchdown")
	return game.best_trick_pts


func _run() -> void:
	root.add_child(game)
	game.set_process(false)
	game.assist = 0
	game.skier.assist = 0
	game.autopilot = true
	for hand in [-1, 1]:
		game.hand = hand
		var steady := _jump("steady", "Japan")
		_check(_jump("waver", "Japan") == steady, "Diagonal drift lost points")
		_check(_jump("twitch", "Japan") == steady, "Two-tick flick earned extra points")
		_check(_jump("twitch", "Japan", recorded) == steady, "New replay changed points")
		for revision in [1, 2]:
			var legacy := _jump("twitch", "Japan / Japan", null, revision)
			if revision == 1:
				recorded.header.erase("physics")
			_check(_jump("twitch", "Japan / Japan", recorded) == legacy, "Old replay changed")
		_check(_jump("release", "Japan") == steady - 2, "Re-grab should count only actual held time")
		for pair in [["blunt", "Blunt"], ["truck", "Truck Driver"], ["transfer", "Safety"]]:
			_check(_jump(pair[0], "Japan / " + pair[1]) == steady + 150, "Lost second distinct grip")
		_jump("short", "Straight Air")
		_jump("minimum", "Japan")
		_jump("touchdown", "Japan")
	game.free()
	print("Trick recognition ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
