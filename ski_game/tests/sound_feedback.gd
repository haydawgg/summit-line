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


func _rider_samples(s: Skier) -> PackedVector2Array:
	var fx := Sfx.new()
	fx._noise.seed = 314159
	var samples := fx._render_rider(11025, s)
	fx.free()
	return samples


func _rail_contact() -> void:
	var s := Skier.new()
	s.rails = Terrain.new(true).rails
	s.speed = 8.0
	s.state = Skier.St.AIR
	var air := _rider_samples(s)
	s.state = Skier.St.RAIL
	var box := s.rails.find_custom(func(r): return r.kind == "box")
	var kink := s.rails.find_custom(func(r): return r.has("next"))
	if box < 0 or kink < 0:
		_check(false, "Missing park box or kink rail")
		s.free()
		return
	s.rail_i = box
	var deck := _power(_rider_samples(s), 5000, 11025)
	s.rail_i = kink
	var tube := _rider_samples(s)
	var steel := _power(tube, 5000, 11025)
	_check(minf(deck.x, steel.x) > _power(air, 5000, 11025).x * 2.0, "Rail or box sounds like airtime")
	_check(steel.y / steel.x > 1.5 * deck.y / deck.x, "Steel should ring brighter than the box deck")
	_check(_power(tube, 100, 700).x > steel.x * 2.0, "Missing mount knock")

	# Crossing the actual kink should not retrigger the attack. On exit
	# the resonator must fade to the same wind as an uninterrupted flight.
	var fx := Sfx.new()
	fx._noise.seed = 314159
	var split := fx._render_rider(4000, s)
	s.rail_i = s.rails[s.rail_i].next
	split.append_array(fx._render_rider(3025, s))
	_check(split == tube.slice(0, 7025), "Kink or audio block boundary reset the grind")
	s.state = Skier.St.AIR
	var tail := fx._render_rider(4000, s)
	_check(tail.slice(2000) == air.slice(9025), "Grinding persisted in the air")
	fx.free()

	s.state = Skier.St.RAIL
	s.rail_bal = 0.8 * Skier.RAIL_BALANCE_LIMIT
	var right := _rider_samples(s)
	s.rail_bal *= -1.0
	var left := _rider_samples(s)
	var sides := Vector2.ZERO
	for i in right.size():
		sides += right[i] * right[i]
		if right[i] != Vector2(left[i].y, left[i].x):
			_check(false, "Balance drift did not mirror the grind")
			break
	_check(sides.y > sides.x * 2.0, "Grinding should shift toward the leaning side")
	_check(_power(right, 5000, 11025).y > steel.y * 2.0, "Missing grit near balance limit")
	s.speed = 45.0
	for sample in _rider_samples(s):
		if not sample.is_finite() or maxf(absf(sample.x), absf(sample.y)) >= 1.0:
			_check(false, "High-speed rail exceeded stereo headroom")
			break
	s.speed = 0.0
	var stopped := _rider_samples(s)
	s.state = Skier.St.AIR
	_check(stopped == _rider_samples(s), "Stationary rail should be quiet")
	s.free()


func _clean_contact() -> void:
	var fx := Sfx.new()
	var clip := fx._clean_landing()
	fx.free()
	var pcm := clip.data
	var samples := PackedVector2Array()
	var peak := 0.0
	for i in int(pcm.size() / 2):
		var v := float(pcm.decode_s16(i * 2)) / 32768.0
		samples.append(Vector2(v, v))
		peak = maxf(peak, absf(v))
	var attack := _power(samples, 1, int(0.08 * Sfx.RATE))
	var tail := _power(samples, int(0.12 * Sfx.RATE), samples.size())
	_check(peak > 0.25 and peak < 0.6 and attack.y > 0.05 * attack.x, "Missing or overloaded ski brush")
	_check(clip.get_length() < 0.25 and tail.x < 0.01 * attack.x, "Clean landing masked the runout")


func _spin_air() -> void:
	# A spin should be heard as air swishing past the body, faster spins
	# brighter, and it must let go cleanly once the rotation stops.
	var s := Skier.new()
	s.speed = 14.0
	s.state = Skier.St.AIR
	var still := _rider_samples(s)
	s._wy = 7.0
	var spin := _rider_samples(s)
	s._wy = 12.0
	var fast := _rider_samples(s)
	var calm := _power(still, 5000, 11025)
	var turn := _power(spin, 5000, 11025)
	_check(turn.x > calm.x * 1.8, "A 360-rate spin should be audible over the air")
	_check(_power(fast, 5000, 11025).y / _power(fast, 5000, 11025).x > turn.y / turn.x * 1.2,
			"A faster spin should swish brighter")
	for i in spin.size():
		if spin[i].x != spin[i].y:
			_check(false, "Spin air should stay centred")
			break
	# Body broadside twice a turn: loudness should swell and fall.
	var lo := INF
	var hi := 0.0
	for k in range(5000, 11025 - 441, 441):
		var p := _power(spin, k + 1, k + 441).x
		lo = minf(lo, p)
		hi = maxf(hi, p)
	_check(hi > lo * 2.0, "Spin swish should pulse with the rotation")
	var fx := Sfx.new()
	fx._noise.seed = 314159
	var land := fx._render_rider(5000, s)
	s._wy = 0.0
	land.append_array(fx._render_rider(6025, s))
	# ~0.2 s release, then exactly the same air as a rider who never spun.
	_check(land.slice(10000) == still.slice(10000), "Spin swish lingered after the rotation stopped")
	fx.free()
	s.state = Skier.St.GROUND
	s._wy = 12.0
	_check(_rider_samples(s) == _rider_samples_ground_no_spin(s), "Spin swish on the snow")
	s.free()


func _rider_samples_ground_no_spin(s: Skier) -> PackedVector2Array:
	var keep := s._wy
	s._wy = 0.0
	var out := _rider_samples(s)
	s._wy = keep
	return out


func _takes() -> void:
	var fx := Sfx.new()
	var sounds := fx.build_sounds()
	for name in ["gate", "land", "clean_land", "crash", "coil", "pump", "pop"]:
		var takes: Array = sounds[name]
		_check(takes.size() == Sfx.TAKES, name + " should have several takes")
		for k in range(1, takes.size()):
			if takes[k].data == takes[0].data:
				_check(false, name + " takes are identical")
				break
		for w in takes:
			var peak := 0.0
			for i in int(w.data.size() / 2):
				peak = maxf(peak, absf(float(w.data.decode_s16(i * 2)) / 32768.0))
			_check(peak > 0.25 and peak < 0.9, name + " take is too quiet or near clipping")
	var last := -1
	for i in 200:
		var k := fx.pick_take(Sfx.TAKES, last)
		if k == last or k < 0 or k >= Sfx.TAKES:
			_check(false, "Same take played twice in a row")
			break
		last = k
	_check(fx.pick_take(1, 0) == 0, "Single-take sound should always play")
	fx.free()


func _initialize() -> void:
	_clean_contact()
	_rail_contact()
	_spin_air()
	_takes()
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
