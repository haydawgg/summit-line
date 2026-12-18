extends SceneTree
## A rendered Park/Race run. --fixed-fps fixes simulation deltas, NOT the timer.
## Measure steady-state wall time between draws (no screenshot or disk I/O in the window).
## Use tools/compare-frame-profile.py to compare two working trees.

var game: SummitGame
var warmup := 120
var frames := 360
var draw := 0
var previous_usec := 0
var durations := PackedInt64Array()
var calls := PackedInt32Array()
var primitives := PackedInt32Array()
var first_state := {}
var capture := ""
var treatment := "stock"
var expected_quality := 2
var expected_adapter := ""
var mist: Node3D


func _initialize() -> void:
	_start.call_deferred()


func _start() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--expect-adapter="):
			expected_adapter = arg.trim_prefix("--expect-adapter=")
		elif arg.begins_with("--profile-treatment="):
			treatment = arg.trim_prefix("--profile-treatment=")
		elif arg.begins_with("--quality="):
			expected_quality = int(arg.get_slice("=", 1))
		elif arg.begins_with("--warmup="):
			warmup = maxi(1, int(arg.get_slice("=", 1)))
		elif arg.begins_with("--samples="):
			frames = maxi(1, int(arg.get_slice("=", 1)))
		elif arg.begins_with("--snapshot="):
			capture = arg.trim_prefix("--snapshot=")
	if DisplayServer.get_name() == "headless" or RenderingServer.get_current_rendering_method() != "forward_plus":
		push_error("Use a real window with the Forward+ renderer; a headless run does not measure FPS.")
		quit(2)
		return
	var adapter := RenderingServer.get_video_adapter_name()
	if not expected_adapter.is_empty() and adapter.findn(expected_adapter) < 0:
		push_error("Expected adapter containing '%s', got '%s'." % [expected_adapter, adapter])
		quit(2)
		return
	seed(2026)
	durations.resize(frames)
	calls.resize(frames)
	primitives.resize(frames)
	var scene := load("res://main.tscn") as PackedScene
	game = scene.instantiate() as SummitGame
	root.add_child(game)
	current_scene = game
	# Some older art baselines predate the separate valley mist node.
	mist = game.get("valley_mist") as Node3D
	if not game.autopilot or game.quality != expected_quality:
		push_error("Expected an autoplay run with the requested quality preset.")
		quit(2)
		return
	# These overrides are diagnostic only. They never touch the player's settings.
	if treatment not in ["stock", "fxaa", "atlas-2048", "fixed-penumbra", "combined",
			"range-240", "two-cascades", "near-shadows", "no-ssao", "low-ssao", "no-glow", "no-mist", "near-no-ssao"]:
		push_error("Unknown profile treatment: " + treatment)
		quit(2)
		return
	if treatment in ["fxaa", "combined"]:
		root.msaa_3d = Viewport.MSAA_DISABLED
		root.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	if treatment in ["atlas-2048", "combined", "near-shadows", "near-no-ssao"]:
		RenderingServer.directional_shadow_atlas_set_size(2048, true)
	if treatment in ["fixed-penumbra", "combined"]:
		# Keep filtered directional shadows and all cascades; disable variable penumbra only.
		game.sun.light_angular_distance = 0.0
	if treatment in ["range-240", "near-shadows", "near-no-ssao"]:
		game.sun.directional_shadow_max_distance = 240.0
	if treatment in ["two-cascades", "near-shadows", "near-no-ssao"]:
		game.sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		# A four-cascade 3% split is unsuitable for two maps: keep the skier and
		# nearby features in the first map instead of switching at 7–11 metres.
		game.sun.directional_shadow_split_1 = 0.15
	if treatment in ["no-ssao", "near-no-ssao"]:
		game.env.ssao_enabled = false
	if treatment == "low-ssao":
		RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_LOW, true, 0.5, 2, 50.0, 300.0)
	if treatment == "no-glow":
		game.env.glow_enabled = false
	if treatment == "no-mist":
		if mist == null:
			push_error("This revision has no valley mist to disable.")
			quit(2)
			return
		mist.visible = false
	RenderingServer.frame_post_draw.connect(_on_draw)


func _state() -> Dictionary:
	return {
		"tick": game._run_tick, "state": int(game.state), "mode": int(game.mode),
		"rider": Array(PackedFloat32Array([game.skier.pos.x, game.skier.pos.y, game.skier.pos.z])),
		"cam": str(game.cam.global_transform), "fov": game.cam.fov,
		"speed": game.skier.speed, "gates": game.gates_passed, "score": game.score
	}


func _on_draw() -> void:
	draw += 1
	if draw == 1:
		print("Profile warm-up: ", warmup, " frames on ", RenderingServer.get_video_adapter_name())
	if draw < warmup:
		return
	if draw == warmup:
		print("Profile sample: ", frames, " frames, ", root.size)
		first_state = _state()
		previous_usec = Time.get_ticks_usec()
		return
	var now := Time.get_ticks_usec()
	var i := draw - warmup - 1
	durations[i] = now - previous_usec
	previous_usec = now
	calls[i] = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	primitives[i] = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	if i + 1 < frames:
		return
	RenderingServer.frame_post_draw.disconnect(_on_draw)
	var result := {
		"frame_us": Array(durations), "draw_calls": Array(calls), "primitives": Array(primitives),
		"start": first_state, "end": _state(), "warmup": warmup, "samples": frames,
		"size": str(root.size), "quality": game.quality, "msaa": int(root.msaa_3d),
		"ssao": game.env.ssao_enabled, "glow": game.env.glow_enabled, "treatment": treatment,
		"screen_aa": int(root.screen_space_aa), "sun_angle": game.sun.light_angular_distance,
		"sun_shadow_mode": int(game.sun.directional_shadow_mode),
		"sun_split_1": game.sun.directional_shadow_split_1,
		"sun_shadow_m": game.sun.directional_shadow_max_distance, "mist": mist.visible if mist != null else null,
		"renderer": RenderingServer.get_current_rendering_method(), "gpu": RenderingServer.get_video_adapter_name(),
		"godot": Engine.get_version_info().string, "vsync_mode": int(DisplayServer.window_get_vsync_mode())
	}
	if capture != "":
		var image := root.get_texture().get_image()
		if image == null or image.is_empty() or image.save_png(capture) != OK:
			push_error("Could not save requested snapshot to " + capture)
			quit(2)
			return
	print("SUMMIT_PROFILE ", JSON.stringify(result))
	quit()
