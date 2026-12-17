class_name JumpCard
extends Control
## Draw on state changes only. Keep the centre of the chase view clear.
const INK := Color("0e2134f4")
const DIM := Color("b5c7d8")
const ICE := Color("62efd4")
const GOLD := Color("ffdc5e")
const TILE := Color("263c50")
const RED := Color("ff9986")
const PAD := 32.0
const WIDTH := 568.0
const INNER := WIDTH - PAD * 2.0

var _session: JumpSession
var _font: Font
var _bold: Font
var _hints := true


func setup(hud: Hud, session: JumpSession) -> void:
	_session = session
	_font = hud.font_reg
	_bold = hud.font_bold
	mouse_filter = MOUSE_FILTER_IGNORE
	hide()
	hud.add_child(self)
	hud.move_child(self, hud.pause_box.get_index())


func refresh(hints: bool) -> void:
	var j := _session
	visible = j.active or j.picking
	if not visible:
		return
	_hints = hints
	position = Vector2(54, 164) if j.picking or j.outcome != "" else Vector2(38, 32)
	queue_redraw()


func _text(x: float, y: float, value: String, px: int, color := Color.WHITE,
		width := INNER, regular := false, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var font := _font if regular else _bold
	while px > 15 and font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > width:
		px -= 1
	draw_string(font, Vector2(x, y), value, align, width, px, color)


func _draw() -> void:
	var j := _session
	var i := j.selected
	var size_name: String = JumpSession.SIZES[i]
	if not j.picking and j.outcome == "":
		draw_rect(Rect2(0, 0, 342, 84), INK)
		draw_rect(Rect2(0, 0, 5, 84), ICE)
		_text(22, 34, "%s JUMP    /    %s" % [size_name,
				"REPLAY" if j.playback else "TRY %02d" % (j.tries[i] + 1)], 22, ICE)
		_text(22, 64, "R / Y   Retry       J / X   Jumps", 18, Color.WHITE, 300)
		return
	draw_rect(Rect2(0, 0, WIDTH, 558), INK)
	draw_rect(Rect2(0, 0, WIDTH, 5), ICE)
	if j.picking:
		_picker(j, i)
	else:
		_result(j, size_name)
	_text(PAD, 326, "CLEAN GOALS", 18, DIM)
	_text(PAD + 230, 326, "BEST   %s PTS" % Hud.fmt_int(j.best[i]), 18, DIM,
			INNER - 230.0, false, HORIZONTAL_ALIGNMENT_RIGHT)
	for n in 3:
		var x := PAD + n * 172.0
		var earned := bool(j.stamps[i] & (1 << n))
		var new_goal := not j.picking and bool(j.gained & (1 << n))
		draw_rect(Rect2(x, 342, 160, 48), ICE if earned else TILE)
		_text(x, 374, ["LAND", "GRAB", "180° / FLIP"][n], 20, INK if earned else DIM,
				160, false, HORIZONTAL_ALIGNMENT_CENTER)
		if new_goal:
			draw_rect(Rect2(x, 390, 160, 4), GOLD)
	draw_rect(Rect2(PAD, 415, INNER, 1), TILE)
	if j.picking:
		_text(PAD, 463, "SPACE / A    Drop in", 26, GOLD)
		_text(PAD, 507, "← → / D-pad    Select         Esc / B    Back", 20, Color.WHITE)
	else:
		_text(PAD, 460, "R / Y    Retry           J / X    Jumps", 24, GOLD)
		_text(PAD, 497, "F6 / L3    Replay         F5    Save replay", 20)
		_text(PAD, 530, "Backspace / Back    Park menu", 18, DIM)


func _picker(j: JumpSession, i: int) -> void:
	_text(PAD, 51, "FREESTYLE PARK    /    PRACTICE", 18, ICE)
	_text(PAD, 113, "Jump Sessions", 52)
	for n in JumpSession.SIZES.size():
		var x := PAD + n * 128
		draw_rect(Rect2(x, 146, 120, 66), GOLD if n == i else TILE)
		_text(x, 190, JumpSession.SIZES[n], 30, INK if n == i else DIM,
				120, false, HORIZONTAL_ALIGNMENT_CENTER)
	_text(PAD, 251, "%.0f m deck    /    %.0f km/h start    /    %d tries" %
			[j.ramp.t, JumpSession.SPEEDS[i] * 3.6, j.tries[i]], 23)
	_text(PAD, 283, "Clear the deck and land clean. Goals last this session.", 19, DIM, INNER, true)


func _result(j: JumpSession, size_name: String) -> void:
	_text(PAD, 51, "%s JUMP    /    %s" % [size_name,
			"REPLAY" if j.playback else "ATTEMPT %02d" % j.tries[j.selected]], 18, ICE)
	_text(PAD, 112, j.outcome, 52, ICE if j.outcome == "CLEAN" else RED)
	if j.trick != "":
		_text(PAD, 155, "%s    +%s" % [j.trick, Hud.fmt_int(j.points)], 25, GOLD)
	if not j.report.is_empty():
		var r := j.report
		var timing := "No pop" if r.pop < 0.0 else "%+.0f ms" % (r.timing * 1000.0)
		_text(PAD, 199, "POP    %s           AIR    %.2f s" % [timing, r.air], 21)
		if r.has("tilt"):
			_text(PAD, 234, "TILT    %.0f°              OFF LINE    %.0f°" % [r.tilt, r.yaw_err], 21, DIM)
	if _hints:
		_text(PAD, 280, j.tip(), 20, Color.WHITE, INNER, true)
