class_name Sfx
extends Node
## Fully synthesized audio: a live noise generator for wind and ski contact,
## plus a few one-shot effects rendered to PCM at startup.

const RATE := 22050.0

var _player: AudioStreamPlayer
var _pb: AudioStreamGeneratorPlayback
var _capacity := 0
var _pool: Array[AudioStreamPlayer] = []
var _pool_i := 0
var _sounds := {}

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


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = RATE
	gen.buffer_length = 0.12
	_player = AudioStreamPlayer.new()
	_player.stream = gen
	_player.volume_db = -4.0
	add_child(_player)
	_player.play()
	_pb = _player.get_stream_playback()
	_capacity = _pb.get_frames_available()
	for i in 6:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)
	_sounds["beep"] = _tone([880.0], 0.16, 0.25)
	_sounds["go"] = _tone([1320.0, 1760.0], 0.55, 0.25)
	_sounds["gate"] = _flap()
	_sounds["land"] = _thud(0.35)
	_sounds["clean_land"] = _clean_landing()
	_sounds["crash"] = _crunch()
	_sounds["finish"] = _tone([523.25, 659.25, 783.99, 1046.5], 1.8, 0.16)
	_sounds["miss"] = _tone([220.0, 233.0], 0.35, 0.22)
	_sounds["bonus"] = _tone([987.77, 1318.5], 0.45, 0.18)
	_sounds["coil"] = _whoosh(0.14, 520.0, 1500.0, 0.55)
	_sounds["pump"] = _whoosh(0.18, 150.0, 420.0, 0.8)
	_sounds["pop"] = _pop_sound()


func play(name: String, vol_db := 0.0, pitch := 1.0) -> void:
	if not _sounds.has(name):
		return
	var p := _pool[_pool_i]
	_pool_i = (_pool_i + 1) % _pool.size()
	p.stream = _sounds[name]
	p.volume_db = vol_db
	p.pitch_scale = pitch
	p.play()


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
	var period := AudioServer.get_time_since_last_mix() + AudioServer.get_time_to_next_mix()
	var queued := _capacity - _pb.get_frames_available()
	var n := _queue_target(get_process_delta_time(), period) - queued
	if n > 0:
		_pb.push_buffer(_render_rider(n, rider))


func _render_rider(n: int, rider: Skier) -> PackedVector2Array:
	var surface := ""
	var lean := 0.0
	if rider.on_rail and rider.rail_i >= 0 and rider.rail_i < rider.rails.size():
		surface = rider.rails[rider.rail_i].kind
		lean = clampf(rider.rail_bal / Skier.RAIL_BALANCE_LIMIT, -1.0, 1.0)
	return _render_bed(n, rider.speed, rider.grounded, rider.skid, rider.lat_acc, rider.is_crashed, surface, lean)


func _render_bed(n: int, spd: float, grounded: bool, skid: float, lat_acc: float, crashed: bool,
		surface := "", lean := 0.0) -> PackedVector2Array:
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


func _flap() -> AudioStreamWAV:
	var n := int(0.12 * RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var w := randf() * 2.0 - 1.0
		lp += (w - lp) * 0.25
		var env := exp(-t * 40.0) * (1.0 + 0.6 * sin(t * 180.0))
		s[i] = (lp * 0.9 + sin(TAU * 140.0 * t) * 0.3) * env * 0.6
	return _wav(s)


func _whoosh(dur: float, f0: float, f1: float, amt: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var u := clampf(t / dur, 0.0, 1.0)
		var env := sin(u * PI)
		ph += TAU * lerpf(f0, f1, u) / RATE
		var w := randf() * 2.0 - 1.0
		lp += (w - lp) * lerpf(0.08, 0.4, u)
		s[i] = (sin(ph) * 0.32 + lp * 0.85) * env * env * amt
	return _wav(s)


func _pop_sound() -> AudioStreamWAV:
	var n := int(0.2 * RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := lerpf(190.0, 70.0, minf(t / 0.09, 1.0))
		ph += TAU * f / RATE
		var w := randf() * 2.0 - 1.0
		lp += (w - lp) * 0.2
		var env := exp(-t * 22.0) * minf(t / 0.004, 1.0)
		s[i] = (sin(ph) * 0.7 + lp * 0.9) * env * 0.8
	return _wav(s)


# Two skis pressing into soft snow: a short low pulse under a brush of
# crystals. One voice in place of the heavy thud, not an extra score tone.
func _clean_landing() -> AudioStreamWAV:
	var noise := RandomNumberGenerator.new()
	noise.seed = 722
	var samples := PackedFloat32Array()
	samples.resize(int(0.22 * RATE))
	var phase := 0.0
	var brush := 0.0
	for i in samples.size():
		var t := float(i) / RATE
		phase += TAU * (76.0 + 88.0 * exp(-t * 32.0)) / RATE
		var grain := noise.randf_range(-1.0, 1.0)
		brush += (grain - brush) * 0.48
		var body := sin(phase) * 0.48 * exp(-t * 27.0)
		var snow := (grain - brush) * 0.23 * smoothstep(0.0, 0.018, t) * exp(-t * 19.0)
		samples[i] = (body + snow) * minf(t / 0.003, 1.0) * (1.0 - smoothstep(0.19, 0.22, t))
	return _wav(samples)


func _thud(amp: float) -> AudioStreamWAV:
	var n := int(0.45 * RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := lerpf(110.0, 38.0, minf(t / 0.2, 1.0))
		ph += TAU * f / RATE
		var w := randf() * 2.0 - 1.0
		lp += (w - lp) * 0.08
		s[i] = (sin(ph) * 0.8 + lp * 1.6) * exp(-t * 9.0) * amp * 2.0
	return _wav(s)


func _crunch() -> AudioStreamWAV:
	var n := int(0.9 * RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var w := randf() * 2.0 - 1.0
		lp += (w - lp) * 0.18
		var env := exp(-t * 4.0) * (0.6 + 0.4 * absf(sin(t * 37.0)))
		s[i] = lp * env * 1.3 + sin(TAU * 55.0 * t) * exp(-t * 12.0) * 0.6
	return _wav(s)
