extends SceneTree
## Capture the actual chase view of a saved run. Fixed game time, not a benchmark:
## getting viewport pixels back from the renderer adds overhead to every frame.
const FPS := 24
const FRAMES := 120
const WARMUP := 8

func _initialize() -> void:
	_capture.call_deferred()

func _capture() -> void:
	var output := OS.get_environment("SUMMIT_CAPTURE_DIR")
	if output.is_empty() or DisplayServer.get_name() == "headless" or RenderingServer.get_current_rendering_method() != "forward_plus":
		push_error("This tool needs a real Forward+ window and SUMMIT_CAPTURE_DIR.")
		quit(2)
		return
	seed(2026)
	var scene := load("res://main.tscn") as PackedScene
	var game := scene.instantiate() as SummitGame
	root.add_child(game)
	current_scene = game
	game.set_process(false)
	var expected_quality := int(OS.get_environment("SUMMIT_CAPTURE_QUALITY")) if OS.has_environment("SUMMIT_CAPTURE_QUALITY") else 2
	if game._play == null or game.quality != expected_quality or game._play.length < FRAMES * 10:
		push_error("Pass a five-second or longer --replay and the requested quality preset.")
		quit(2)
		return
	# The seeded noise textures generate on worker threads. Don't start a clip
	# with the material still showing its loading fallback.
	var textures := [game.noise_tex, game.cloud_tex, game.snow_mat.get_shader_parameter("normal_fine"), game.snow_mat.get_shader_parameter("normal_mid")]
	for texture: NoiseTexture2D in textures:
		if texture != null and texture.get_image() == null:
			await texture.changed
	for i in WARMUP:
		await RenderingServer.frame_post_draw
	var rows := PackedStringArray()
	var calls := PackedInt32Array()
	var tris := PackedInt32Array()
	for i in FRAMES:
		game._process(1.0 / float(FPS))
		await RenderingServer.frame_post_draw
		if game._play == null or game._run_tick != (i + 1) * 10 or not game.cam.current:
			push_error("Lost the replay, chase view or fixed simulation ticks.")
			quit(2)
			return
		var img := root.get_texture().get_image()
		if img == null or img.is_empty() or img.save_jpg(output.path_join("frame-%03d.jpg" % i), 0.96) != OK:
			push_error("Could not save the rendered gameplay frame.")
			quit(2)
			return
		if i == 48 and img.save_png(output.path_join("still.png")) != OK:
			quit(2)
			return
		var pos := game.skier.pos
		rows.append("%d|%s|%s|%.7f|%d|%d|%d" % [game._run_tick, pos, game.cam.global_transform, game.cam.fov, game.gates_passed, game.score, game.next_gate])
		calls.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		tris.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	var state := FileAccess.open(output.path_join("states.txt"), FileAccess.WRITE)
	if state == null:
		quit(2)
		return
	state.store_string("\n".join(rows) + "\n")
	state.close()
	calls.sort()
	tris.sort()
	if calls[FRAMES / 2] <= 0 or tris[FRAMES / 2] <= 0:
		push_error("No drawn scene.")
		quit(2)
		return
	var meta := {"size":str(root.size), "fps_of_clip":FPS, "mode":int(game.mode), "frames":FRAMES,
		"quality":game.quality, "renderer":RenderingServer.get_current_rendering_method(),
		"device":RenderingServer.get_video_adapter_name(), "median_draw_calls":calls[FRAMES / 2],
		"median_rendered_primitives":tris[FRAMES / 2], "last_tick":game._run_tick}
	var metrics := FileAccess.open(output.path_join("render.json"), FileAccess.WRITE)
	if metrics == null:
		quit(2)
		return
	metrics.store_line(JSON.stringify(meta))
	metrics.close()
	print("VISUAL_REVIEW ", JSON.stringify(meta))
	quit()
