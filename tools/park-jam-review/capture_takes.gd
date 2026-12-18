extends "res://tests/park_jam.gd"
## The same driver runs against both builds; no UI data or scores are injected.
const FPS := 12
var out := ""
var frame := 0


func _run() -> void:
	out = OS.get_environment("SUMMIT_JAM_FRAMES")
	var profile := OS.get_environment("XDG_DATA_HOME")
	if out.is_empty() or DisplayServer.get_name() == "headless" or profile.is_empty() \
			or not ProjectSettings.globalize_path("user://").begins_with(profile + "/"):
		push_error("Use capture_takes.sh with a display and isolated profile")
		quit(2)
		return
	root.add_child(game)
	game.set_process(false)
	await process_frame
	key(KEY_K)
	# Ski three genuine attempts. The first wins; the last misses the fork.
	for lane in [11.0, -10.0, 0.0]:
		fast_ride(lane)
		if game.jam.attempt < 3:
			pad(JOY_BUTTON_Y)
	check(game.jam.attempt == 3 and ParkJam.total(game.jam.points) == 659, "Unmatched final line")
	await shot("final")
	await frames(16)
	pad(JOY_BUTTON_DPAD_RIGHT)
	await shot("selection")
	await frames(20)
	pad(JOY_BUTTON_LEFT_STICK)
	if game._play == null:
		push_error("L3 failed to start playback")
		quit(2)
		return
	var attempt := int(game._play.header.jam_attempt)
	var expected := OS.get_environment("SUMMIT_JAM_EXPECT_TAKE").to_int()
	check(attempt == expected, "Wrong replay target: %s instead of %s" % [attempt, expected])
	await frames(12)
	# Cut ahead through ordinary recorded inputs, first to the fork, then to
	# the scorecard. The final movie labels the cuts rather than implying real time.
	while game.race_time < 7.0 and game.state == Game.State.RACE:
		game._process(Game.SUBSTEP)
	await frames(24)
	fast_ride(0.0, true)
	await shot("replay-result")
	await frames(18)
	print("TAKE_REVIEW_CAPTURE selected R", attempt, " finished ", game.jam.points,
			" total=", ParkJam.total(game.jam.points), " frames=", frame)
	check(ParkJam.total(game.jam.points) == (1200 if expected == 1 else 659), "Wrong replayed score")
	game.queue_free()
	await process_frame
	await process_frame
	quit(1 if failed else 0)


func fast_ride(lane: float, watch := false) -> void:
	for i in 9000:
		if game.state != Game.State.RACE:
			break
		if not watch:
			steer(lane)
		game._process(Game.SUBSTEP)
	for action in ["lower_left", "lower_right", "brake", "pop", "grab_l"]:
		Input.action_release(action)
	check(game.state == Game.State.FINISHED, "Did not finish the take")


func shot(stem: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	check(img != null and not img.is_empty() and img.save_jpg(out.path_join(stem + ".jpg"), 0.93) == OK,
			"Could not write native Park Jam frame: " + stem)


func frames(count: int) -> void:
	for i in count:
		for step in int(240 / FPS):
			game._process(Game.SUBSTEP)
		await shot("frame-%04d" % frame)
		frame += 1
