class_name Hud
extends CanvasLayer

# A blended overlay handles vignette and flash without copying the screen.
const OVERLAY_SHADER := """
shader_type canvas_item;
uniform float flash = 0.0;
void fragment() {
	float r = length((SCREEN_UV - 0.5) * vec2(1.5, 1.0));
	float alpha = mix(0.26 * smoothstep(0.3, 1.1, r), 1.0, flash);
	COLOR = vec4(vec3(flash / max(alpha, 0.0001)), alpha);
}
"""

const BLUR_SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float speed_fx = 0.0;
void fragment() {
	vec2 c = SCREEN_UV - 0.5;
	float r = length(c * vec2(1.5, 1.0));
	float m = smoothstep(0.22, 0.9, r) * speed_fx;
	vec3 col = textureLod(screen_tex, SCREEN_UV, 0.0).rgb;
	if (m > 0.001) {
		for (int i = 1; i <= 7; i++) {
			col += textureLod(screen_tex, SCREEN_UV - c * (float(i) * 0.006 * m), 0.0).rgb;
		}
		col /= 8.0;
	}
	COLOR = vec4(col, 1.0);
}
"""


## Live view of both sticks, triggers and bumpers (F1).
class InputPad extends Control:
	var lx := 0.0
	var ly := 0.0
	var rx := 0.0
	var ry := 0.0
	var lt := 0.0
	var rt := 0.0
	var lb := false
	var rb := false
	var state_text := ""
	var font: Font

	func _draw() -> void:
		var bg := Color(0.02, 0.05, 0.1, 0.45)
		draw_rect(Rect2(Vector2.ZERO, size), bg)
		var c1 := Vector2(62, 70)
		var c2 := Vector2(size.x - 62, 70)
		for c in [c1, c2]:
			draw_arc(c, 38, 0, TAU, 40, Color(1, 1, 1, 0.5), 2.0, true)
		draw_circle(c1 + Vector2(lx, -ly) * 34.0, 9, Color(1.0, 0.6, 0.3))
		draw_circle(c2 + Vector2(rx, -ry) * 34.0, 9, Color(0.4, 0.8, 1.0))
		var mid := size.x * 0.5
		draw_rect(Rect2(mid - 22, 32, 14, 76), Color(1, 1, 1, 0.15))
		draw_rect(Rect2(mid - 22, 32 + 76 * (1.0 - lt), 14, 76 * lt), Color(1.0, 0.6, 0.3))
		draw_rect(Rect2(mid + 8, 32, 14, 76), Color(1, 1, 1, 0.15))
		draw_rect(Rect2(mid + 8, 32 + 76 * (1.0 - rt), 14, 76 * rt), Color(0.4, 0.8, 1.0))
		draw_rect(Rect2(20, 8, 60, 12), Color(1, 0.85, 0.3) if lb else Color(1, 1, 1, 0.15))
		draw_rect(Rect2(size.x - 80, 8, 60, 12), Color(1, 0.85, 0.3) if rb else Color(1, 1, 1, 0.15))
		if font:
			draw_string(font, Vector2(mid - 30, 124), "LT", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, 0.7))
			draw_string(font, Vector2(mid + 6, 124), "RT", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, 0.7))
			draw_string(font, Vector2(c1.x - 40, 124), "LEGS", HORIZONTAL_ALIGNMENT_CENTER, 80, 11, Color(1, 1, 1, 0.7))
			draw_string(font, Vector2(c2.x - 40, 124), "UPPER", HORIZONTAL_ALIGNMENT_CENTER, 80, 11, Color(1, 1, 1, 0.7))
			draw_string(font, Vector2(0, size.y - 10), state_text, HORIZONTAL_ALIGNMENT_CENTER, size.x, 12, Color(1, 1, 1, 0.9))


## Signed lean, not a progress bar: the cursor follows the skier’s actual balance.
class RailBalance extends Control:
	var lean := 0.0

	func _draw() -> void:
		var edge := Color(1.0, 0.45, 0.4)
		var w := size.x
		draw_rect(Rect2(0, 6, w, 5), Color(1, 1, 1, 0.32))
		for x in [0.0, w * 0.875]:
			draw_rect(Rect2(x, 6, w * 0.125, 5), edge)
		draw_rect(Rect2(w * 0.5 - 1, 1, 2, 15), Color.WHITE)
		var cursor := w * (lean + 1.0) * 0.5
		draw_rect(Rect2(cursor - 6, 0, 12, 17), Color(0.02, 0.05, 0.1))
		draw_rect(Rect2(cursor - 4, 2, 8, 13), edge if absf(lean) >= 0.75 else Hud.ACCENT)


## First-line approach: where the current track would cross the box entrance.
## Give small misses more space without losing the direction of a wide miss.
class BoxAim extends Control:
	var miss := 0.0
	var half_width := 0.0

	func _x(meters: float) -> float:
		return size.x * 0.5 * (1.0 + meters / (3.0 + absf(meters)))

	func _draw() -> void:
		draw_rect(Rect2(0, 7, size.x, 3), Color(1, 1, 1, 0.3))
		var left := _x(-half_width)
		var right := _x(half_width)
		draw_rect(Rect2(left, 3, right - left, 11), Color(0.0, 0.9, 0.8, 0.45))
		for x in [left, right]:
			draw_rect(Rect2(x - 1, 1, 2, 15), Color.WHITE)
		var dot := Vector2(_x(miss), 8.5)
		draw_circle(dot, 8.0, Color(0.02, 0.05, 0.1), true, -1.0, true)
		draw_circle(dot, 6.0, Hud.ACCENT, true, -1.0, true)


## Jump telemetry (F7): pop and spin-release timing against the lip, coil,
## takeoff rates, and how close the landing came to each crash limit.
class TelemetryPanel extends Control:
	const EARLY := -0.25
	const LATE := 0.12
	var font: Font
	var jumps: Array[Dictionary] = []

	func _text(x: float, y: float, t: String, col := Color(1, 1, 1, 0.9), size := 13) -> void:
		draw_string(font, Vector2(x, y), t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

	# A 0..max bar with optional markers (fractions of max).
	func _bar(x: float, y: float, w: float, v: float, mx: float, col: Color, marks: Array = []) -> void:
		draw_rect(Rect2(x, y, w, 8), Color(1, 1, 1, 0.14))
		draw_rect(Rect2(x, y, w * clampf(v / mx, 0.0, 1.0), 8), col)
		for m in marks:
			draw_rect(Rect2(x + w * float(m), y - 2, 2, 12), Color(1, 1, 1, 0.75))

	func _result_color(r: String) -> Color:
		match r:
			"clean": return Color(0.45, 1.0, 0.55)
			"sketchy": return Color(1.0, 0.82, 0.3)
			"rail": return Color(0.5, 0.8, 1.0)
		return Color(1.0, 0.45, 0.4)

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.05, 0.1, 0.6))
		if font == null:
			return
		var lx := 12.0
		var bx := 78.0
		var bw := size.x - bx - 70.0
		var vx := size.x - 62.0
		_text(lx, 20, "JUMP TELEMETRY   F7", Color(1, 1, 1, 0.6), 12)
		if jumps.is_empty():
			_text(lx, 46, "no jumps yet")
			return
		var j: Dictionary = jumps[jumps.size() - 1]
		var y := 44.0
		var res := String(j.result)
		_text(lx, y, "%s   %d km/h   %.0f°" % [String(j.source).to_upper(), int(float(j.speed) * 3.6), float(j.angle)])
		_text(size.x - 86, y, res.to_upper(), _result_color(res), 14)
		# Pop timing: the lip is the white line; early is left, late is right.
		y += 26
		_text(lx, y + 9, "POP")
		draw_rect(Rect2(bx, y, bw, 10), Color(1, 1, 1, 0.14))
		var lip_x := bx + bw * (-EARLY / (LATE - EARLY))
		draw_rect(Rect2(lip_x - 1, y - 4, 2, 18), Color(1, 1, 1, 0.85))
		_text(bx, y + 26, "early", Color(1, 1, 1, 0.4), 10)
		_text(bx + bw - 22, y + 26, "late", Color(1, 1, 1, 0.4), 10)
		var t := float(j.timing)
		if float(j.pop) < 0.0:
			_text(vx, y + 9, "none", Color(1, 1, 1, 0.55), 11)
		elif is_nan(t):
			_text(vx, y + 9, "flat", Color(1, 1, 1, 0.55), 11)
		else:
			var tx := bx + bw * clampf((t - EARLY) / (LATE - EARLY), 0.0, 1.0)
			draw_circle(Vector2(tx, y + 5), 6, Color(1.0, 0.85, 0.3))
			_text(vx, y + 9, "%+.0f ms" % (t * 1000.0), Color(1.0, 0.85, 0.3), 11)
		# Spin release timing: when the wind-up was let go relative to the lip.
		y += 38
		_text(lx, y + 9, "SPIN")
		draw_rect(Rect2(bx, y, bw, 10), Color(1, 1, 1, 0.14))
		draw_rect(Rect2(lip_x - 1, y - 4, 2, 18), Color(1, 1, 1, 0.85))
		_text(bx, y + 26, "early", Color(1, 1, 1, 0.4), 10)
		_text(bx + bw - 22, y + 26, "late", Color(1, 1, 1, 0.4), 10)
		var st := float(j.get("spin_timing", NAN))
		if not is_nan(st):
			var sx := bx + bw * clampf((st - EARLY) / (LATE - EARLY), 0.0, 1.0)
			draw_circle(Vector2(sx, y + 5), 6, Color(0.55, 0.85, 1.0))
			_text(vx, y + 9, "%+.0f ms" % (st * 1000.0), Color(0.55, 0.85, 1.0), 11)
		elif absf(float(j.get("coil", 0.0))) > 0.05:
			_text(vx, y + 9, "held", Color(1.0, 0.6, 0.4), 11)
		elif absf(float(j.get("spin_q", 0.0))) > 0.01:
			_text(vx, y + 9, "rail", Color(1, 1, 1, 0.55), 11)
		else:
			_text(vx, y + 9, "none", Color(1, 1, 1, 0.55), 11)
		y += 38
		_text(lx, y + 9, "CHARGE")
		_bar(bx, y, bw, maxf(float(j.pop), 0.0), 1.0, Color(1.0, 0.6, 0.3))
		_text(vx, y + 9, "%.0f%%" % (maxf(float(j.pop), 0.0) * 100.0), Color(1, 1, 1, 0.7), 11)
		y += 20
		_text(lx, y + 9, "COIL")
		var coil := absf(float(j.get("coil", j.get("wind", 0.0))))
		_bar(bx, y, bw, coil, 1.0, Color(0.4, 0.8, 1.0))
		draw_rect(Rect2(bx + bw * clampf(float(j.wind_peak), 0.0, 1.0) - 1, y - 2, 2, 12), Color(1, 1, 1, 0.75))
		_text(vx, y + 9, "%.0f%%" % (coil * 100.0), Color(1, 1, 1, 0.7), 11)
		y += 30
		_text(lx, y, "takeoff spin %+.0f°/s   flip %+.0f°/s" % [float(j.spin_rate), float(j.flip_rate)], Color(1, 1, 1, 0.85), 12)
		y += 18
		_text(lx, y, "air %.2f s   rotation %+.0f°   flips %+.2f" % [float(j.air), float(j.spin), float(j.flip)], Color(1, 1, 1, 0.85), 12)
		if j.has("tilt"):
			# Landing margins: the tick marks where a landing turns sketchy.
			for row in [["TILT", float(j.tilt), float(j.tol_tilt), "%.0f/%.0f°"], ["YAW", float(j.yaw_err), float(j.tol_yaw), "%.0f/%.0f°"],
					["IMPACT", float(j.impact), 15.0, "%.1f/%.0f"]]:
				y += 20
				_text(lx, y + 9, row[0])
				var frac: float = row[1] / row[2]
				var col := Color(0.45, 1.0, 0.55) if frac < 0.55 else (Color(1.0, 0.82, 0.3) if frac <= 1.0 else Color(1.0, 0.45, 0.4))
				_bar(bx, y, bw, row[1], row[2], col, [0.55] if row[0] != "IMPACT" else [])
				_text(vx, y + 9, row[3] % [row[1], row[2]], Color(1, 1, 1, 0.7), 11)
		if j.has("reason") and res == "crash":
			y += 22
			_text(lx, y + 8, String(j.reason).left(54), Color(1.0, 0.55, 0.5), 11)
		# History, oldest first.
		y += 30
		_text(lx, y, "RECENT", Color(1, 1, 1, 0.55), 11)
		var first := maxi(jumps.size() - 6, 0)
		for i in range(first, jumps.size()):
			y += 17
			var h: Dictionary = jumps[i]
			var ht := float(h.timing)
			var tim := ("%+.0f ms" % (ht * 1000.0)) if not is_nan(ht) else ("no pop" if float(h.pop) < 0.0 else "flat")
			_text(lx, y, tim, Color(1, 1, 1, 0.8), 12)
			_text(lx + 72, y, "%+.0f°" % float(h.spin), Color(1, 1, 1, 0.8), 12)
			_text(lx + 132, y, "%.2f s" % float(h.air), Color(1, 1, 1, 0.8), 12)
			_text(size.x - 86, y, String(h.result), _result_color(String(h.result)), 12)

	func _fit() -> void:
		var h := 64.0
		if not jumps.is_empty():
			var j: Dictionary = jumps[jumps.size() - 1]
			h = 44.0 + 26.0 + 38.0 + 38.0 + 20.0 + 30.0 + 18.0
			if j.has("tilt"):
				h += 60.0
			if j.has("reason") and String(j.result) == "crash":
				h += 22.0
			h += 30.0 + 17.0 * mini(jumps.size(), 6) + 14.0
		custom_minimum_size.y = h
		offset_bottom = offset_top + h


var font_black: SystemFont
var font_bold: SystemFont
var font_reg: SystemFont

var post: ColorRect
var blur: ColorRect
var blur_enabled := true
var race_box: Control
var park_box: Control
var time_label: Label
var sub_label: Label
var speed_label: Label
var unit_label: Label
var race_panel: RacePanel
var progress_fill: ColorRect
var progress_bg: ColorRect
var score_label: Label
var combo_label: Label
var combo_bar: ColorRect
var park_info: Label
var assist_label: Label
var trick_label: Label
var trick_pts: Label
var trick_t := 0.0
const TRICK_DUR := 2.2
const POP_IN := 0.3
const POP_BACK := 1.7  # back-ease overshoot: ~5% past full size before settling
const COMBO_BUMP := 0.28
var _combo_t := COMBO_BUMP
var _combo_n := 0
var msg_label: Label
var msg_t := 0.0
var _msg_dur := 1.0
var count_label: Label
var count_t := 0.0
var title_box: Control
var title_hint: Label
var park_tab: Label
var race_tab: Label
var mode_tips: GridContainer
var title_hints: Label
var pause_hints: Label
var mode_desc: Label
var loading_label: Label
var finish_box: PanelContainer
var finish_vbox: VBoxContainer
var pause_box: Control
var menus: MenuPanel
var _pause_v: VBoxContainer
var _replay_notice: PanelContainer
var _replay_notice_label: Label
var _replay_notice_fade: Tween
var pad: InputPad
var telemetry: TelemetryPanel
var _t := 0.0
var _flash := 0.0
var _park := false
var line_practice := false
var line_landings: Array[bool] = [false, false, false]
var _pad_on := true
## Race layout shown on the title: name and its gate count.
var race_course := "CLASSIC"
var race_gates := 36

# Hints are presentation only. Neither input sampling nor replay data uses this state.
const ACCENT := Color(1.0, 0.85, 0.3)
const LIP_LOOKAHEAD := 2.1
const RELEASE_LEAD := 0.14 # cue just before the lip to allow time to react
# Calibrated on the opening S: the short drill reaches the ramp around 11 m/s,
# the full tucked run-in above 14. This is advice, not a physics limit.
const FAST_S_DOWNHILL_SPEED := 14.0
const FAST_S_POP_WINDOW := 3.6 # metres: on the ramp face, not at its foot
var hints_enabled := true
var hint_panel: ColorRect
var hint_title: Label
var hint_detail: Label
var hint_track: ColorRect
var hint_fill: ColorRect
var rail_meter: RailBalance
var box_aim: BoxAim
var _feedback_result := ""
var _feedback := ""
var _feedback_left := 0.0
var _skid_time := 0.0
var _skid_shown := false


func _screen_effect(code: String) -> ColorRect:
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	sm.shader = Shader.new()
	sm.shader.code = code
	rect.material = sm
	add_child(rect)
	return rect


func _ready() -> void:
	layer = 1
	font_black = _font(900)
	font_bold = _font(700)
	font_reg = _font(400)

	blur = _screen_effect(BLUR_SHADER)
	blur.visible = false
	post = _screen_effect(OVERLAY_SHADER)

	race_box = _full()
	add_child(race_box)
	park_box = _full()
	add_child(park_box)

	time_label = _label("0:00.00", 54, font_black, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_place(time_label, Control.PRESET_TOP_WIDE, 0, 22, 0, 100)
	race_box.add_child(time_label)
	sub_label = _label("", 20, font_bold, Color(1, 1, 1, 0.85), HORIZONTAL_ALIGNMENT_CENTER)
	_place(sub_label, Control.PRESET_TOP_WIDE, 0, 96, 0, 130)
	race_box.add_child(sub_label)
	race_panel = RacePanel.new()
	race_panel.font = font_bold
	race_panel.bold = font_black
	_place(race_panel, Control.PRESET_TOP_LEFT, 36, 32, 390, 194)
	race_box.add_child(race_panel)

	score_label = _label("0", 54, font_black, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_place(score_label, Control.PRESET_TOP_WIDE, 0, 22, 0, 100)
	park_box.add_child(score_label)
	combo_label = _label("", 22, font_bold, Color(1.0, 0.85, 0.3), HORIZONTAL_ALIGNMENT_CENTER)
	_place(combo_label, Control.PRESET_TOP_WIDE, 0, 98, 0, 128)
	park_box.add_child(combo_label)
	combo_bar = ColorRect.new()
	combo_bar.color = Color(1.0, 0.85, 0.3, 0.9)
	combo_bar.anchor_left = 0.5
	combo_bar.anchor_right = 0.5
	combo_bar.offset_top = 132
	combo_bar.offset_bottom = 135
	park_box.add_child(combo_bar)
	park_info = _label("", 17, font_bold, Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_LEFT)
	_place(park_info, Control.PRESET_BOTTOM_LEFT, 44, -224, 700, -194)
	park_box.add_child(park_info)

	progress_bg = ColorRect.new()
	progress_bg.color = Color(1, 1, 1, 0.22)
	progress_bg.anchor_left = 0.5
	progress_bg.anchor_right = 0.5
	progress_bg.offset_left = -170
	progress_bg.offset_right = 170
	progress_bg.offset_top = 16
	progress_bg.offset_bottom = 19
	add_child(progress_bg)
	progress_fill = ColorRect.new()
	progress_fill.color = Color(1, 1, 1, 0.95)
	progress_fill.size = Vector2(0, 3)
	progress_bg.add_child(progress_fill)

	speed_label = _label("0", 76, font_black, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
	_place(speed_label, Control.PRESET_BOTTOM_RIGHT, -360, -150, -48, -58)
	add_child(speed_label)
	unit_label = _label("KM/H", 18, font_bold, Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_RIGHT)
	_place(unit_label, Control.PRESET_BOTTOM_RIGHT, -360, -62, -50, -36)
	add_child(unit_label)
	assist_label = _label("", 14, font_bold, Color(1, 1, 1, 0.6), HORIZONTAL_ALIGNMENT_RIGHT)
	_place(assist_label, Control.PRESET_TOP_RIGHT, -420, 20, -30, 44)
	add_child(assist_label)

	trick_label = _label("", 34, font_black, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	trick_label.anchor_right = 1.0
	trick_label.anchor_top = 0.72
	trick_label.anchor_bottom = 0.72
	trick_label.offset_bottom = 50
	trick_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(trick_label)
	trick_pts = _label("", 24, font_bold, Color(1.0, 0.85, 0.3), HORIZONTAL_ALIGNMENT_CENTER)
	trick_pts.anchor_right = 1.0
	trick_pts.anchor_top = 0.72
	trick_pts.anchor_bottom = 0.72
	trick_pts.offset_top = 48
	trick_pts.offset_bottom = 84
	add_child(trick_pts)

	msg_label = _label("", 36, font_black, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	msg_label.anchor_right = 1.0
	msg_label.anchor_top = 0.24
	msg_label.anchor_bottom = 0.24
	msg_label.offset_bottom = 60
	add_child(msg_label)
	count_label = _label("", 150, font_black, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	count_label.anchor_right = 1.0
	count_label.anchor_top = 0.5
	count_label.anchor_bottom = 0.5
	count_label.offset_top = -150
	count_label.offset_bottom = 30
	add_child(count_label)

	pad = InputPad.new()
	pad.font = font_bold
	pad.anchor_top = 1.0
	pad.anchor_bottom = 1.0
	pad.offset_left = 40
	pad.offset_right = 340
	pad.offset_top = -184
	pad.offset_bottom = -28
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(pad)

	telemetry = TelemetryPanel.new()
	telemetry.font = font_bold
	telemetry.anchor_left = 1.0
	telemetry.anchor_right = 1.0
	telemetry.offset_left = -420
	telemetry.offset_right = -30
	telemetry.offset_top = 64
	telemetry.offset_bottom = 128
	telemetry.mouse_filter = Control.MOUSE_FILTER_IGNORE
	telemetry.visible = false
	add_child(telemetry)

	_build_hints()
	_build_title()
	_build_finish()
	_build_pause()
	menus = MenuPanel.new()
	add_child(menus)
	menus.setup(font_reg, font_black)
	menus.build_pause_row(_pause_v)
	_pause_v.add_child(_label("D-PAD / ARROWS   choose        A / ENTER   select        ESC / START   resume",
			17, font_bold, Color(1, 1, 1, 0.75), HORIZONTAL_ALIGNMENT_CENTER))
	_build_replay_notice()
	set_hints(true)
	race_box.visible = false
	park_box.visible = false


func _full() -> Control:
	var c := Control.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _place(c: Control, preset: int, l: float, t: float, r: float, b: float) -> void:
	c.set_anchors_and_offsets_preset(preset)
	c.offset_left = l
	c.offset_top = t
	c.offset_right = r
	c.offset_bottom = b


func _font(weight: int) -> SystemFont:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Segoe UI Variable Display", "Segoe UI", "Helvetica Neue", "Arial"])
	f.font_weight = weight
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	return f


func _label(text: String, size: int, font: Font, col: Color, align: HorizontalAlignment) -> Label:
	var l := Label.new()
	l.text = text
	var ls := LabelSettings.new()
	ls.font = font
	ls.font_size = size
	ls.font_color = col
	ls.shadow_size = maxi(4, size / 8)
	ls.shadow_color = Color(0.0, 0.03, 0.08, 0.35)
	ls.shadow_offset = Vector2(0, 2)
	l.label_settings = ls
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _build_title() -> void:
	title_box = _full()
	add_child(title_box)
	var shade := TextureRect.new()
	var gt := GradientTexture2D.new()
	var g := Gradient.new()
	g.set_color(0, Color(0.02, 0.05, 0.12, 0.78))
	g.set_color(1, Color(0.02, 0.05, 0.12, 0.0))
	gt.gradient = g
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0.66, 0)
	shade.texture = gt
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_box.add_child(shade)

	var v := VBoxContainer.new()
	v.anchor_bottom = 1.0
	v.offset_left = 80
	v.offset_right = 980
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 10)
	title_box.add_child(v)
	v.add_child(_label("A L P I N E   F R E E S T Y L E", 17, font_bold, Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_LEFT))
	v.add_child(_label("SUMMIT LINE", 96, font_black, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT))
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 24)
	v.add_child(tabs)
	park_tab = _label("FREESTYLE PARK", 27, font_black, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	race_tab = _label("GIANT SLALOM", 27, font_black, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	for tab in [park_tab, race_tab]:
		tabs.add_child(tab)
		var line := ColorRect.new()
		line.color = ACCENT
		_place(line, Control.PRESET_BOTTOM_WIDE, 0, 0, 0, 3)
		tab.add_child(line)
	mode_desc = _label("", 21, font_bold, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	v.add_child(mode_desc)
	mode_tips = GridContainer.new()
	mode_tips.columns = 2
	mode_tips.custom_minimum_size.y = 136
	mode_tips.add_theme_constant_override("h_separation", 24)
	mode_tips.add_theme_constant_override("v_separation", 6)
	for i in 3:
		mode_tips.add_child(_label("", 18, font_black, ACCENT, HORIZONTAL_ALIGNMENT_LEFT))
		mode_tips.add_child(_label("", 19, font_reg, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT))
	v.add_child(mode_tips)
	title_hint = _label("", 22, font_black, ACCENT, HORIZONTAL_ALIGNMENT_LEFT)
	v.add_child(title_hint)
	loading_label = _label("BUILDING MOUNTAIN…", 22, font_black, ACCENT, HORIZONTAL_ALIGNMENT_LEFT)
	loading_label.visible = false
	v.add_child(loading_label)
	title_hints = _label("", 17, font_bold, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	v.add_child(title_hints)


func _build_finish() -> void:
	finish_box = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.06, 0.12, 0.68)
	sb.set_corner_radius_all(20)
	sb.content_margin_left = 48
	sb.content_margin_right = 48
	sb.content_margin_top = 34
	sb.content_margin_bottom = 34
	finish_box.add_theme_stylebox_override("panel", sb)
	finish_box.anchor_left = 0.5
	finish_box.anchor_right = 0.5
	finish_box.anchor_top = 0.5
	finish_box.anchor_bottom = 0.5
	finish_box.offset_left = -300
	finish_box.offset_right = 300
	finish_box.offset_top = -230
	finish_box.offset_bottom = 230
	finish_box.grow_vertical = Control.GROW_DIRECTION_BOTH
	finish_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(finish_box)
	finish_vbox = VBoxContainer.new()
	finish_vbox.add_theme_constant_override("separation", 8)
	finish_box.add_child(finish_vbox)
	finish_box.visible = false


func _build_pause() -> void:
	pause_box = ColorRect.new()
	(pause_box as ColorRect).color = Color(0.02, 0.04, 0.1, 0.86)
	pause_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(pause_box)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 12)
	pause_box.add_child(v)
	_pause_v = v
	v.add_child(_label("PAUSED", 44, font_black, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	grid.add_theme_constant_override("h_separation", 42)
	grid.add_theme_constant_override("v_separation", 8)
	v.add_child(grid)
	var rows := [
		["KEYBOARD", "GAMEPAD", "TECHNIQUE"],
		["A / D   ·   W / S", "Left stick", "Carve and balance on rails   ·   press nose or tail to butter"],
		["← / →   ·   ↑ / ↓", "Right stick", "Coil a spin and release at takeoff   ·   load a flip"],
		["Space / Ctrl", "LT / A", "Pop: hold for height, release at the lip"],
		["Shift", "RT", "Tuck to absorb bumps or spin faster   ·   let go to pump"],
		["Q / E + WASD", "LB / RB + left stick", "Grab   ·   hold both for truck driver"],
		["A / D + opposite arrow", "Opposite sticks", "Shifty"],
		["X", "B", "On snow: tap for a speed check   ·   hold for a hockey stop"],
		["X", "B", "On a rail or box: tap to switch up"],
		["R", "Y", "Respawn   ·   First Line: retry from the top"],
		["T   ·   [ ]   ·   Z", "X   ·   D-pad ← →   ·   ↓", "Full Park: set a marker   ·   spawn speed   ·   switch stance"],
		["F4", "D-pad ↑", "Cycle landing assist"],
	]
	for i in rows.size():
		for cell in rows[i]:
			grid.add_child(_label(cell, 18, font_bold if i == 0 else font_reg,
					ACCENT if i == 0 else Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT))
	v.add_child(_label("Land with your skis lined up with your travel, forward or switch, and your body square to the slope.",
			17, font_reg, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(_label("F1  inputs     F2  blur     F3  quality     F5  save replay     F6  watch     F7  telemetry     F11  fullscreen",
			17, font_reg, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER))
	pause_hints = _label("", 18, font_bold, ACCENT, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(pause_hints)
	pause_box.visible = false


func _build_replay_notice() -> void:
	_replay_notice = PanelContainer.new()
	_replay_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(_replay_notice, Control.PRESET_CENTER_TOP, -230, 28, 230, 82)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("0e2134f5")
	style.set_corner_radius_all(12)
	_replay_notice.add_theme_stylebox_override("panel", style)
	_replay_notice_label = _label("", 22, font_bold, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_replay_notice.add_child(_replay_notice_label)
	add_child(_replay_notice)
	_replay_notice.hide()


func _build_hints() -> void:
	hint_panel = ColorRect.new()
	hint_panel.color = Color(0.02, 0.05, 0.1, 0.76)
	_place(hint_panel, Control.PRESET_CENTER_BOTTOM, -310, -122, 310, -28)
	hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hint_panel)
	hint_title = _label("", 22, font_black, ACCENT, HORIZONTAL_ALIGNMENT_CENTER)
	_place(hint_title, Control.PRESET_TOP_WIDE, 0, 9, 0, 40)
	hint_panel.add_child(hint_title)
	hint_detail = _label("", 18, font_bold, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_place(hint_detail, Control.PRESET_TOP_WIDE, 0, 41, 0, 73)
	hint_panel.add_child(hint_detail)
	hint_track = ColorRect.new()
	hint_track.color = Color(1, 1, 1, 0.3)
	_place(hint_track, Control.PRESET_BOTTOM_WIDE, 0, -6, 0, 0)
	hint_panel.add_child(hint_track)
	hint_fill = ColorRect.new()
	hint_fill.color = ACCENT
	hint_fill.anchor_bottom = 1.0
	hint_track.add_child(hint_fill)
	rail_meter = RailBalance.new()
	_place(rail_meter, Control.PRESET_BOTTOM_WIDE, 18, -21, -18, -4)
	rail_meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_panel.add_child(rail_meter)
	rail_meter.visible = false
	box_aim = BoxAim.new()
	_place(box_aim, Control.PRESET_BOTTOM_WIDE, 18, -21, -18, -4)
	box_aim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_panel.add_child(box_aim)
	box_aim.visible = false
	hint_panel.visible = false


func set_hints(on: bool) -> void:
	hints_enabled = on
	var status := "H / R3   HINTS: " + ("ON" if on else "OFF")
	title_hints.text = status + "       During a run: ESC / START for controls"
	pause_hints.text = status
	clear_hints()


func clear_hints() -> void:
	hint_panel.visible = false
	_feedback_result = ""
	_feedback_left = 0.0
	_skid_time = 0.0
	_skid_shown = false


func _hint(heading: String, detail: String, progress := -1.0, lean := INF) -> void:
	hint_panel.visible = true
	hint_title.text = heading
	hint_detail.text = detail
	hint_track.visible = progress >= 0.0
	hint_fill.anchor_right = clampf(progress, 0.0, 1.0)
	box_aim.visible = false
	rail_meter.visible = is_finite(lean)
	if rail_meter.visible:
		rail_meter.lean = clampf(lean, -1.0, 1.0)
		rail_meter.queue_redraw()


# Estimate only for a ramp on the skier's current line, not the nearest feature
# by z alone. Park lanes can overlap and are not sorted by lip position.
static func _lip_eta(s: Skier) -> float:
	if s.vel.z < 3.0:
		return INF
	var best := INF
	if s.terrain.park:
		for f in s.terrain.features:
			if f.kind == "kicker":
				best = minf(best, _project_lip(s, f.lip, f.d, f.w * 0.5))
	else:
		for lip in Terrain.KICKERS:
			best = minf(best, _project_lip(s, lip, 0.0, 6.0))
	return best


static func _project_lip(s: Skier, z: float, d: float, half_width: float) -> float:
	var eta := (z - s.pos.z) / s.vel.z
	if eta < 0.0 or eta > LIP_LOOKAHEAD:
		return INF
	var target := s.terrain.center_x(z) + d
	return eta if absf(s.pos.x + s.vel.x * eta - target) <= half_width else INF


# Use the actual grade and tolerances for this attempt, not a second simulation.
static func _landing_tip(j: Dictionary) -> String:
	var tilt := float(j.tilt) / float(j.tol_tilt)
	var yaw := float(j.yaw_err) / float(j.tol_yaw)
	if j.result == "crash" and maxf(tilt, yaw) <= 1.0:
		return "Hard impact. Aim for the downslope, not the flat."
	if j.result == "sketchy" and maxf(tilt, yaw) < Skier.CLEAN_MAX:
		return "Skewed entry. Approach straight along the rail or box."
	if j.get("held_grab", false):
		return "Grab held on landing. Let go earlier for a wider margin."
	if yaw >= tilt:
		return "Skis %.0f° off line. Land straight or switch." % float(j.yaw_err)
	return "Body tilted %.0f°. Match your skis to the slope." % float(j.tilt)


# Limit the special advice to the actual warm-up ramp, not every S on the hill.
static func _fast_warmup(s: Skier, eta: float) -> bool:
	if not s.terrain.park or s.vel.z < FAST_S_DOWNHILL_SPEED:
		return false
	var first := s.terrain.features[0]
	return is_equal_approx(eta, (first.lip - s.pos.z) / s.vel.z)


func jump_hint(j: Dictionary, s: Skier) -> void:
	_feedback_left = 0.0
	if not hints_enabled:
		return
	_feedback_result = j.result
	# The landing report has its real takeoff, rather than the last cue shown.
	# A straight hop alongside the ramp is not a fast S jump.
	var cleared_warmup := false
	var long_landing := false
	if s.terrain.park and j.get("source") == "ground" and j.has("pos"):
		var first := s.terrain.features[0]
		var p: Vector3 = j.pos
		var on_warmup: bool = p.z >= first.z0 and p.z <= first.lip + 1.0 \
				and absf(p.x - s.terrain.center_x(p.z) - first.d) <= first.w * 0.5
		cleared_warmup = on_warmup and s.pos.z > first.lip + first.t
		# Use actual touchdown beyond the downslope and transition, not a
		# guess from the launch speed (the report includes upward pop speed).
		var end_of_landing: float = first.lip + first.t + Terrain.KNUCKLE + first.lin + Terrain.TRANS
		long_landing = on_warmup and s.pos.z > end_of_landing
	if j.result in ["sketchy", "crash"] and j.has("tilt"):
		_feedback = _landing_tip(j)
		if long_landing and j.result == "crash" and j.tilt <= j.tol_tilt and j.yaw_err <= j.tol_yaw:
			_feedback = "Hard impact on S. Ease off tuck or pop before the blue line."
	elif j.result != "clean" or is_nan(float(j.lip_dist)):
		return
	elif float(j.pop) < 0.0:
		_feedback = "For more air, hold Space / LT and release at the lip."
	elif cleared_warmup and float(j.timing) < -RELEASE_LEAD:
		_feedback = "Clean S. That earlier pop cleared the deck."
	elif float(j.timing) < -RELEASE_LEAD:
		_feedback = "Early pop. Hold a little longer on the next ramp."
	elif float(j.timing) > 0.06:
		_feedback = "Late pop. Let go just as your skis leave the snow."
	else:
		_feedback = "Pop on time. Try coiling a spin with ← / → or right stick."
		if absf(float(j.get("spin", 0.0))) > 90.0:
			_feedback = "Pop on time. F7 shows your spin and landing angles."
	_feedback_left = 2.4


func _rail_hint(s: Skier) -> void:
	var lean := s.rail_bal / Skier.RAIL_BALANCE_LIMIT
	var starter := line_practice and s.terrain.park and s.rail_i == 0
	var correction := "Tap briefly, then let the marker settle." if starter else "Ease off as the marker reaches the middle."
	# Don't cue a second correction if the rider is already coming back.
	var projected := (s.rail_bal + 0.15 * s.rail_bal_v) / Skier.RAIL_BALANCE_LIMIT
	if lean > 0.35 and projected > 0.2:
		_hint("LEAN LEFT   ·   A / LEFT STICK ←", correction, -1.0, lean)
	elif lean < -0.35 and projected < -0.2:
		_hint("LEAN RIGHT   ·   D / LEFT STICK →", correction, -1.0, lean)
	elif s.transfer_window():
		_hint("TRANSFER   ·   D / LEFT STICK →", "Hold right and release a charged Space / LT.", -1.0, lean)
	elif s.has_box_transfer() and s.rail_t < Skier.TRANSFER_WINDOW_START:
		_hint("TRANSFER AHEAD   ·   SPACE / LT", "Charge now; release with right at gold.", -1.0, lean)
	else:
		_hint("BALANCE   ·   A / D OR LEFT STICK",
				"Use small taps to center the marker." if starter else "Center the marker. Tap X / B to switch up.", -1.0, lean)


func _air_hint(s: Skier) -> void:
	# A charged pop can still fire just after leaving the lip. Keep that
	# release cue ahead of any grab the player is already holding.
	if s.pop_charge > 0.0 and hint_panel.visible and hint_track.visible:
		return
	if s.grab_name != "":
		var held := s.grab_t >= Tricks.GRAB_MIN_HOLD
		_hint(s.grab_name.to_upper() + ("   ·   HELD" if held else "   ·   HOLD"),
				"Release before landing for a wider margin." if held else "Hold the same grab until the bar fills.",
				s.grab_t / Tricks.GRAB_MIN_HOLD)
	else:
		hint_panel.visible = false


# Only in the optional S → flat box → M line. Never infer a mount from
# alignment: this projects the current velocity, not a future turn or bounce.
func _line_hint(s: Skier) -> bool:
	if s.vel.z < 3.0 or not s.terrain.park:
		return false
	var jump := s.terrain.features[3]
	if s.airborne:
		# Offer a first grip only on the M takeoff. Leave reaction time on
		# both sides of the hold and defer to the existing live grip meter.
		if s.pop_charge > 0.0 or s.grab_name != "" or not s.grabs.is_empty() \
				or s.air_t < 0.12 or s._land_eta < Tricks.GRAB_MIN_HOLD + 0.6 \
				or s.air_rates().length() > 1.5 or s._jump.is_empty():
			return false
		var start: Vector3 = s._jump.pos
		if start.z < jump.z0 or start.z > jump.lip + 0.5 \
				or absf(start.x - s.terrain.center_x(start.z) - jump.d) > jump.w * 0.5:
			return false
		_hint("SAFETY   ·   HOLD Q / LB", "Keep the left stick centered. Release when the bar fills.")
		return true
	if not s.grounded or (_feedback_result == "sketchy" and _feedback_left > 1.8):
		return false
	var box := s.terrain.rails[0]
	var lateral := s.pos.x - s.terrain.center_x(s.pos.z)
	if lateral < -16.0 or lateral > 4.0:
		return false
	var first := s.terrain.features[0]
	if s.pos.z > first.lip + first.t and s.pos.z < box.a.z:
		var remaining: float = box.a.z - s.pos.z
		var eta := remaining / s.vel.z
		# Downhill +Z is camera-forward, so −X appears on the right.
		var miss: float = box.a.x - (s.pos.x + s.vel.x * eta)
		# Stop cueing outside the approach corridor rather than suggesting a
		# desperate cut across the snow after the skier has bypassed it.
		if absf(miss) > box.half_w + Skier.RAIL_MAGNET + remaining * 0.5:
			return false
		if s.skid > 0.4 or s.brake_s > 0.05:
			_hint("FLAT BOX   ·   STRAIGHTEN UP", "Let the skis run flat before the ramp.")
		elif s.speed >= 16.5 and eta > 1.0:
			# A fast ride-on can overshoot the whole deck. Don't call
			# for brakes at the lip, where X / B becomes a switch-up.
			_hint("FLAT BOX   ·   CHECK SPEED", "Tap X / B early. Too much speed can clear the box.")
		else:
			_hint("LINE UP   ·   RIGHT BOX" if eta > 1.6 else "FLAT BOX   ·   STRAIGHTEN UP",
					"Aim the dot between the marks. Ride on without popping.")
			box_aim.miss = miss
			box_aim.half_width = box.half_w
			box_aim.visible = true
			box_aim.queue_redraw()
		return true
	if s.pos.z > box.b.z and s.pos.z < jump.z0 and lateral < -jump.w * 0.5 \
			and is_inf(_lip_eta(s)):
		_hint("CARVE BACK TO CENTER   ·   M", "Follow the chevrons to the middle jump.")
		return true
	return false


func update_hints(s: Skier, elapsed: float, live: bool, delta: float, jump_practice := false) -> void:
	_feedback_left = maxf(_feedback_left - delta, 0.0)
	if not hints_enabled or not live:
		hint_panel.visible = false
		return
	if line_practice and _line_hint(s):
		return
	if not s.grounded:
		_skid_time = 0.0
		if s.on_rail:
			_rail_hint(s)
		elif s.airborne:
			_air_hint(s)
		elif _feedback_result == "crash" and _feedback_left > 0.0:
			_hint("NEXT TRY", _feedback)
		elif s.crash_reason.begins_with("rail entry angle"):
			_hint("SIDEWAYS ENTRY", "Point your skis along the rail or box as you approach.")
		elif s.crash_reason == "head hit snow":
			_hint("HEAD HIT SNOW", "Try a smaller rotation or a bigger jump.")
		else:
			hint_panel.visible = false
		return
	var eta := _lip_eta(s)
	if is_finite(eta):
		var fast_s := _fast_warmup(s, eta)
		var lead := RELEASE_LEAD
		if fast_s:
			var first := s.terrain.features[0]
			# An instant release at the foot of the S can land on the deck.
			# Keep the window on the working ramp face, with room to react.
			lead = minf(FAST_S_POP_WINDOW, first.lr * 0.75) / s.vel.z
		var progress := (LIP_LOOKAHEAD - eta) / (LIP_LOOKAHEAD - lead)
		if eta <= lead:
			if s.pop_charge > 0.0:
				_hint("RELEASE   SPACE / LT", "Fast S: pop before the blue line." if fast_s else "Pop off the lip.", 1.0)
			else:
				hint_panel.visible = false
		elif s.in_pop > 0.22 and s.pop_charge == 0.0:
			_hint("LET GO, THEN HOLD   SPACE / LT", "Start a fresh charge for this jump.", progress)
		else:
			var detail := "Release at the lip as the bar fills."
			if fast_s:
				detail = "Fast S: ease off tuck (Shift / RT). Pop before the blue line." if s.in_tuck > 0.2 \
						else "Fast S: pop before the blue line to shorten your flight."
			_hint("HOLD   SPACE / LT" if s.pop_charge == 0.0 else "POP   ·   KEEP HOLDING", detail, progress)
	elif _feedback_left > 0.0:
		var title := "TECHNIQUE" if _feedback_result == "" else _feedback_result.to_upper() + " LANDING"
		_hint(title, _feedback)
	elif jump_practice:
		if elapsed < 1.5:
			_hint("HOLD YOUR LINE", "Stay straight. Hold Space / LT to charge your pop.")
		else:
			hint_panel.visible = false
	elif elapsed < 3.5:
		_hint("CARVE   ·   A / D   or   LEFT STICK", "Ease into turns to keep your speed." if _park
				else "Aim between the poles. Keep the dot inside the gate.")
	else:
		hint_panel.visible = false
		if not _skid_shown:
			_skid_time = _skid_time + delta if s.skid > 0.5 and s.brake_s < 0.1 and absf(s.butter) < 0.2 else 0.0
			if _skid_time > 0.35:
				_skid_shown = true
				_feedback_result = ""
				_feedback = "Skidding costs speed. Ease off the turn to regain grip."
				_feedback_left = 2.0


# --------------------------------------------------------------- updates --

static func fmt_time(t: float) -> String:
	var hundredths := roundi(maxf(t, 0.0) * 100.0)
	return "%d:%02d.%02d" % [hundredths / 6000, hundredths / 100 % 60, hundredths % 100]


static func fmt_int(v: int) -> String:
	var s := str(absi(v))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if v < 0 else "") + s + out


func set_mode(park: bool) -> void:
	_park = park


func set_line_practice(active: bool) -> void:
	line_practice = active
	line_landings.fill(false)
	_clear_popups()


func _clear_popups() -> void:
	# Do not carry a bail, a combo popup, or a flash into the next attempt.
	for label in [msg_label, trick_label, trick_pts, count_label]:
		label.text = ""
	_flash = 0.0


func clear_run_feedback() -> void:
	race_panel.reset_for_run()
	hide_finish()
	hide_replay_notice()
	_clear_popups()
	clear_hints()
	combo(0, 0)


func show_jump_result() -> void:
	_clear_popups()
	clear_hints()
	pad.hide()
	speed_label.hide()
	unit_label.hide()
	assist_label.hide()


func show_title(on: bool, park: bool) -> void:
	_park = park
	title_box.visible = on
	race_box.visible = not on and not park
	park_box.visible = not on and park
	progress_bg.visible = not on
	pad.visible = not on and _pad_on
	speed_label.visible = not on
	unit_label.visible = not on
	assist_label.visible = not on
	if not on:
		return
	_clear_popups()
	hint_panel.visible = false
	park_tab.label_settings.font_color = ACCENT if park else Color.WHITE
	race_tab.label_settings.font_color = Color.WHITE if park else ACCENT
	park_tab.get_child(0).visible = park
	race_tab.get_child(0).visible = not park
	title_hint.text = "SPACE / A   DROP IN       TAB / LB / RB   CHANGE MODE       ESC / BACK   MENU"
	var tips: Array
	if park:
		title_hint.text = "SPACE / A   DROP IN     R / Y   FIRST LINE     J / X   JUMPS\nK / D-PAD ↓   PARK JAM     TAB / LB / RB   MODE"
		mode_desc.text = "Link tricks on S–XL jumps and rails. Bail and you lose the combo."
		tips = ["CARVE", "A / D or left stick to steer your skis.",
				"POP", "Hold Space / LT. Release at the lip of the jump.",
				"SPIN", "Hold ← / → or right stick sideways. Let go at takeoff."]
	else:
		title_hint.text = "SPACE / A   DROP IN     J / X   COURSE     TAB / LB / RB   MODE     ESC / BACK   MENU"
		mode_desc.text = "%s COURSE   ·   %d gates. 4 jumps. Each miss adds 2 s." % [race_course, race_gates]
		tips = ["CARVE", "A / D or left stick. With hints on, keep the dot between the marks.",
				"TUCK", "Hold Shift / RT for speed on the straights.",
				"BONUS", "Each clean 360 or flip takes a second off your time."]
	for i in tips.size():
		(mode_tips.get_child(i) as Label).text = tips[i]


func loading(on: bool) -> void:
	title_hint.visible = not on
	loading_label.visible = on


func set_assist(name: String) -> void:
	assist_label.text = "LANDING ASSIST  " + name + "   (D-PAD ↑ / F4)"


func update_race(t: float, penalty: float, bonus: float, kmh: float, progress: float, delta: float) -> void:
	_t += delta
	time_label.text = fmt_time(t)
	var parts: Array[String] = []
	if penalty > 0.0:
		parts.append("+%.1f s" % penalty)
	if bonus > 0.0:
		parts.append("−%.1f s" % bonus)
	sub_label.text = "    ".join(parts)
	speed_label.text = "%d" % int(roundf(kmh))
	progress_fill.size = Vector2(340.0 * clampf(progress, 0.0, 1.0), 3)

	if msg_t > 0.0:
		msg_t -= delta
		_animate_popup(msg_label, _msg_dur - msg_t, msg_t, 0.4)
	if trick_t > 0.0:
		trick_t -= delta
		# The name lands first and the points follow a beat behind it.
		_animate_popup(trick_label, TRICK_DUR - trick_t, trick_t, 0.5)
		_animate_popup(trick_pts, TRICK_DUR - trick_t - 0.07, trick_t, 0.5)
	if _combo_t < COMBO_BUMP:
		_combo_t += delta
		combo_label.pivot_offset = combo_label.size * 0.5
		var u := clampf(_combo_t / COMBO_BUMP, 0.0, 1.0)
		combo_label.scale = Vector2.ONE * (1.0 + 0.18 * sin(u * PI) * (1.0 - u))
	if count_t > 0.0:
		count_t -= delta
		count_label.pivot_offset = count_label.size * 0.5
		count_label.scale = Vector2.ONE * (1.0 + 0.22 * smoothstep(0.72, 0.95, count_t))
		count_label.modulate = Color(1, 1, 1, clampf(count_t / 0.35, 0.0, 1.0))
	if title_box.visible:
		title_hint.modulate = Color(1, 1, 1, 0.9 + 0.1 * sin(_t * 3.0))
	var sm := post.material as ShaderMaterial
	blur.visible = blur_enabled and kmh > 80.0
	if blur.visible:
		(blur.material as ShaderMaterial).set_shader_parameter("speed_fx", minf((kmh - 80.0) / 100.0, 0.4))
	_flash = move_toward(_flash, 0.0, delta * 2.5)
	sm.set_shader_parameter("flash", _flash)


func update_park(score: int, combo_frac: float, spawn_kmh: float, marker: bool, switch: bool) -> void:
	score_label.text = fmt_int(score)
	combo_bar.offset_left = -150.0 * combo_frac
	combo_bar.offset_right = 150.0 * combo_frac
	if line_practice:
		park_info.text = "FIRST LINE   ·   S  →  BOX  →  M      R / Y   RETRY"
		return
	park_info.text = "SPAWN %d km/h · %s · MARKER %s" % [int(spawn_kmh), "SWITCH" if switch else "REGULAR", "SET" if marker else "—"]


## n counts the tricks in the chain; shown is the multiplier it pays (capped).
func combo(pts: int, n: int, shown := -1) -> void:
	# Bump the counter when the chain grows; a reset just clears it.
	if n > _combo_n:
		_combo_t = 0.0
	elif n == 0:
		_combo_t = COMBO_BUMP
		combo_label.scale = Vector2.ONE
	_combo_n = n
	combo_label.text = ("×%d   %s" % [n if shown < 0 else shown, fmt_int(pts)]) if n > 0 else ""


## Popup motion shared by the trick, points and message labels: a quick
## fade with a back-eased scale-in that overshoots slightly and settles, then
## an eased fade that shrinks a touch on the way out. `age` counts up from
## the popup's start, `left` counts down to its end.
func _animate_popup(label: Control, age: float, left: float, fade_out: float) -> void:
	label.pivot_offset = label.size * 0.5
	var u := clampf(age / POP_IN, 0.0, 1.0)
	var back := 1.0 + (POP_BACK + 1.0) * pow(u - 1.0, 3.0) + POP_BACK * pow(u - 1.0, 2.0)
	var grow := lerpf(0.55, 1.0, back) if age > 0.0 else 0.55
	var out := 1.0 - clampf(left / fade_out, 0.0, 1.0)
	var fade_in := smoothstep(0.0, 0.09, age)
	label.scale = Vector2.ONE * grow * (1.0 - 0.06 * out * out)
	label.modulate = Color(1, 1, 1, fade_in * (1.0 - out * out))


func trick_popup(name: String, pts: int, clean: bool) -> void:
	trick_label.text = name
	trick_pts.text = ("+%s" % fmt_int(pts) if pts > 0 else "") + ("" if clean else "   sketchy")
	trick_t = TRICK_DUR
	_animate_popup(trick_label, 0.0, trick_t, 0.5)
	_animate_popup(trick_pts, -0.07, trick_t, 0.5)


func update_overlay(s: Skier) -> void:
	if not pad.visible:
		return
	pad.lx = s.in_lx
	pad.ly = s.in_ly
	pad.rx = s.in_rx
	pad.ry = s.in_ry
	pad.lt = s.pop_charge if s.pop_charge > 0.0 else s.in_pop
	pad.rt = s.in_tuck
	pad.lb = s.in_grab_l
	pad.rb = s.in_grab_r
	var st := ""
	if s.airborne:
		st = "AIR %.1fs   spin %d°   flip %d°" % [s.air_t, int(rad_to_deg(s.air_yaw)), int(rad_to_deg(s.air_flip))]
		if s.grab_name != "":
			st += "   " + s.grab_name.to_upper()
	elif s.on_rail:
		st = "RAIL   balance %+.2f" % s.rail_bal
	elif s.is_crashed:
		st = "BAILED"
	else:
		st = ("SWITCH" if s.riding_switch else "REGULAR") + ("   BUTTER" if absf(s.butter) > 0.5 else "")
	pad.state_text = st
	pad.queue_redraw()


func set_telemetry(on: bool) -> void:
	telemetry.visible = on
	telemetry._fit()
	telemetry.queue_redraw()


func set_jumps(jumps: Array[Dictionary]) -> void:
	telemetry.jumps = jumps
	telemetry._fit()
	telemetry.queue_redraw()


func set_input_overlay(on: bool) -> void:
	_pad_on = on
	pad.visible = _pad_on and not title_box.visible


func message(text: String, col := Color.WHITE, dur := 1.6) -> void:
	msg_label.text = text
	msg_label.label_settings.font_color = col
	msg_t = dur
	_msg_dur = dur
	_animate_popup(msg_label, 0.0, msg_t, 0.4)


## Confirm the copied run above result and pause panels, not underneath.
func replay_notice(text: String, ok := true) -> void:
	hide_replay_notice()
	var top := 150.0 if not finish_box.visible and not pause_box.visible \
			and (race_box.visible or park_box.visible) else 28.0
	_replay_notice.offset_top = top
	_replay_notice.offset_bottom = top + 54.0
	_replay_notice_label.text = text
	_replay_notice_label.label_settings.font_color = RacePanel.ICE if ok else RacePanel.CORAL
	_replay_notice.modulate.a = 1.0
	_replay_notice.show()
	_replay_notice_fade = create_tween()
	_replay_notice_fade.tween_interval(1.65)
	_replay_notice_fade.tween_property(_replay_notice, "modulate:a", 0.0, 0.25)
	_replay_notice_fade.tween_callback(_replay_notice.hide)


func hide_replay_notice() -> void:
	if _replay_notice_fade != null:
		_replay_notice_fade.kill()
		_replay_notice_fade = null
	_replay_notice.hide()


func countdown(text: String) -> void:
	count_label.text = text
	count_t = 0.95
	count_label.modulate = Color(1, 1, 1, 1)


func flash(a: float) -> void:
	_flash = maxf(_flash, a)


func show_pause(on: bool) -> void:
	pause_box.visible = on
	if on:
		hint_panel.visible = false
		menus.focus_pause()
	else:
		var owner := get_viewport().gui_get_focus_owner()
		if owner != null and pause_box.is_ancestor_of(owner):
			get_viewport().gui_release_focus()


func _row(a: String, b: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	var l := _label(a, 20, font_reg, Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_LEFT)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	h.add_child(_label(b, 20, font_bold, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT))
	return h


func _clear_finish() -> void:
	for c in finish_vbox.get_children():
		finish_vbox.remove_child(c)
		c.queue_free()
	# Discard the denser race backdrop and extra height on the next result.
	var panel := finish_box.get_theme_stylebox("panel") as StyleBoxFlat
	panel.bg_color.a = 0.68
	finish_box.offset_top = -230
	finish_box.offset_bottom = 230


func show_finish(run: float, penalty: float, bonus: float, final_t: float, best: float, record: bool,
		passed: int, total: int, top_kmh: float, pace: RacePace, improved: bool, replay: bool) -> void:
	_clear_finish()
	race_box.visible = false
	_clear_popups()
	# Keep the orbiting skier from passing through the timing columns.
	var panel := finish_box.get_theme_stylebox("panel") as StyleBoxFlat
	panel.bg_color.a = 0.93
	var heading := "RACE REPLAY" if replay else "FINISH"
	if record:
		heading = "NEW COURSE RECORD"
	elif improved:
		heading = "PACE SET" if pace.target.is_empty() else "NEW PACE"
	finish_vbox.add_child(_label(heading, 22, font_black, ACCENT if record else Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER))
	finish_vbox.add_child(_label(fmt_time(final_t), 58, font_black, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER))
	if best > 0.0:
		var label := "PREVIOUS BEST" if record else "BEST"
		var comparison := "%s  %s    (%s s)" % [label, fmt_time(best), RacePace.signed_time(final_t - best)]
		finish_vbox.add_child(_label(comparison, 19, font_bold, RacePanel.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	finish_vbox.add_child(_row("Run time", fmt_time(run)))
	finish_vbox.add_child(_row("Gates cleared", "%d / %d" % [passed, total]))
	finish_vbox.add_child(_row("Penalties", "+%.1f s" % penalty))
	finish_vbox.add_child(_row("Trick bonus", "−%.1f s" % bonus if bonus > 0.0 else "0.0 s"))
	finish_vbox.add_child(_row("Top speed", "%d km/h" % int(top_kmh)))
	var rows := pace.sectors()
	if not rows.is_empty():
		finish_vbox.add_child(HSeparator.new())
		var grid := GridContainer.new()
		grid.columns = 4
		grid.add_theme_constant_override("h_separation", 14)
		finish_vbox.add_child(grid)
		for title in ["GATES", "MISSES", "TIME", "VS PACE"]:
			_sector_cell(grid, title, ACCENT)
		var loss := 0.0
		var focus := ""
		for row in rows:
			var gates := "%02d – %02d" % [row.start, row.end]
			_sector_cell(grid, gates, Color.WHITE)
			_sector_cell(grid, str(row.missed), RacePanel.CORAL if row.missed > 0 else RacePanel.MUTED)
			_sector_cell(grid, fmt_time(row.time), Color.WHITE)
			var diff: float = row.gap
			var tint := Color.WHITE
			if absf(diff) >= 0.005:
				tint = RacePanel.ICE if diff < 0.0 else RacePanel.CORAL
			_sector_cell(grid, "—" if is_nan(diff) else RacePace.signed_time(diff), tint)
			if diff > loss and diff >= 0.005:
				loss = diff
				focus = "Most time lost: gates %s   (+%.2f s)" % [gates, loss]
		if focus != "":
			finish_vbox.add_child(_label(focus, 18, font_bold, RacePanel.CORAL, HORIZONTAL_ALIGNMENT_CENTER))
	var retry := "A / SPACE  go again"
	if replay:
		retry = "F6   back to title"
	elif improved:
		retry = "A / SPACE  race your new pace"
	finish_vbox.add_child(_label(retry, 20, font_black, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER))
	_replay_actions(replay)
	finish_box.visible = true


func _sector_cell(grid: GridContainer, value: String, tint: Color) -> void:
	var first := grid.get_child_count() % 4 == 0
	var cell := _label(value, 18, font_bold, tint, HORIZONTAL_ALIGNMENT_LEFT if first else HORIZONTAL_ALIGNMENT_RIGHT)
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(cell)


func show_park_finish(score: int, best: int, record: bool, best_trick: String, best_pts: int,
		bailed := false, replay := false) -> void:
	_clear_finish()
	var heading := "PARK REPLAY" if replay else "PARK RUN"
	if line_practice:
		heading = "FIRST LINE   ·   " + ("BAILED" if bailed else "PRACTICE")
		combo(0, 0)
		clear_hints()
		_clear_popups()
	finish_vbox.add_child(_label(heading, 22, font_bold, Color(1, 1, 1, 0.75), HORIZONTAL_ALIGNMENT_CENTER))
	finish_vbox.add_child(_label(fmt_int(score), 78, font_black, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER))
	if record:
		finish_vbox.add_child(_label("NEW BEST SCORE", 22, font_black, Color(1.0, 0.82, 0.2), HORIZONTAL_ALIGNMENT_CENTER))
	elif best > 0:
		finish_vbox.add_child(_label("BEST " + fmt_int(best), 20, font_bold, Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_CENTER))
	var bt := _label(best_trick if best_trick != "" else "—", 22, font_bold, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	bt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	finish_vbox.add_child(_label("Best trick", 18, font_reg, Color(1, 1, 1, 0.7), HORIZONTAL_ALIGNMENT_CENTER))
	finish_vbox.add_child(bt)
	if best_pts > 0:
		finish_vbox.add_child(_label("+" + fmt_int(best_pts), 20, font_bold, Color(1.0, 0.85, 0.3), HORIZONTAL_ALIGNMENT_CENTER))
	if line_practice:
		var stages := ["S", "BOX", "M"]
		for i in stages.size():
			stages[i] += "   " + ("Landed" if line_landings[i] else "—")
		finish_vbox.add_child(_label("        ".join(stages), 18, font_bold, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER))
		finish_vbox.add_child(_label("R / Y   RETRY       F6 / L3   REPLAY", 22, font_black, ACCENT, HORIZONTAL_ALIGNMENT_CENTER))
		finish_vbox.add_child(_label("F5   Save attempt      Backspace / Back   Menu", 18, font_bold, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER))
	else:
		var retry := "F6   back to title" if replay else "A / SPACE  ride again"
		finish_vbox.add_child(_label(retry, 20, font_black, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER))
		_replay_actions(replay)
	finish_box.visible = true


func _replay_actions(replay: bool) -> void:
	var keys := "F5   Save copy" if replay else "F5   Save replay        F6   Watch replay"
	finish_vbox.add_child(_label(keys, 18, font_bold, RacePanel.ICE, HORIZONTAL_ALIGNMENT_CENTER))


func hide_finish() -> void:
	finish_box.visible = false
