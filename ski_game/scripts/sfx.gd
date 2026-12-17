class_name Sfx
extends Node
## Fully synthesized audio: a live noise generator for wind and ski contact,
## plus a few one-shot effects rendered to PCM at startup.
##
## Routing: the live bed plays on Ambience, impacts and rider actions on Sfx
## (with a short outdoor reverb), and scoring/countdown tones on UI. A hard
## limiter on Master keeps stacked impacts from clipping.

const RATE := 22050.0
const VOICES := 12
const TAKES := 4  # recorded variations of each noisy one-shot
const BUS_AMBIENCE := &"Ambience"
const BUS_SFX := &"Sfx"
const BUS_UI := &"UI"
const BUS_MUSIC := &"Music"
const UI_SOUNDS := ["beep", "go", "finish", "miss", "bonus"]
const BED_DB := -4.0
const PAUSE_DB := -9.0

var _player: AudioStreamPlayer
var _pb: AudioStreamGeneratorPlayback
var _capacity := 0
var _pool: Array[AudioStreamPlayer] = []
var _pool_i := 0
var _sounds := {}  # name -> Array[AudioStreamWAV] of takes
var _last_take := {}
# Take choice and level/pitch jitter. Separate from the bed noise and from
# gameplay so replays and physics never see these draws.
var _fx_rng := RandomNumberGenerator.new()
var _fed := false
var _idle_speed := 0.0
var _pause_db := 0.0
var _duck_db := 0.0

# Keep the audio stream's random draws independent of gameplay and frame rate.
var _noise := RandomNumberGenerator.new()
var _wind := 0.0
var _cut := 0.02
var _wind_lp := 0.0
var _wind_body := 0.0
var _gust_t := 0.0

var _edge := 0.0
var _slide := 0.0
var _slide_body := 0.0
var _pan := 0.0
var _brush := 0.0
var _crust := 0.0
var _grain := 1.0
var _grain_target := 1.0
var _grain_left := 0

var _grind := 0.0
var _grind_body := 0.0
var _steel := false
var _ring := 0.0
var _ring_prev := 0.0

# Airborne rotation: the body sweeping through the airflow.
var _spin := 0.0
var _spin_rate := 0.0
var _spin_phase := 0.0
var _svf_low := 0.0
var _svf_band := 0.0


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_setup_buses()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = RATE
	gen.buffer_length = 0.12
	_player = AudioStreamPlayer.new()
	_player.stream = gen
	_player.volume_db = BED_DB
	_player.bus = BUS_AMBIENCE
	add_child(_player)
	_player.play()
	_pb = _player.get_stream_playback()
	_capacity = _pb.get_frames_available()
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)
	_fx_rng.randomize()
	_sounds = build_sounds()


## Render every one-shot. Noisy effects get several takes so repeats differ.
func build_sounds() -> Dictionary:
	var out := {}
	out["beep"] = [_tone([880.0], 0.16, 0.25)]
	out["go"] = [_tone([1320.0, 1760.0], 0.55, 0.25)]
	out["finish"] = [_tone([523.25, 659.25, 783.99, 1046.5], 1.8, 0.16)]
	out["miss"] = [_tone([220.0, 233.0], 0.35, 0.22)]
	out["bonus"] = [_tone([987.77, 1318.5], 0.45, 0.18)]
	for name in ["gate", "land", "clean_land", "crash", "coil", "pump", "pop"]:
		out[name] = []
	for k in TAKES:
		out["gate"].append(_flap(101 + k))
		out["land"].append(_thud(0.35, 211 + k))
		out["clean_land"].append(_clean_landing(722 + k))
		out["crash"].append(_crunch(431 + k))
		out["coil"].append(_whoosh(0.14, 520.0, 1500.0, 0.55, 541 + k))
		out["pump"].append(_whoosh(0.18, 150.0, 420.0, 0.8, 651 + k))
		out["pop"].append(_pop_sound(761 + k))
	return out


func _setup_buses() -> void:
	if AudioServer.get_bus_index(BUS_SFX) >= 0:
		return
	# A ceiling just under full scale. Nothing is squashed until a crash,
	# its ragdoll impacts and a finish chime pile up on the same frame.
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -0.6
	AudioServer.add_bus_effect(0, limiter)
	_add_bus(BUS_AMBIENCE, 0.0)
	var fx := _add_bus(BUS_SFX, 0.0)
	# Open air off packed snow and trees: a short, damped space with a faint
	# slap-back. Low end stays dry so landings keep their punch.
	var verb := AudioEffectReverb.new()
	verb.predelay_msec = 38.0
	verb.predelay_feedback = 0.12
	verb.room_size = 0.42
	verb.damping = 0.72
	verb.spread = 0.85
	verb.hipass = 0.28
	verb.dry = 1.0
	verb.wet = 0.11
	AudioServer.add_bus_effect(fx, verb)
	_add_bus(BUS_UI, -1.0)
	_add_bus(BUS_MUSIC, -8.0)


var _bus_base := {}


## Player volume, 0..1, on top of each bus's mixed level. Effects covers the
## ambience bed, one-shots and UI sounds; master scales everything.
func set_volume(group: String, level: float) -> void:
	match group:
		"master":
			_set_bus(&"Master", level)
		"effects":
			for b in [BUS_AMBIENCE, BUS_SFX, BUS_UI]:
				_set_bus(b, level)
		"music":
			_set_bus(BUS_MUSIC, level)


func _set_bus(bus_name: StringName, level: float) -> void:
	var i := AudioServer.get_bus_index(bus_name)
	if i < 0:
		return
	if not _bus_base.has(bus_name):
		_bus_base[bus_name] = AudioServer.get_bus_volume_db(i)
	AudioServer.set_bus_volume_db(i, _bus_base[bus_name] + linear_to_db(maxf(level, 0.001)))
	AudioServer.set_bus_mute(i, level <= 0.0)


func _add_bus(bus_name: StringName, db: float) -> int:
	var i := AudioServer.bus_count
	AudioServer.add_bus(i)
	AudioServer.set_bus_name(i, bus_name)
	AudioServer.set_bus_send(i, &"Master")
	AudioServer.set_bus_volume_db(i, db)
	return i


func play(name: String, vol_db := 0.0, pitch := 1.0) -> void:
	if not _sounds.has(name) or _pool.is_empty():
		return
	var takes: Array = _sounds[name]
	var k := pick_take(takes.size(), _last_take.get(name, -1))
	_last_take[name] = k
	var ui := name in UI_SOUNDS
	var p := _free_voice()
	p.stream = takes[k]
	p.bus = BUS_UI if ui else BUS_SFX
	# Scoring tones keep their tuning; physical sounds never repeat exactly.
	p.volume_db = vol_db if ui else vol_db + _fx_rng.randf_range(-1.2, 0.6)
	p.pitch_scale = pitch if ui else pitch * _fx_rng.randf_range(0.965, 1.035)
	p.play()
	# Let heavy hits punch through: dip the wind and ski bed briefly.
	if name == "crash":
		_duck_db = minf(_duck_db, -7.0)
	elif (name == "land" or name == "clean_land") and vol_db > -7.0:
		_duck_db = minf(_duck_db, -1.5 - 0.5 * (vol_db + 7.0))


## Any take but the one just played.
func pick_take(count: int, last: int) -> int:
	if count <= 1:
		return 0
	if last < 0 or last >= count:
		return _fx_rng.randi_range(0, count - 1)
	var k := _fx_rng.randi_range(0, count - 2)
	return k + 1 if k >= last else k


## A silent voice if there is one, else the one closest to finishing, so a
## burst of ragdoll impacts can't cut the finish chime off at its start.
func _free_voice() -> AudioStreamPlayer:
	var best := _pool[0]
	var best_left := INF
	for p in _pool:
		if not p.playing:
			return p
		var left := (p.stream.get_length() - p.get_playback_position()) / maxf(p.pitch_scale, 0.01)
		if left < best_left:
			best_left = left
			best = p
	return best


func _process(delta: float) -> void:
	if not _pb:
		return
	if not _fed:
		# Paused or loading: keep the generator fed so the bed fades out
		# instead of cutting off, and settle to a quiet breeze.
		_idle_speed = move_toward(_idle_speed, 0.0, 18.0 * delta)
		_feed(func(n): return _render_bed(n, _idle_speed, false, 0.0, 0.0, false))
	_pause_db = move_toward(_pause_db, 0.0 if _fed else PAUSE_DB, 24.0 * delta)
	_duck_db = move_toward(_duck_db, 0.0, 10.0 * delta)
	_player.volume_db = BED_DB + _pause_db + _duck_db
	_fed = false


func _queue_target(frame_time: float, mix_period: float) -> int:
	# Filling the entire power-of-two ring queues ~186 ms at 22.05 kHz.
	# Reserve one actual hardware mix, two video frames and a resampler
	# block. Some drivers mix ~93 ms at once, others only ~12 ms.
	if mix_period <= 0.0:
		return _capacity  # driver hasn't mixed its first buffer yet
	var lead := maxf(0.055, mix_period + 2.0 * frame_time + 128.0 / RATE)
	return mini(_capacity, ceili(RATE * lead))


func update(rider: Skier) -> void:
	if not _pb:
		return
	_fed = true
	_idle_speed = rider.speed
	_feed(func(n): return _render_rider(n, rider))


func _feed(render: Callable) -> void:
	var period := AudioServer.get_time_since_last_mix() + AudioServer.get_time_to_next_mix()
	var queued := _capacity - _pb.get_frames_available()
	var n := _queue_target(get_process_delta_time(), period) - queued
	if n > 0:
		_pb.push_buffer(render.call(n))


func _render_rider(n: int, rider: Skier) -> PackedVector2Array:
	var surface := ""
	var lean := 0.0
	if rider.on_rail and rider.rail_i >= 0 and rider.rail_i < rider.rails.size():
		surface = rider.rails[rider.rail_i].kind
		lean = clampf(rider.rail_bal / Skier.RAIL_BALANCE_LIMIT, -1.0, 1.0)
	var spin := rider.air_rates().length() if rider.airborne else 0.0
	return _render_bed(n, rider.speed, rider.grounded, rider.skid, rider.lat_acc, rider.is_crashed, surface, lean, spin)


func _render_bed(n: int, spd: float, grounded: bool, skid: float, lat_acc: float, crashed: bool,
		surface := "", lean := 0.0, spin := 0.0) -> PackedVector2Array:
	var speed := clampf(spd / 40.0, 0.0, 1.0)
	var target_wind := 0.04 + speed * speed * 0.75
	var target_cut := lerpf(0.015, 0.11, speed)
	var contact := smoothstep(0.8, 4.0, spd) if grounded and not crashed else 0.0
	# A saturated lateral force can be a carve OR a skid. Let slip replace
	# the clean edge hiss rather than just piling another noise on top.
	var load_side := clampf(lat_acc / 24.0, -1.0, 1.0)
	var slip := smoothstep(0.03, 0.78, skid)
	var glide := contact * clampf(spd / 25.0, 0.0, 1.0)
	var target_edge := glide * (0.32 + 0.68 * absf(load_side)) * (1.0 - slip)
	var target_slide := contact * clampf(spd / 12.0, 0.0, 1.0) * slip
	# Positive yaw turns left: the outside (right) ski carries more load.
	var target_pan := 0.28 * load_side * contact
	# The steel tube rings high and tight; the broad box deck sounds hollow.
	# Keep the same resonance through a kink, a switch-up and the release tail.
	var target_grind := 0.0
	if not crashed and surface != "":
		_steel = surface == "rail"
		target_grind = smoothstep(0.3, 3.0, spd) * (0.35 + 0.65 * minf(spd / 23.0, 1.0))
		# Follow the signed balance meter, not the direction of correction.
		target_pan = 0.42 * lean
	var angle := TAU * (1640.0 if _steel else 430.0) / RATE
	var decay := 0.981 if _steel else 0.945
	var pole := 2.0 * decay * cos(angle)
	var feed := 0.11 if _steel else 0.061
	# Pass a new patch of broken snow or rough surface roughly every 14 cm.
	var grain_frames := maxi(1, roundi(0.14 * RATE / maxf(spd, 6.0)))
	# Rotation in the air (rad/s): a lazy 360 is ~2.5, a quick tucked spin 10+.
	var target_spin := smoothstep(1.0, 7.0, spin) if not crashed else 0.0

	var buf := PackedVector2Array()
	buf.resize(n)
	for i in n:
		_wind += (target_wind - _wind) * 0.0004
		_cut += (target_cut - _cut) * 0.0005
		_gust_t += 1.0 / RATE
		var w := _noise.randf() * 2.0 - 1.0
		_wind_lp += (w - _wind_lp) * _cut
		_wind_body += (_wind_lp - _wind_body) * _cut
		var gust := 0.75 + 0.25 * sin(_gust_t * 0.9) * sin(_gust_t * 0.37 + 1.0)
		var wind := _wind_body * 3.0 * _wind * gust

		_edge += (target_edge - _edge) * 0.003
		_slide += (target_slide - _slide) * 0.005
		_slide_body += (_slide - _slide_body) * 0.00055
		_pan += (target_pan - _pan) * 0.0015
		if _grain_left <= 0:
			_grain_target = _noise.randf_range(0.55, 1.45)
			_grain_left = grain_frames
		_grain_left -= 1
		_grain += (_grain_target - _grain) * 0.06
		# Split the snow noise into a fine cutting edge and a rougher mid band.
		# The fast envelope outruns the slow one only at breakaway: a short
		# burst of spray without repeatedly firing samples during a long slide.
		var snow := _noise.randf() * 2.0 - 1.0
		_brush += (snow - _brush) * 0.42
		_crust += (_brush - _crust) * 0.13
		var spray := maxf(0.0, _slide - _slide_body)
		var hiss := (snow - _brush) * (0.23 * _edge + 0.26 * spray)
		var scrape := (_brush - _crust) * _grain * _slide * 0.54
		var skis := hiss + scrape
		if target_grind > 0.0 or _grind > 0.0:
			# Excite a damped resonator with the existing noise. The fast
			# envelope gives one short knock as the skis seat, not a loop.
			_grind += (target_grind - _grind) * 0.007
			_grind_body += (_grind - _grind_body) * 0.002
			var knock := maxf(0.0, _grind - _grind_body)
			var ring := pole * _ring - decay * decay * _ring_prev + feed * snow
			_ring_prev = _ring
			_ring = ring
			# Scrubbing the lip adds grit even when listening in mono.
			var grit := (snow - _brush) * (0.065 + 0.44 * absf(_pan))
			skis += ring * (0.15 * _grind + 0.48 * knock) + grit * _grain * _grind
			if target_grind == 0.0 and _grind < 0.00001:
				# Don't carry a frozen resonator into the next feature.
				_grind = 0.0
				_grind_body = 0.0
				_ring = 0.0
				_ring_prev = 0.0
		var mix := wind + skis
		if target_spin > 0.0 or _spin > 0.0:
			# Band-passed air whose centre rises with the rotation rate, swelling
			# twice a turn as the body sweeps broadside through the airflow.
			_spin += (target_spin - _spin) * 0.0025
			_spin_rate += (spin - _spin_rate) * 0.002
			_spin_phase = fmod(_spin_phase + _spin_rate / RATE, TAU)
			var fc := 260.0 + 95.0 * minf(_spin_rate, 14.0)
			var f := 2.0 * sin(PI * fc / RATE)
			_svf_low += f * _svf_band
			var high := w - _svf_low - 1.1 * _svf_band
			_svf_band += f * high
			var swell := 0.35 + 0.65 * (0.5 + 0.5 * cos(2.0 * _spin_phase))
			mix += _svf_band * _spin * swell * 0.26
			if target_spin == 0.0 and _spin < 0.00001:
				_spin = 0.0
				_spin_rate = 0.0
				_svf_low = 0.0
				_svf_band = 0.0
		var side := skis * _pan
		# Tame coincident gust and spray peaks without clipping one ear or
		# shifting the image. Linear to 0.75, then approach 1.0 smoothly.
		var pair := Vector2(mix - side, mix + side)
		var peak := absf(mix) + absf(side)
		if peak > 0.75:
			var excess := peak - 0.75
			pair *= (0.75 + excess / (1.0 + 4.0 * excess)) / peak
		buf[i] = pair
	return buf


# ------------------------------------------------------------- synthesis --

func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = int(RATE)
	w.stereo = false
	w.data = data
	return w


func _tone(freqs: Array, dur: float, amp: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / RATE
		var env := minf(t / 0.008, 1.0) * exp(-t * 4.5 / dur)
		var v := 0.0
		for j in freqs.size():
			var f: float = freqs[j]
			var delay := j * 0.06 if freqs.size() > 2 else 0.0
			if t >= delay:
				var tt := t - delay
				v += (sin(TAU * f * tt) + 0.25 * sin(TAU * f * 2.0 * tt)) * exp(-tt * 3.0 / dur)
		s[i] = v * env * amp
	return _wav(s)


# A slalom panel slapping the shin guard: a hollow knock from the hinged
# pole, then the panel cloth fluttering as it springs back.
func _flap(seed := 101) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var n := int(0.26 * RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	var knock_f := 140.0 * rng.randf_range(0.9, 1.12)
	var pole := Resonator.new(rng.randf_range(380.0, 470.0), 0.9965)
	var flutter := rng.randf_range(150.0, 210.0)
	for i in n:
		var t := float(i) / RATE
		var w := rng.randf() * 2.0 - 1.0
		lp += (w - lp) * 0.25
		var env := exp(-t * 40.0) * (1.0 + 0.6 * sin(t * 180.0))
		var hit := (lp * 0.9 + sin(TAU * knock_f * t) * 0.3) * env * 0.6
		var ring := pole.step(w * 0.5 if i < 24 else 0.0)
		var cloth := (w - lp) * exp(-t * 14.0) * (0.5 + 0.5 * sin(TAU * flutter * t / 7.0)) * 0.12
		s[i] = (hit + ring * 0.05 * exp(-t * 18.0) + cloth) * (1.0 - smoothstep(0.23, 0.26, t))
	return _wav(_level(s, 0.6))


func _whoosh(dur: float, f0: float, f1: float, amt: float, seed := 541) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	dur *= rng.randf_range(0.92, 1.08)
	var spread := rng.randf_range(0.93, 1.07)
	var n := int(dur * RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var u := clampf(t / dur, 0.0, 1.0)
		var env := sin(u * PI)
		ph += TAU * lerpf(f0, f1 * spread, u) / RATE
		var w := rng.randf() * 2.0 - 1.0
		lp += (w - lp) * lerpf(0.08, 0.4, u)
		s[i] = (sin(ph) * 0.32 + lp * 0.85) * env * env * amt
	return _wav(s)


# Tails snapping off the snow: a falling thump with a crisp crust tick on top.
func _pop_sound(seed := 761) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var n := int(0.2 * RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	var ph := 0.0
	var f_hi := 190.0 * rng.randf_range(0.92, 1.08)
	for i in n:
		var t := float(i) / RATE
		var f := lerpf(f_hi, 70.0, minf(t / 0.09, 1.0))
		ph += TAU * f / RATE
		var w := rng.randf() * 2.0 - 1.0
		lp += (w - lp) * 0.2
		var env := exp(-t * 22.0) * minf(t / 0.004, 1.0)
		var tick := (w - lp) * exp(-t * 160.0) * 0.35
		s[i] = (sin(ph) * 0.7 + lp * 0.9) * env * 0.8 + tick
	return _wav(s)


# Two skis pressing into soft snow: a short low pulse under a brush of
# crystals. One voice in place of the heavy thud, not an extra score tone.
func _clean_landing(seed := 722) -> AudioStreamWAV:
	var noise := RandomNumberGenerator.new()
	noise.seed = seed
	var body_f := 76.0 * (1.0 + 0.05 * float(seed - 722))
	var samples := PackedFloat32Array()
	samples.resize(int(0.22 * RATE))
	var phase := 0.0
	var brush := 0.0
	for i in samples.size():
		var t := float(i) / RATE
		phase += TAU * (body_f + 88.0 * exp(-t * 32.0)) / RATE
		var grain := noise.randf_range(-1.0, 1.0)
		brush += (grain - brush) * 0.48
		var body := sin(phase) * 0.48 * exp(-t * 27.0)
		var snow := (grain - brush) * 0.23 * smoothstep(0.0, 0.018, t) * exp(-t * 19.0)
		samples[i] = (body + snow) * minf(t / 0.003, 1.0) * (1.0 - smoothstep(0.19, 0.22, t))
	return _wav(samples)


# A body or a hard landing meeting the snowpack: a falling low thump, the
# air pushed out of the snow, and the crust crackling as it gives way.
func _thud(amp: float, seed := 211) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var n := int(0.45 * RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	var fast := 0.0
	var ph := 0.0
	var f0 := 110.0 * rng.randf_range(0.88, 1.1)
	var crackle := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := lerpf(f0, 38.0, minf(t / 0.2, 1.0))
		ph += TAU * f / RATE
		var w := rng.randf() * 2.0 - 1.0
		lp += (w - lp) * 0.08
		fast += (w - fast) * 0.5
		# Crust breaking: sparse short grains, densest right at contact.
		if rng.randf() < 0.012 * exp(-t * 18.0):
			crackle = maxf(crackle, rng.randf_range(0.35, 1.0))
		crackle *= 0.93
		var crunch := (w - fast) * crackle * 0.32
		var body := (sin(ph) * 0.8 + lp * 1.6) * exp(-t * 9.0) * amp * 2.0
		s[i] = (body + crunch) * (1.0 - smoothstep(0.4, 0.45, t))
	return _wav(s)


# A bail: the body slamming in, a burst of thrown snow, a couple of tumbling
# follow-up hits, and skis and poles clattering as they come loose.
func _crunch(seed := 431) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var n := int(1.15 * RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var hits: Array[Vector2] = [Vector2(0.0, 1.0)]  # (time, strength)
	for k in rng.randi_range(2, 3):
		hits.append(Vector2(rng.randf_range(0.17, 0.62), rng.randf_range(0.3, 0.6)))
	var clacks: Array[Vector2] = []  # (time, strength)
	var gear: Array[Resonator] = []
	for k in rng.randi_range(3, 5):
		clacks.append(Vector2(rng.randf_range(0.03, 0.55), rng.randf_range(0.25, 0.6)))
		gear.append(Resonator.new(rng.randf_range(1150.0, 2500.0), 0.993))
	var lp := 0.0
	var spray := 0.0
	var hit_ph := PackedFloat32Array()
	hit_ph.resize(hits.size())
	for i in n:
		var t := float(i) / RATE
		var w := rng.randf() * 2.0 - 1.0
		lp += (w - lp) * 0.18
		spray += (w - spray) * 0.32
		var v := lp * exp(-t * 4.0) * (0.6 + 0.4 * absf(sin(t * 37.0))) * 1.1
		for h in hits.size():
			var dt := t - hits[h].x
			if dt >= 0.0 and dt < 0.3:
				hit_ph[h] += TAU * lerpf(95.0, 40.0, minf(dt / 0.15, 1.0)) / RATE
				v += sin(hit_ph[h]) * exp(-dt * 14.0) * 0.7 * hits[h].y
				v += lp * exp(-dt * 30.0) * 0.6 * hits[h].y
		# Thrown snow: brighter than the body, swelling then falling away.
		v += (w - spray) * smoothstep(0.0, 0.05, t) * exp(-t * 5.5) * 0.28
		for c in clacks.size():
			var dt := t - clacks[c].x
			if dt >= 0.0 and dt < 0.3:
				v += gear[c].step(clacks[c].y if dt < 1.0 / RATE else 0.0) * 0.5
		s[i] = v * minf(t / 0.002, 1.0) * (1.0 - smoothstep(1.0, 1.15, t))
	return _wav(_level(s, 0.85))


## Scale a take to a set peak so random takes land at the same loudness.
func _level(s: PackedFloat32Array, peak: float) -> PackedFloat32Array:
	var top := 0.0
	for v in s:
		top = maxf(top, absf(v))
	if top > 0.0:
		var k := peak / top
		for i in s.size():
			s[i] *= k
	return s


class Resonator:
	var pole: float
	var damp: float
	var y1 := 0.0
	var y2 := 0.0

	func _init(freq: float, decay: float) -> void:
		pole = 2.0 * decay * cos(TAU * freq / RATE)
		damp = decay * decay

	func step(x: float) -> float:
		var y := pole * y1 - damp * y2 + x
		y2 = y1
		y1 = y
		return y
