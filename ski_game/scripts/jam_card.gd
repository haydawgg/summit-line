class_name JamCard
extends Control
## Compact programme during the run; a complete scorecard only once stopped.
const INK := Color("102338f4")
const ICE := Color("65eed6")
const DIM := Color("c3d2df")
const SUN := Color("ffdb70")

var jam: ParkJam
var hud: Hud
var stage := -1


func setup(owner_hud: Hud, judge: ParkJam) -> void:
	hud = owner_hud
	jam = judge
	mouse_filter = MOUSE_FILTER_IGNORE
	hide()
	hud.add_child(self)
	hud.move_child(self, hud.pause_box.get_index())


func refresh(z: float) -> void:
	visible = jam.active
	if not visible:
		stage = -1
		return
	var next := 0 if z <= jam.ramps[0].lip + jam.ramps[0].t + 8.0 else (1 if z < jam.ramps[1].z0 - 58.0 else 2)
	if next != stage:
		stage = next
		queue_redraw()


func _label(at: Vector2, s: String, px: int, tint := Color.WHITE, bold := true) -> void:
	draw_string(hud.font_bold if bold else hud.font_reg, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, tint)


func _draw() -> void:
	if not jam.active:
		return
	var final := jam.reason != ""
	var replay := "REPLAY   /   " if jam.playback else ""
	var tag := "%sPARK JAM     /     RUN  %d OF 3" % [replay, jam.attempt]
	var pos := Vector2(38, 30)
	if not final:
		draw_rect(Rect2(pos, Vector2(410, 105)), INK)
		draw_rect(Rect2(pos, Vector2(5, 105)), ICE)
		_label(pos + Vector2(20, 29), tag, 19, ICE)
		var cues := ["01   M KICKER  ·  Stay central", "02   BOX LEFT  /  RAIL RIGHT", "03   L KICKER  ·  Back to centre"]
		_label(pos + Vector2(20, 63), cues[clampi(stage, 0, 2)], 22)
		var action := "R / Y   Back to the live Jam" if jam.playback else "Best single line wins   ·   R / Y ends this run"
		_label(pos + Vector2(20, 90), action, 16, DIM, false)
		return
	var view := get_viewport_rect().size
	pos = Vector2((view.x - 580.0) / 2.0, (view.y - 448.0) / 2.0)
	draw_rect(Rect2(pos, Vector2(580, 448)), INK)
	draw_rect(Rect2(pos, Vector2(580, 5)), ICE)
	_label(pos + Vector2(28, 43), tag, 22, ICE)
	_label(pos + Vector2(28, 87), Hud.fmt_int(ParkJam.total(jam.points)) + " PTS", 38)
	_label(pos + Vector2(304, 82), jam.reason, 20, SUN)
	_label(pos + Vector2(28, 129), "FEATURE", 17, DIM)
	_label(pos + Vector2(265, 129), "THIS RUN", 17, DIM)
	_label(pos + Vector2(405, 129), "PRIOR BEST", 17, DIM)
	for i in 3:
		var y := 167 + i * 41
		draw_line(pos + Vector2(28, y - 28), pos + Vector2(549, y - 28), Color("354b5f"))
		var name: String = jam.route.to_upper() if i == 1 and jam.route != "" else ParkJam.LABELS[i]
		_label(pos + Vector2(28, y), name, 22)
		_label(pos + Vector2(265, y), str(jam.points[i]) if jam.landed[i] else "0  ·  MISS", 20, Color.WHITE if jam.landed[i] else DIM)
		var prior := "—" if jam.reference.is_empty() else str(jam.reference[i])
		if i == 1 and jam.reference_route != "" and jam.reference_route != jam.route:
			prior += "  ·  " + ("BOX" if jam.reference_route == "long box" else "RAIL")
		_label(pos + Vector2(405, y), prior, 20, DIM)
	var winner := jam.series_winner()
	var line := "One line counts. Missed features earn zero."
	if not jam.playback and winner >= 0:
		line = "SERIES BEST:  RUN %d   ·   %s PTS" % [winner + 1, Hud.fmt_int(ParkJam.total(jam.attempts[winner]))]
	_label(pos + Vector2(28, 294), line, 21, SUN)
	if not jam.playback and jam.attempts.size() > 1:
		var totals: Array[String] = []
		for i in jam.attempts.size():
			totals.append("R%d  %s" % [i + 1, Hud.fmt_int(ParkJam.total(jam.attempts[i]))])
		_label(pos + Vector2(28, 327), "     /     ".join(totals), 17, DIM)
	var again := "NEXT ATTEMPT" if jam.attempts.size() in [1, 2] else "NEW JAM"
	_label(pos + Vector2(28, 376), "R / Y   " + again, 24, ICE)
	_label(pos + Vector2(28, 414), "F6 / L3   Replay      F5   Save      Backspace / Back   Title", 18, DIM, false)
