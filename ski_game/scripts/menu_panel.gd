class_name MenuPanel
extends Control
## Menus that work the same with a controller, the keyboard or the mouse: the
## pause actions, the title menu, settings and the quit confirmation.
## Buttons use Godot's focus navigation (the ui_* actions), so the D-pad or
## arrows move, A / Enter / Space or a click choose, and gameplay never sees
## those presses. Overlays stack; back (Esc / B) closes the top one.

signal chosen(id: String)
signal setting(id: String, dir: int)

const ACCENT := Color(1.0, 0.85, 0.3)
const INK := Color(0.03, 0.07, 0.14, 0.97)
const PAUSE_ITEMS := [
	["resume", "RESUME"], ["watch", "WATCH REPLAY"], ["save", "SAVE REPLAY"],
	["settings", "SETTINGS"], ["title", "QUIT TO TITLE"], ["quit", "QUIT GAME"]]
const TITLE_ITEMS := [["settings", "SETTINGS"], ["challenges", "CHALLENGES"], ["stats", "STATS"],
	["quit", "QUIT GAME"], ["back", "BACK"]]
## id, label. Values come from the game through refresh_settings().
const SETTINGS := [
	["quality", "Graphics quality"], ["fullscreen", "Display"], ["ui_scale", "Interface size"],
	["blur", "Speed blur"], ["hints", "Live hints"], ["overlay", "Input overlay"],
	["telemetry", "Jump telemetry"], ["assist", "Landing assist"], ["ghost", "Race ghost"],
	["rumble", "Rumble"], ["master", "Master volume"], ["effects", "Effects volume"],
	["music", "Music volume"]]


## A settings line: left / right (or a click) changes its value.
class SettingRow extends Button:
	signal adjust(dir: int)

	func _gui_input(event: InputEvent) -> void:
		if event.is_action_pressed("ui_left"):
			adjust.emit(-1)
			accept_event()
		elif event.is_action_pressed("ui_right"):
			adjust.emit(1)
			accept_event()


var pause_row: HBoxContainer
var _font: Font
var _bold: Font
var _stack: Array[Control] = []
var _focus_before: Array[Control] = []
var _confirm: Control
var _confirm_no: Button
var _title_menu: Control
var _settings: Control
var _info: Control
var _info_title: Label
var _info_lines: VBoxContainer
var _info_back: Button
var _rows := {}


func setup(font: Font, bold: Font) -> void:
	_font = font
	_bold = bold
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_title_menu()
	_build_settings()
	_build_info()
	_build_confirm()


func _style(b: Button, px: int) -> void:
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_override("font", _bold)
	b.add_theme_font_size_override("font_size", px)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	for c in ["font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(c, INK)
	var lit := _box(ACCENT)
	b.add_theme_stylebox_override("normal", _box(Color(1, 1, 1, 0.1)))
	b.add_theme_stylebox_override("hover", _box(Color(1, 1, 1, 0.22)))
	b.add_theme_stylebox_override("focus", lit)
	b.add_theme_stylebox_override("pressed", lit)
	b.add_theme_stylebox_override("hover_pressed", lit)
	# Hovering with the mouse moves the controller highlight too.
	b.mouse_entered.connect(b.grab_focus)


func make_button(text: String, id: String, px := 20) -> Button:
	var b := Button.new()
	b.text = text
	_style(b, px)
	b.pressed.connect(func(): chosen.emit(id))
	return b


func _box(color: Color, pad := 18.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(8)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s


## A dimmed full-screen layer with a centred panel; returns the panel's column.
func _overlay(title: String) -> VBoxContainer:
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.02, 0.06, 0.72)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(shade)
	var panel := PanelContainer.new()
	var style := _box(INK, 40.0)
	style.set_corner_radius_all(14)
	style.content_margin_top = 28
	style.content_margin_bottom = 28
	panel.add_theme_stylebox_override("panel", style)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	shade.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	panel.add_child(v)
	var heading := Label.new()
	heading.text = title
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_override("font", _bold)
	heading.add_theme_font_size_override("font_size", 34)
	v.add_child(heading)
	shade.hide()
	return v


func _hint(v: VBoxContainer, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", 16)
	l.modulate = Color(1, 1, 1, 0.7)
	v.add_child(l)


func _layer(v: VBoxContainer) -> Control:
	return v.get_parent().get_parent()


func build_pause_row(parent: Container) -> void:
	pause_row = HBoxContainer.new()
	pause_row.alignment = BoxContainer.ALIGNMENT_CENTER
	pause_row.add_theme_constant_override("separation", 12)
	for item in PAUSE_ITEMS:
		pause_row.add_child(make_button(item[1], item[0]))
	parent.add_child(pause_row)


func focus_pause() -> void:
	if not is_open():
		(pause_row.get_child(0) as Control).grab_focus()


func _build_title_menu() -> void:
	var v := _overlay("SUMMIT LINE")
	for item in TITLE_ITEMS:
		v.add_child(make_button(item[1], item[0], 24))
	_title_menu = _layer(v)


func _build_settings() -> void:
	var v := _overlay("SETTINGS")
	v.add_theme_constant_override("separation", 6)
	for item in SETTINGS:
		var row := SettingRow.new()
		row.custom_minimum_size = Vector2(640, 40)
		_style(row, 19)
		var id: String = item[0]
		row.adjust.connect(func(dir: int): setting.emit(id, dir))
		row.pressed.connect(func(): setting.emit(id, 1))
		var name := _row_label(item[1].to_upper(), HORIZONTAL_ALIGNMENT_LEFT)
		var value := _row_label("", HORIZONTAL_ALIGNMENT_RIGHT)
		row.add_child(name)
		row.add_child(value)
		# The labels follow the button's highlight like its own text would.
		row.focus_entered.connect(func(): name.modulate = INK; value.modulate = INK)
		row.focus_exited.connect(func(): name.modulate = Color.WHITE; value.modulate = Color.WHITE)
		v.add_child(row)
		_rows[id] = [row, value]
	v.add_child(make_button("BACK", "back", 20))
	_hint(v, "←  →  change        A / ENTER   next value        ESC / B   back")
	_settings = _layer(v)


func _row_label(text: String, align: HorizontalAlignment) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.set_anchors_preset(Control.PRESET_FULL_RECT)
	l.offset_left = 18
	l.offset_right = -18
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", _bold)
	l.add_theme_font_size_override("font_size", 19)
	return l


func _build_info() -> void:
	var v := _overlay("")
	_info_title = v.get_child(0)
	_info_lines = VBoxContainer.new()
	_info_lines.add_theme_constant_override("separation", 6)
	v.add_child(_info_lines)
	_info_back = make_button("BACK", "back", 20)
	v.add_child(_info_back)
	_info = _layer(v)


## A read-only page (challenges, stats) with a single BACK button.
func open_info(title: String, lines: Array[String]) -> void:
	_info_title.text = title
	for c in _info_lines.get_children():
		_info_lines.remove_child(c)
		c.queue_free()
	for line in lines:
		var l := Label.new()
		l.text = line
		l.add_theme_font_override("font", _font)
		l.add_theme_font_size_override("font_size", 19)
		_info_lines.add_child(l)
	_open(_info, _info_back)


func _build_confirm() -> void:
	var v := _overlay("QUIT SUMMIT LINE?")
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	v.add_child(row)
	_confirm_no = make_button("KEEP PLAYING", "quit_no", 22)
	row.add_child(_confirm_no)
	row.add_child(make_button("QUIT", "quit_yes", 22))
	_confirm = _layer(v)


func _open(layer: Control, focus: Control) -> void:
	_focus_before.append(get_viewport().gui_get_focus_owner())
	_stack.append(layer)
	move_child(layer, -1)
	layer.show()
	focus.grab_focus()


## Close the top overlay and give focus back to where it was.
func back() -> void:
	if _stack.is_empty():
		return
	_stack.pop_back().hide()
	var prior: Control = _focus_before.pop_back()
	if is_instance_valid(prior) and prior.is_visible_in_tree():
		prior.grab_focus()
	else:
		get_viewport().gui_release_focus()


func close_all() -> void:
	while not _stack.is_empty():
		back()


func is_open() -> bool:
	return not _stack.is_empty()


func confirming() -> bool:
	return _confirm.visible


## Ask before closing the game. Cancel has focus, so a stray press is safe.
func ask_quit() -> void:
	_open(_confirm, _confirm_no)


func close_confirm() -> void:
	if confirming():
		back()


func open_title_menu() -> void:
	var first: Control = _title_menu.get_child(0).get_child(0).get_child(1)
	_open(_title_menu, first)


func open_settings(values: Dictionary) -> void:
	refresh_settings(values)
	_open(_settings, _rows[SETTINGS[0][0]][0])


func settings_open() -> bool:
	return _settings.visible


func refresh_settings(values: Dictionary) -> void:
	for id in _rows:
		var row: Button = _rows[id][0]
		row.visible = values.has(id)
		if values.has(id):
			(_rows[id][1] as Label).text = "◀   %s   ▶" % values[id]
