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
		var action := "Best single line wins   ·   R / Y ends this run"
		if jam.playback:
			action = "F6 / X   Back to scorecards" if jam.selected >= 0 else "R / Y   Back to the live Jam"
		_label(pos + Vector2(20, 90), action, 16, DIM, false)
		return
	var take := jam.shown_take()
	if take == null:
		return
	_draw_scorecard(take)


func _draw_scorecard(take: ParkJam.Take) -> void:
	var pos := (get_viewport_rect().size - Vector2(622, 474)) * 0.5
	var local := jam.selected >= 0
	var winner := jam.series_winner() if local else -1
	draw_rect(Rect2(pos, Vector2(622, 474)), INK)
	draw_rect(Rect2(pos, Vector2(622, 5)), ICE)
	var heading := "PARK JAM  /  RUN %d OF 3" % take.number
	if jam.playback and take.replay == jam.result.replay:
		heading = "REPLAY  /  " + heading
	_label(pos + Vector2(26, 40), heading, 21, ICE)
	_label(pos + Vector2(26, 84), Hud.fmt_int(ParkJam.total(take.points)) + " PTS", 37)
	_label(pos + Vector2(340, 81), take.reason, 20, SUN)
	_label(pos + Vector2(26, 120), "FEATURE", 17, DIM)
	_label(pos + Vector2(277, 120), "THIS RUN", 17, DIM)
	_label(pos + Vector2(423, 120), "PRIOR BEST", 17, DIM)
	for i in 3:
		var y := 156 + i * 37
		draw_line(pos + Vector2(26, y - 25), pos + Vector2(596, y - 25), Color("354b5f"))
		var feature: String = take.route.to_upper() if i == 1 and take.route != "" else ParkJam.LABELS[i]
		_label(pos + Vector2(26, y), feature, 21)
		_label(pos + Vector2(277, y), str(take.points[i]) if take.landed[i] else "0  ·  MISS", 20, Color.WHITE if take.landed[i] else DIM)
		var prior := "—" if take.reference.is_empty() else str(take.reference[i])
		if i == 1 and take.reference_route != "" and take.reference_route != take.route:
			prior += "  ·  " + ("BOX" if take.reference_route == "long box" else "RAIL")
		_label(pos + Vector2(423, y), prior, 20, DIM)
	if local:
		_label(pos + Vector2(26, 266), "SERIES TAKES", 17, DIM)
		if jam.takes.size() > 1:
			_label(pos + Vector2(239, 266), "←  →  /  D-PAD   SELECT A RUN", 16, DIM)
		for i in ParkJam.TRIES:
			var start := pos + Vector2(26 + i * 192, 278)
			var cell := Rect2(start, Vector2(183, 58))
			var current := i == jam.selected
			draw_rect(cell, Color("244653") if current else Color("192e42"))
			if current:
				draw_rect(cell, ICE, false, 2.0)
			_label(start + Vector2(10, 22), "RUN %d" % (i + 1), 15, ICE if current else DIM)
			if i == winner:
				_label(start + Vector2(116, 22), "BEST", 15, SUN)
			var value := Hud.fmt_int(ParkJam.total(jam.takes[i].points)) + " pts" if i < jam.takes.size() else "Not skied"
			_label(start + Vector2(10, 47), value, 19, Color.WHITE if i < jam.takes.size() else DIM)
	else:
		_label(pos + Vector2(26, 290), "RECORDED LINE", 19, ICE)
		_label(pos + Vector2(26, 321), "Watching a replay does not use a try or replace your best.", 18, DIM, false)
	var again := "NEXT ATTEMPT" if jam.takes.size() in [1, 2] else "NEW JAM"
	_label(pos + Vector2(26, 376), "R / Y   " + again, 24, ICE)
	_label(pos + Vector2(26, 416), "F6 / L3   Watch run %d      F5 / X   Save run %d" % [take.number, take.number], 20)
	_label(pos + Vector2(26, 451), "Backspace / Back   Return to title", 17, DIM, false)
