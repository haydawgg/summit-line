class_name Music
extends Node
## A quiet synthesized ambient loop on its own bus (Settings > Music volume).
## Like the rest of the game's audio it is made in code. It is rendered once
## on a worker thread at startup and then looped, so it costs nothing per frame.

const RATE := 11025  # a soft pad has nothing up near the top octave
const BAR := 8.0     # seconds per chord
const FADE := 1.6    # chord crossfade, seconds
const PLUCK_EVERY := 0.5
## Am(add9), Fmaj7, C, Gsus2 in a low, open voicing (Hz).
const CHORDS := [
	[220.0, 261.63, 329.63, 493.88],
	[174.61, 220.0, 261.63, 329.63],
	[130.81, 196.0, 329.63, 392.0],
	[196.0, 293.66, 392.0, 440.0],
]
const ARP := [0, 2, 1, 3, 2, 1, 3, 0]  # chord tone order, an octave up

var _player: AudioStreamPlayer
var _task := -1
var _pcm := PackedByteArray()
var _samples := 0


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_samples = int(RATE * BAR * CHORDS.size())
	_task = WorkerThreadPool.add_task(_render, false, "Summit Line music")


func _process(_delta: float) -> void:
	if _task < 0 or not WorkerThreadPool.is_task_completed(_task):
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = _pcm
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = _samples
	_player = AudioStreamPlayer.new()
	_player.stream = wav
	_player.bus = Sfx.BUS_MUSIC
	_player.volume_db = -40.0
	add_child(_player)
	_player.play()
	# Ease in rather than starting on a full chord.
	create_tween().tween_property(_player, "volume_db", -6.0, 4.0)
	set_process(false)


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## Snap a frequency to a whole number of cycles per loop, so the wrap is
## seamless. The shift is under 1/64 Hz: inaudible.
static func _seam(f: float) -> float:
	var loop := BAR * CHORDS.size()
	return maxf(roundf(f * loop), 1.0) / loop


static func _pad(chord: Array, t: float) -> float:
	var v := 0.0
	for k in chord.size():
		var f := _seam(chord[k])
		# A slow, per-voice swell keeps the pad breathing.
		var swell := 0.75 + 0.25 * sin(TAU * _seam(0.07 + 0.013 * k) * t)
		v += sin(TAU * f * t) * swell
	return v / chord.size()


func _render() -> void:
	var pcm := PackedByteArray()
	pcm.resize(_samples * 2)
	var n_chords := CHORDS.size()
	for i in _samples:
		var t := float(i) / RATE
		var bar := int(t / BAR)
		var local := t - bar * BAR
		var chord: Array = CHORDS[bar % n_chords]
		var v := _pad(chord, t)
		if local < FADE:
			# The loop wraps cleanly: bar 0 fades in from the last chord.
			var prev: Array = CHORDS[(bar + n_chords - 1) % n_chords]
			var w := smoothstep(0.0, FADE, local)
			v = lerpf(_pad(prev, t), v, w)
		v *= 0.55
		# A soft plucked arpeggio an octave up.
		var step := int(t / PLUCK_EVERY)
		var since := t - step * PLUCK_EVERY
		var note := _seam(chord[ARP[step % ARP.size()]] * 2.0)
		# Each pluck is done before the next, including across the loop wrap.
		var gate := 1.0 - smoothstep(PLUCK_EVERY - 0.15, PLUCK_EVERY, since)
		v += 0.16 * sin(TAU * note * t) * exp(-since * 5.0) * (1.0 - exp(-since * 400.0)) * gate
		pcm.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32767.0 * 0.5))
	_pcm = pcm
