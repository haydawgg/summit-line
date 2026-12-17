class_name Replay
extends RefCounted
## A recorded run: how it started, then every input change and event, keyed
## by simulation tick. The simulation is a deterministic fixed step, so
## feeding these back reproduces the run exactly.

const VERSION := 1
const CHANNELS := 9  # lx, ly, rx, ry, pop, tuck, brake, grab_l, grab_r

var header := {}
var ticks := PackedInt32Array()      # tick at which each input sample starts
var values := PackedFloat64Array()   # CHANNELS floats per sample
var events: Array = []               # [tick, name]
var length := 0                      # ticks recorded

var _cursor := 0
var _event_cursor := 0


static func sample(s: Skier) -> PackedFloat64Array:
	return PackedFloat64Array([s.in_lx, s.in_ly, s.in_rx, s.in_ry, s.in_pop, s.in_tuck, s.in_brake,
		1.0 if s.in_grab_l else 0.0, 1.0 if s.in_grab_r else 0.0])


static func apply(s: Skier, v: PackedFloat64Array, at := 0) -> void:
	s.in_lx = v[at]
	s.in_ly = v[at + 1]
	s.in_rx = v[at + 2]
	s.in_ry = v[at + 3]
	s.in_pop = v[at + 4]
	s.in_tuck = v[at + 5]
	s.in_brake = v[at + 6]
	s.in_grab_l = v[at + 7] > 0.5
	s.in_grab_r = v[at + 8] > 0.5


## Neutral inputs: sticks centred, nothing held.
static func release(s: Skier) -> void:
	apply(s, PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]))


## Store this tick's inputs if they differ from the last stored sample.
func record(tick: int, s: Skier) -> void:
	var v := sample(s)
	var n := ticks.size()
	if n > 0:
		var same := true
		for i in CHANNELS:
			if values[(n - 1) * CHANNELS + i] != v[i]:
				same = false
				break
		if same:
			length = tick + 1
			return
	ticks.append(tick)
	values.append_array(v)
	length = tick + 1


func record_event(tick: int, name: String) -> void:
	events.append([tick, name])


func rewind() -> void:
	_cursor = 0
	_event_cursor = 0


## Load the inputs in force at this tick into the skier.
func play(tick: int, s: Skier) -> void:
	while _cursor + 1 < ticks.size() and ticks[_cursor + 1] <= tick:
		_cursor += 1
	if ticks.size() > 0 and ticks[_cursor] <= tick:
		apply(s, values, _cursor * CHANNELS)


## Events recorded for this tick (consumed in order).
func events_at(tick: int) -> Array:
	var out := []
	while _event_cursor < events.size() and int(events[_event_cursor][0]) <= tick:
		out.append(String(events[_event_cursor][1]))
		_event_cursor += 1
	return out


func save(path: String) -> Error:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return FileAccess.get_open_error()
	f.store_var({"version": VERSION, "header": header, "ticks": ticks, "values": values,
		"events": events, "length": length})
	f.close()
	return OK


static func load_file(path: String) -> Replay:
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return null
	var d = f.get_var()
	f.close()
	if not d is Dictionary or int(d.get("version", 0)) != VERSION:
		return null
	var r := Replay.new()
	r.header = d.header
	r.ticks = d.ticks
	r.values = d.values
	r.events = d.events
	r.length = d.length
	return r
