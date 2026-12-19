class_name RacePanel
extends Control
## Race-only timing and sightline. Kept outside the centre of the piste
## and the input overlay; one drawing pass, no controls spawned per gate.

const ICE := Color(0.41, 0.94, 0.83)
const CORAL := Color(1.0, 0.56, 0.48)
const MUTED := Color(0.78, 0.84, 0.91)
const GOLD := Color(1.0, 0.85, 0.3)
const SIDE := 20.0
const BEAT := 0.45

var font: Font
var bold: Font
var show_line := false
var aim := Vector2.ZERO
var _bg := StyleBoxFlat.new()
var _gate := -1
var _total := 0
var _red := false
var _missed := 0
var _split := ""
var _caption := ""
var _tint := Color.WHITE
var _miss := false
var _marks := PackedByteArray()
var _pulse := 0.0


func _ready() -> void:
	_bg.bg_color = Color(0.017, 0.046, 0.092, 0.84)
	_bg.set_corner_radius_all(14)
	mouse_filter = MOUSE_FILTER_IGNORE


## A new run can be on the same gate but against a different course's pace.
func reset_for_run() -> void:
	_gate = -1
	_total = 0
	show_line = false
	_pulse = 0.0
	queue_redraw()


func follow(pace: RacePace, gates: Array[Dictionary], index: int, missed: int,
		s: Skier, hints: bool, delta: float) -> void:
	_total = gates.size()
	_marks = pace.misses
	_missed = missed
	_pulse = maxf(_pulse - delta, 0.0)
	if index != _gate:
		_pulse = BEAT if index > _gate and _gate >= 0 else 0.0
		_gate = index
		_read_split(pace)
	if _gate < _total:
		var gate := gates[_gate]
		_red = gate.red
		aim = RacePace.approach(gate, s.pos, s.vel)
	else:
		aim = Vector2(maxf(Terrain.COURSE_LEN - s.pos.z, 0.0), NAN)
	show_line = hints and _gate < _total and not s.is_crashed
	queue_redraw()


func _read_split(pace: RacePace) -> void:
	var last := _gate - 1
	var known := last >= 0 and last < pace.splits.size()
	_tint = Color.WHITE
	_miss = known and _marks[last] != 0
	if not known:
		_split = "SET A PACE" if pace.target.is_empty() else "TO BEAT"
		_caption = "Finish a run" if pace.target.is_empty() else Hud.fmt_time(pace.target[-1])
	elif pace.target.is_empty():
		_split = Hud.fmt_time(pace.splits[last])
		_caption = "%02d   %s" % [_gate, "MISSED" if _miss else "CLEAR"]
		_tint = CORAL if _miss else ICE
	else:
		var gap := pace.splits[last] - pace.target[last]
		_split = RacePace.signed_time(gap) + " s"
		var level := absf(gap) < 0.005
		var status := "LEVEL" if level else ("AHEAD" if gap < 0.0 else "BEHIND")
		# A penalty may still leave you ahead. Don't congratulate the miss.
		_caption = "%02d   %s" % [_gate, "MISSED" if _miss else status]
		_tint = Color.WHITE if level else (ICE if gap < 0.0 else CORAL)


func _line(text: String, y: float, size_px: int, color: Color, right := false, heavy := false) -> void:
	draw_string(bold if heavy else font, Vector2(SIDE, y), text,
			HORIZONTAL_ALIGNMENT_RIGHT if right else HORIZONTAL_ALIGNMENT_LEFT,
			size.x - SIDE * 2.0, size_px, color)


func _sector_caption() -> String:
	return "SECTOR  %d / %d" % [RacePace.sector_for_gate(_total, _gate) + 1, RacePace.SECTORS]


func _draw() -> void:
	if _total <= 0:
		return
	var width := size.x - 2.0 * SIDE
	var gate_color := (Color(1.0, 0.39, 0.32) if _red else Color(0.32, 0.72, 1.0)) if _gate < _total else GOLD
	var header := "GATE  %02d / %d" % [_gate + 1, _total] if _gate < _total else "FINISH"
	var y := 76.0 if show_line else 47.0
	draw_style_box(_bg, Rect2(0, 0, size.x, y + 86))
	_line(header, 35, 23, gate_color, false, true)
	_line("%d m" % ceili(aim.x), 35, 22, Color.WHITE, true)
	if show_line:
		var mid := Vector2(size.x * 0.5, 57.0)
		var half := width * 0.13
		draw_line(Vector2(SIDE, mid.y), Vector2(size.x - SIDE, mid.y), Color(1, 1, 1, 0.35), 3.0)
		draw_rect(Rect2(mid - Vector2(half, 6), Vector2(half * 2, 12)), Color(gate_color, 0.45))
		for side in [-1, 1]:
			var x: float = mid.x + half * side
			draw_line(Vector2(x, 47), Vector2(x, 67), gate_color, 4)
		if is_finite(aim.y):
			# The next gate can be well off line. Compress the *outside* of
			# the ruler, not the scoring window, and fade in the new target
			# rather than animating the dot across a fictitious safe line.
			var ratio := absf(aim.y) / RacePace.HALF_WINDOW
			var x := minf(1.0, ratio) * half
			if ratio > 1.0:
				var room := width * 0.5 - half
				x += room * (1.0 - exp(-(ratio - 1.0) * half / room))
			var dot := mid + Vector2(signf(aim.y) * x, 0)
			var alpha := smoothstep(0.0, 0.20, BEAT - _pulse)
			draw_circle(dot, 8.0, Color(0.01, 0.03, 0.06, alpha))
			draw_circle(dot, 6.0, Color(Color.WHITE if ratio <= 1.0 else GOLD, alpha))
	# One tick per gate. Bigger gaps mark the four timing sectors.
	var w := (width - (_total - 1) * 2.0 - (RacePace.SECTORS - 1) * 6.0) / _total
	for i in _total:
		var x := SIDE + i * (w + 2.0) + 6.0 * RacePace.sector_for_gate(_total, i)
		var c := Color(1, 1, 1, 0.18)
		if i < _marks.size():
			c = ICE if _marks[i] == 0 else CORAL
		elif i == _gate:
			c = Color.WHITE
		var pop := 7.0 * (_pulse / BEAT) if i == _gate - 1 else 0.0
		draw_rect(Rect2(x, y - pop, w, 7 + pop), c)
	var caption_tint := CORAL if _miss else _tint
	if _pulse > 0.0 and _gate <= _marks.size():
		var highlight := Rect2(size.x * 0.5, y + 16, width * 0.5 + 8, 37)
		draw_rect(highlight, Color(caption_tint, 0.22 * _pulse / BEAT))
	_line(_split, y + 45, 26, _tint, false, true)
	_line(_caption, y + 44, 20, caption_tint, true)
	_line(_sector_caption(), y + 70, 17, MUTED)
	_line("%d MISSED" % _missed, y + 70, 17, MUTED if _missed == 0 else CORAL, true)
