extends SceneTree
## Deterministic real-renderer A/B. From this PR's repo root:
##   probe="$PWD/tools/snow_wake_probe.gd"
##   mkdir -p /tmp/wake-before /tmp/wake-after
##   WAKE_PROOF_OUT=/tmp/wake-before godot --path /path/to/base/ski_game --resolution 512x288 --script "$probe"
##   WAKE_PROOF_OUT=/tmp/wake-after godot --path ski_game --resolution 512x288 --script "$probe"
##   diff -qr /tmp/wake-before /tmp/wake-after
## Use the same renderer and Godot version in both runs. WAKE_TIMING=1 instead
## reports CPU microseconds per emission; it does not measure game FPS.

const Wake := preload("res://scripts/snow_wake.gd")


func _initialize() -> void:
	_boot.call_deferred()


func _boot() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.055, 0.09, 0.14)
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	root.add_child(world_env)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.position = Vector3(2.8, 1.6, 3.4)
	cam.look_at(Vector3(0.0, 0.25, -0.7), Vector3.UP)
	cam.current = true
	var w := Wake.new()
	root.add_child(w)
	# Wait for the exact seeded procedural texture before collecting comparisons.
	var grain: NoiseTexture2D = w._material.get_shader_parameter("grain")
	while grain.get_image() == null:
		await process_frame
	for k in 3:
		await RenderingServer.frame_post_draw
	if OS.get_environment("WAKE_TIMING") == "1":
		var samples: Array[float] = []
		for k in 10:
			var begin := Time.get_ticks_usec()
			for j in 3200:
				var t := float(k * 3200 + j) / 60.0
				w.sample(t, Vector3(0.0, 0.0, j * 0.002), Basis.IDENTITY, Vector3(3.0, 0.0, 18.0), 0.7, 0.22)
			var us := float(Time.get_ticks_usec() - begin) / 3200.0
			if k >= 2:
				samples.append(us)
			await RenderingServer.frame_post_draw
		print("FX_TIMING_US ", samples)
		quit()
		return
	var out := OS.get_environment("WAKE_PROOF_OUT")
	if out.is_empty() or not DirAccess.dir_exists_absolute(out):
		push_error("Set WAKE_PROOF_OUT to an existing output directory.")
		quit(1)
		return
	var ticks := [0, 1, 3, 7, 21, 31, 39, 40, 41, 58, 61, 77, 95, 96, 101]
	for tick in 102:
		var t := float(tick) / 60.0
		var phase := 0.15 * tick
		if tick <= 59 or tick >= 96:
			var ori := Vector3(sin(phase) * 0.58, 0.03 + 0.12 * cos(phase), -0.015 * tick)
			var b := Basis(Vector3.UP, 0.48 * sin(phase))
			var vel := b * Vector3(3.0 * cos(phase), 0.0, -16.0 if floori(float(tick) / 15.0) % 2 == 1 else 16.0)
			w.sample(t, ori, b, vel, sin(phase) * 0.8, 0.22)
		w.draw_at(t + 0.006)
		if tick in ticks:
			await RenderingServer.frame_post_draw
			var image := root.get_texture().get_image()
			if image.save_png(out.path_join("tick-%03d.png" % tick)) != OK:
				quit(1)
				return
			print("WAKE_FRAME: ", tick)
	w.free()
	quit()
