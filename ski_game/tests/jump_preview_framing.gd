extends SceneTree
## Launch through the real Park title and keep one picker open while resizing.
## Run with: godot --headless --path ski_game --script res://tests/jump_preview_framing.gd
const Game = preload("res://scripts/main.gd")
var game: Game = preload("res://main.tscn").instantiate()
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error(what)


func _tap(code: Key) -> void:
	for down in [true, false]:
		var key := InputEventKey.new()
		key.physical_keycode = code
		key.pressed = down
		Input.parse_input_event(key)
		Input.flush_buffered_events()


func _check_pins() -> void:
	var view := root.get_visible_rect().size
	var card := game.jump_card
	var context := "%s at %s (%s, %.0f%%)" % [JumpSession.SIZES[game.jumps.selected], root.size, view,
			100.0 * root.content_scale_factor]
	var panel := Rect2(card.position, Vector2(JumpCard.WIDTH, JumpCard.PANEL_HEIGHT))
	_check(root.get_visible_rect().encloses(panel), context + ": picker extends past the viewport")
	for point: Vector3 in [card._lip, card._end]:
		var pixel := game.cam.unproject_position(point)
		_check(not panel.has_point(pixel), context + ": marker hidden behind picker")
		_check(not game.cam.is_position_behind(point), context + ": marker behind camera")
		_check(pixel.x >= 80.0 and pixel.x <= view.x - 80.0,
				context + ": world marker outside readable frame at " + str(pixel))
		_check(pixel.y >= 145.0 and pixel.y <= view.y - 15.0,
				context + ": vertical marker or caption clipped")
	var lip := game.cam.unproject_position(card._lip) - card.position
	var end := game.cam.unproject_position(card._end) - card.position
	_check_labels(lip, end, panel, context)
	_check(game.cam.current and game.cam.mode == ChaseCam.Mode.FIXED, context + ": preview lost camera")


func _check_labels(lip: Vector2, end: Vector2, panel: Rect2, context: String) -> void:
	var card := game.jump_card
	var first := Rect2()
	for top in card._pin_tops(lip, end):
		var caption := Rect2(card.position + top - Vector2(JumpCard.PIN_WIDTH * 0.5, JumpCard.PIN_HEIGHT),
				Vector2(JumpCard.PIN_WIDTH, JumpCard.PIN_HEIGHT))
		_check(root.get_visible_rect().encloses(caption), context + ": caption off-screen " + str(caption))
		_check(not panel.intersects(caption), context + ": caption intersects picker")
		_check(not first.intersects(caption), context + ": captions overlap")
		first = caption


func _run() -> void:
	root.size = Vector2i(960, 540)
	root.add_child(game)
	game.set_process(false)
	await process_frame
	_tap(KEY_J)
	_tap(KEY_LEFT)
	_check(game.jumps.picking and game.jumps.selected == 3, "Park → J → Left did not open XL")
	var wide_eye := game.cam.global_position
	for ui_scale in Game.UI_SCALES:
		root.content_scale_factor = ui_scale
		for size: Vector2i in [Vector2i(800, 900), Vector2i(640, 900), Vector2i(1024, 768),
				Vector2i(960, 540)]:
			root.size = size
			await process_frame
			# The already-selected XL must reframe even without a new selection.
			for i in 4:
				_check_pins()
				_tap(KEY_RIGHT)
	root.content_scale_factor = 1.0
	await process_frame
	_check(game.cam.global_position.is_equal_approx(wide_eye), "Returning widescreen changed authored shot")
	# An embedded/special window can use a smaller logical space than the
	# game's normal expanding 1600x900 canvas. Keep annotations above the card.
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	for width in [640, 280]:
		root.size = Vector2i(width, 900)
		await process_frame
		_check_labels(Vector2(100,300), Vector2(190,320),
				Rect2(game.jump_card.position, Vector2(JumpCard.WIDTH, JumpCard.PANEL_HEIGHT)), str(width))
	_tap(KEY_ENTER)
	_check(game.jumps.active and not game.jumps.picking and game.cam.mode == ChaseCam.Mode.CHASE,
			"Drop in did not restore normal chase")
	game.free()
	print("Jump preview framing ", "passed" if failures == 0 else "FAILED (%d)" % failures)
	quit(0 if failures == 0 else 1)
