extends SceneTree
## godot --headless --path ski_game --script res://tests/sound_feedback.gd
## Exercise the actual synth, which normally skips device setup in headless mode.

var failed := false


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _render(load_side: float, skid: float, grounded := true, crashed := false) -> PackedVector2Array:
	var fx := Sfx.new()
	fx._noise.seed = 314159
	var samples := fx._render_bed(11025, 24.0, grounded, skid, load_side, crashed)
	fx.free()
	return samples


# Mean signal power and first-difference power (a proxy for brightness).
func _power(samples: PackedVector2Array, start: int, end: int) -> Vector2:
	var total := Vector2.ZERO
	for i in range(start, end):
		total.x += samples[i].length_squared()
		total.y += (samples[i] - samples[i - 1]).length_squared()
	return total / float(end - start)


func _initialize() -> void:
	var straight := _render(0.0, 0.0)
	var left := _render(24.0, 0.0)
	var right := _render(-24.0, 0.0)
	var skid := _render(24.0, 1.0)
	var air := _render(24.0, 1.0, false)
	_check(air == _render(24.0, 1.0, true, true), "A crash must silence ski contact like airtime")
	var sides := Vector2.ZERO
	for i in left.size():
		sides += left[i] * left[i]
		if left[i] != Vector2(right[i].y, right[i].x) or straight[i].x != straight[i].y:
			_check(false, "A turn should mirror stereo pressure; straight skis should be centred")
			break
	_check(sides.y > sides.x * 1.15, "Outside ski should carry more load in a left turn")

	var glide := _power(straight, 6000, 11025)
	var edge := _power(left, 6000, 11025)
	var slide := _power(skid, 6000, 11025)
	_check(glide.y > _power(air, 6000, 11025).y * 2.0, "Glide and air sound alike")
	_check(edge.y > glide.y * 2.0, "A loaded edge should cut brighter than a flat ski")
	_check(slide.x > edge.x and slide.y / slide.x < edge.y / edge.x,
			"A skid should gain body, not just amplify the edge")
	_check(_power(skid, 200, 1200).y > slide.y * 1.3, "Missing breakaway spray")

	# A small output block should stay responsive; a large one must not
	# exhaust the queued audio before the next frame.
	var fx := Sfx.new()
	fx._capacity = 4095
	var fast := fx._queue_target(1.0 / 60.0, 512.0 / 44100.0)
	var slow := fx._queue_target(1.0 / 60.0, 4096.0 / 44100.0)
	_check(fast > 512 and fast < 0.08 * Sfx.RATE, "Excessive contact lag with a small mix block")
	_check(slow >= 2048 and slow <= fx._capacity, "Large driver block could underrun")
	_check(fx._queue_target(0.25, 0.1) == fx._capacity, "Never exceed generator capacity")
	fx._noise.seed = 42
	for sample in fx._render_bed(22050, 45.0, true, 1.0, -24.0, false):
		if not sample.is_finite() or maxf(absf(sample.x), absf(sample.y)) >= 1.0:
			_check(false, "Full-speed skid exceeded stereo headroom")
			break
	fx.free()
	print("Summit Line sound feedback ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
