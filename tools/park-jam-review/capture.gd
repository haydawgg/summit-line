extends "res://tests/park_jam.gd"
## Only for visual review: ordinary game, actual Park menu, synthetic inputs,
## fixed 240-Hz simulation. No camera overrides, altered geometry or HUD mocks.
const FPS := 20
const STEPS := 240 / FPS
var frames := 0
var saved := 0
var out := ""
var stills_only := false
var got_scorecard := false


func _run() -> void:
	out = OS.get_environment("SUMMIT_JAM_FRAMES")
	if out.is_empty() or DisplayServer.get_name() == "headless":
		push_error("Set SUMMIT_JAM_FRAMES and run on a real or virtual display")
		quit(2)
		return
	# The wrapper sets the private profile *before* Vulkan initializes.
	# Changing the user directory here breaks the already-open shader cache.
	var profile := OS.get_environment("SUMMIT_JAM_PROFILE")
	stills_only = OS.get_environment("SUMMIT_JAM_STILLS") == "1"
	if profile.length() < 2 or not ProjectSettings.globalize_path("user://").begins_with(profile + "/"):
		push_error("Use capture.sh so Godot starts in a private profile")
		quit(2)
		return
	root.add_child(game)
	game.set_process(false)
	await process_frame
	await frame_post_drawn()
	for i in FPS:
		await capture_frame(0)
	key(KEY_K)
	check(game.jam.active, "K did not enter Park Jam")
	while game.state == Game.State.RACE and frames < FPS * 38:
		await capture_frame(1)
	check(game.jam.reason == "LINE COMPLETE" and game.jam.route == "long box" and game.jam.points.all(func(p): return p > 0),
			"Expected a genuine completed three-feature line, got " + str(game.jam.points))
	print("LIVE_JAM_CAPTURE ticks=", game._run_tick, " time=", game.race_time,
			" points=", game.jam.points, " route=", game.jam.route)
	for i in 3 * FPS:
		await capture_frame(2)
	# A second, genuine line supplies a still of the prior-best comparison.
	# Keep the continuous movie strictly the first route, with no time jumps.
	key(KEY_R)
	for i in 9000:
		if game.state != Game.State.RACE:
			break
		steer(-10.0)
		game._process(Game.SUBSTEP)
	check(game.jam.reason == "LINE COMPLETE" and game.jam.route == "down rail"
			and game.jam.reference_route == "long box", "Second route did not compare against the first")
	game._process(0.0)
	await process_frame
	await frame_post_drawn()
	check(root.get_texture().get_image().save_jpg(out.path_join("forks.jpg"), 0.94) == OK, "Missing fork comparison")
	game.queue_free()
	await process_frame
	await process_frame
	print("NATIVE_JAM_FRAMES ", saved, " of ", frames, " simulated; plus a separate fork scorecard")
	quit(1 if failed else 0)


func frame_post_drawn() -> void:
	await RenderingServer.frame_post_draw


func capture_frame(phase: int) -> void:
	# The synthetic driver samples every physics tick, as in the headless suite.
	for step in STEPS:
		if phase == 1 and game.state == Game.State.RACE:
			steer(11.0)
		game._process(Game.SUBSTEP)
	if stills_only and frames not in [10, 170] and (phase != 2 or got_scorecard):
		frames += 1
		return
	if phase == 2:
		got_scorecard = true
	await process_frame
	await frame_post_drawn()
	var img := root.get_texture().get_image()
	if img == null or img.is_empty() or img.save_jpg(out.path_join("frame-%04d.jpg" % frames), 0.9) != OK:
		push_error("Could not capture the real game viewport")
		quit(2)
		return
	saved += 1
	frames += 1
