class_name Sfx
extends Node
## Fully synthesized audio: a live noise generator for wind and ski-on-snow,
## plus a few one-shot effects rendered to PCM at startup.

const RATE := 22050.0

var _player: AudioStreamPlayer
var _pb: AudioStreamGeneratorPlayback
var _pool: Array[AudioStreamPlayer] = []
var _pool_i := 0
var _sounds := {}

var _wind := 0.0
var _carve := 0.0
var _scrape := 0.0
var _tw := 0.0
var _tc := 0.0
var _ts := 0.0
var _cut := 0.02
var _lp1 := 0.0
var _lp2 := 0.0
var _lp3 := 0.0
var _lp4 := 0.0
var _gust := 0.0
var _gust_t := 0.0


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
	for i in 6:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)
	_sounds["beep"] = _tone([880.0], 0.16, 0.25)
	_sounds["go"] = _tone([1320.0, 1760.0], 0.55, 0.25)
	_sounds["gate"] = _flap()
	_sounds["land"] = _thud(0.35)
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


func update(spd: float, grounded: bool, skid: float, lat_acc: float, crashed: bool) -> void:
	if not _pb:
		return
	_tw = clampf(spd / 40.0, 0.0, 1.0)
	_tw = 0.04 + _tw * _tw * 0.9
	var on_snow := grounded and not crashed and spd > 1.0
	_tc = (clampf(spd / 25.0, 0.0, 1.0) * (0.35 + clampf(absf(lat_acc) / 25.0, 0.0, 1.0) * 0.65)) if on_snow else 0.0
	_ts = (skid * clampf(spd / 12.0, 0.0, 1.0)) if on_snow else 0.0
	var target_cut := lerpf(0.015, 0.11, clampf(spd / 40.0, 0.0, 1.0))
	var n := _pb.get_frames_available()
	if n <= 0:
		return
	var buf := PackedVector2Array()
	buf.resize(n)
	for i in n:
		_wind += (_tw - _wind) * 0.0004
		_carve += (_tc - _carve) * 0.002
		_scrape += (_ts - _scrape) * 0.003
		_cut += (target_cut - _cut) * 0.0005
		_gust_t += 1.0 / RATE
		var w := randf() * 2.0 - 1.0
		var w2 := randf() * 2.0 - 1.0
		_lp1 += (w - _lp1) * _cut
		_lp2 += (_lp1 - _lp2) * _cut
		var gust := 0.75 + 0.25 * sin(_gust_t * 0.9) * sin(_gust_t * 0.37 + 1.0)
		var wind := _lp2 * 4.0 * _wind * gust
		_lp3 += (w2 - _lp3) * 0.45
		var hiss := (w2 - _lp3) * _carve * 0.22
		_lp4 += (w - _lp4) * 0.12
		var scrape := _lp4 * _scrape * 1.1
		var s := clampf(wind + hiss + scrape, -1.0, 1.0)
		buf[i] = Vector2(s + hiss * 0.3, s - hiss * 0.3)
	_pb.push_buffer(buf)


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
