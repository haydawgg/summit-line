class_name JumpCard
extends Control
## Draw on state changes only. Keep the centre of the chase view clear.
const INK := Color("0e2134f4")
const DIM := Color("b5c7d8")
const ICE := Color("62efd4")
const GOLD := Color("ffdc5e")
const PANEL_HEIGHT := 558.0
const PIN_WIDTH := 140.0
const PIN_HEIGHT := 38.0
const PIN_RISE := 98.0
const PIN_MARGIN := PIN_WIDTH * 0.5 + 14.0
const TILE := Color("263c50")
const RED := Color("ff9986")
const PAD := 32.0
const WIDTH := 568.0
const INNER := WIDTH - PAD * 2.0

var _session: JumpSession
var _font: Font
var _bold: Font
var _hints := true
var _cam: Camera3D
var _lip: Vector3
var _end: Vector3
var _entry: Tween


func setup(hud: Hud, session: JumpSession) -> void:
	_session = session
	_font = hud.font_reg
	_bold = hud.font_bold
	mouse_filter = MOUSE_FILTER_IGNORE
	hide()
	hud.add_child(self)
	hud.move_child(self, hud.pause_box.get_index())
	get_viewport().size_changed.connect(_refit)


func _refit() -> void:
	if visible:
		refresh(_hints)


func preview(cam: Camera3D, lip: Vector3, end: Vector3) -> void:
	_cam = cam
	_lip = lip
	_end = end
	refresh(_hints)


func reveal(hints: bool) -> void:
	refresh(hints)
	var goal := position
	position.y += 18.0
	modulate.a = 0.0
	_entry = create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_entry.tween_property(self, "position", goal, 0.2)
	_entry.tween_property(self, "modulate:a", 1.0, 0.16)


func refresh(hints: bool) -> void:
	if _entry != null:
		_entry.kill()
		_entry = null
	modulate.a = 1.0
	var j := _session
	visible = j.active or j.picking
	if not visible:
		return
	_hints = hints
	if j.picking or j.outcome != "":
		# Keep the authored placement if it fits. Leave room for the 18-unit
		# reveal so the return-to-menu prompt stays visible even at 130%.
		position = Vector2(54, clampf(get_viewport_rect().size.y - PANEL_HEIGHT - 24.0, 0.0, 164.0))
	else:
		position = Vector2(38, 32)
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
		var status := "REPLAY" if j.playback else "TRY %02d" % (j.tries[i] + 1)
		if not j.report.is_empty() and j.report.result in ["clean", "sketchy"]:
			status = j.trick if j.trick != "" else "TOUCHDOWN"
		_text(22, 34, "%s JUMP    /    %s" % [size_name, status], 22, ICE, 300)
		var keys := "C / L3   View       R / Y   Retry" if j.playback else "R / Y   Retry       J / X   Jumps"
		_text(22, 64, keys, 18, Color.WHITE, 300)
		return
	draw_rect(Rect2(0, 0, WIDTH, PANEL_HEIGHT), INK)
	draw_rect(Rect2(0, 0, WIDTH, 5), ICE)
	if j.picking:
		_picker(j, i)
	else:
		_result(j, size_name)
	var completed := 0
	_text(PAD + 230, 326, "BEST   %s PTS" % Hud.fmt_int(j.best[i]), 18, DIM,
			INNER - 230.0, false, HORIZONTAL_ALIGNMENT_RIGHT)
	for n in 3:
		var x := PAD + n * 172.0
		var earned := bool(j.stamps[i] & (1 << n))
		if earned:
			completed += 1
		var new_goal := not j.picking and bool(j.gained & (1 << n))
		draw_rect(Rect2(x, 342, 160, 48), ICE if earned else TILE)
		var goal: String = ["LAND", "GRAB", "180° / FLIP"][n]
		_text(x, 374, ("+ " if earned else "") + goal, 20, INK if earned else DIM,
				160, false, HORIZONTAL_ALIGNMENT_CENTER)
		if new_goal:
			draw_rect(Rect2(x, 390, 160, 4), GOLD)
	_text(PAD, 326, "CLEAN GOALS    %d / 3" % completed, 18, DIM)
	draw_rect(Rect2(PAD, 415, INNER, 1), TILE)
	if j.picking:
		_text(PAD, 463, "SPACE / A    Drop in", 26, GOLD)
		_text(PAD, 507, "← → / D-pad    Select         Esc / B    Back", 20, Color.WHITE)
	else:
		_text(PAD, 460, "R / Y    Retry           J / X    Jumps", 24, GOLD)
		_text(PAD, 497, "F6 / L3    Replay         F5    Save replay", 20)
		_text(PAD, 530, "Backspace / Back    Park menu", 18, DIM)


## Canvas-local marker captions. Keep them clear of the picker and one
## another at large UI scales; their stems still end at the actual snow.
func _pin_tops(lip: Vector2, end: Vector2) -> PackedVector2Array:
	var a := lip - Vector2(0, PIN_RISE)
	var b := end - Vector2(0, PIN_RISE)
	var edge := PIN_MARGIN - position.x
	var right := get_viewport_rect().size.x - position.x - PIN_MARGIN
	var left := edge
	if (a.y > 0 and a.y - PIN_HEIGHT < PANEL_HEIGHT) or (b.y > 0 and b.y - PIN_HEIGHT < PANEL_HEIGHT):
		left = WIDTH + PIN_MARGIN
	var gap := PIN_WIDTH + 8.0
	if right - left < gap:
		# No room to the right of the panel: use the clear strip above it.
		left = edge
		a.y = -12.0
		b.y = a.y
		if right - left < gap:
			a.y -= PIN_HEIGHT + 8.0
			a.x = clampf(a.x, left, right)
			b.x = clampf(b.x, left, right)
			return PackedVector2Array([a, b])
	a.x = clampf(a.x, left, right - gap)
	b.x = clampf(b.x, a.x + gap, right)
	return PackedVector2Array([a, b])


func _pin(p: Vector2, top: Vector2, label: String, color: Color) -> void:
	draw_line(p, top, INK, 5.0, true)
	draw_line(p, top, color, 2.0, true)
	draw_circle(p, 9.0, INK)
	draw_circle(p, 5.0, color)
	draw_rect(Rect2(top - Vector2(PIN_WIDTH * 0.5, PIN_HEIGHT), Vector2(PIN_WIDTH, PIN_HEIGHT)), INK)
	_text(top.x - PIN_WIDTH * 0.5, top.y - 12, label, 19, color, PIN_WIDTH, false, HORIZONTAL_ALIGNMENT_CENTER)


func _picker(j: JumpSession, i: int) -> void:
	var lip := _cam.unproject_position(_lip) - position
	var end := _cam.unproject_position(_end) - position
	var tops := _pin_tops(lip, end)
	_pin(lip, tops[0], "TAKEOFF", GOLD)
	_pin(end, tops[1], "DECK END", ICE)
	_text(PAD, 51, "FREESTYLE PARK    /    PRACTICE", 18, ICE)
	_text(PAD, 113, "Jump Sessions", 52)
	for n in JumpSession.SIZES.size():
		var x := PAD + n * 128
		draw_rect(Rect2(x, 146, 120, 66), GOLD if n == i else TILE)
		_text(x, 190, JumpSession.SIZES[n], 30, INK if n == i else DIM,
				120, false, HORIZONTAL_ALIGNMENT_CENTER)
	_text(PAD, 251, "%.0f m deck    /    %.0f km/h start    /    %d %s" %
			[j.ramp.t, JumpSession.SPEEDS[i] * 3.6, j.tries[i], "try" if j.tries[i] == 1 else "tries"], 23)
	_text(PAD, 283, "Clear the deck and land clean. Goals are saved.", 19, DIM, INNER, true)


func _result(j: JumpSession, size_name: String) -> void:
	_text(PAD, 51, "%s JUMP    /    %s" % [size_name,
			"REPLAY" if j.playback else "ATTEMPT %02d" % j.tries[j.selected]], 18, ICE)
	_text(PAD, 112, j.outcome, 52, ICE if j.outcome == "CLEAN" else RED)
	if j.trick != "":
		_text(PAD, 155, "%s    +%s" % [j.trick, Hud.fmt_int(j.points)], 25, GOLD)
	if j.report.is_empty():
		_text(PAD, 170, "No completed jump on the %s kicker." % size_name, 22, DIM)
		_text(PAD, 213, "Target: clear the %.0f m deck." % j.ramp.t, 22, DIM)
	else:
		var r := j.report
		_text(PAD, 199, "POP    %s        AIR    %.2f s" % [j.pop_label(), r.air], 21)
		if r.has("tilt"):
			_text(PAD, 234, "TILT    %.0f°              OFF LINE    %.0f°" % [r.tilt, r.yaw_err], 21, DIM)
	if _hints:
		_text(PAD, 280, j.tip(), 20, Color.WHITE, INNER, true)
