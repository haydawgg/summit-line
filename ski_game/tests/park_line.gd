extends SceneTree
## godot --headless --path ski_game --script res://tests/park_line.gd
## A scripted rider, not a hardware test. Start at the real title and send
## synthetic events; never move the skier or write to the skier's controls.

const Game = preload("res://scripts/main.gd")
# At 60 Hz, two pairs of opposite edge taps: right to the box, left to M.
# [station in metres, full stick direction, frames held]. No steering on deck.
const TURNS := [[120, 1, 20], [152, -1, 20], [186, -1, 21], [234, 1, 18]]
var game: Game = preload("res://main.tscn").instantiate()
var pad := false
var failed := false
var awards: Array[String] = []
var slide := 0.0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(("Pad: " if pad else "Keyboard: ") + message)
		failed = true


func _send(event: InputEvent) -> void:
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = down
	_send(event)


func _button(key: Key, button: JoyButton, down: bool) -> void:
	if not pad:
		_key(key, down)
		return
	var event := InputEventJoypadButton.new()
	event.device = 3
	event.button_index = button
	event.pressed = down
	_send(event)


func _tap(key: Key, button: JoyButton) -> void:
	_button(key, button, true)
	_button(key, button, false)


func _axis(key: Key, axis: JoyAxis, amount: float) -> void:
	if not pad:
		_key(key, amount != 0.0)
		return
	var event := InputEventJoypadMotion.new()
	event.device = 3
	event.axis = axis
	event.axis_value = amount
	_send(event)


func _trick(info: Dictionary) -> void:
	var award := Tricks.describe(info)
	if award.name != "":
		_check(award.clean, "Unexpected rough landing: %s" % award.name)
		awards.append(award.name)
	if info.has("rail"):
		slide = info.rail.dist


func _result() -> Array:
	return [game.score, game.race_time, game.hud.line_landings.duplicate(), awards.duplicate(), slide]


func _ride(steer: bool) -> void:
	awards.clear()
	slide = 0.0
	_tap(KEY_R, JOY_BUTTON_Y)
	_check(game.line_practice and game.state == Game.State.RACE and game.score == 0, "Bad drop-in")
	_check(not game.hud.line_landings.has(true), "Previous landings survived retry")
	var step := 0
	var release := -1
	var pops := 0
	var gripping := false
	var aimed := false
	var straighten := -1
	var balanced := false
	var return_cue := false
	var hud := game.hud
	var s := game.skier
	for frame in 60 * 35:
		game._process(1.0 / 60.0)
		if game.state != Game.State.RACE:
			break
		if steer and step < TURNS.size():
			var turn: Array = TURNS[step]
			var key := KEY_D if turn[1] > 0 else KEY_A
			if release < 0 and s.pos.z >= turn[0]:
				if step == 1:
					_check(straighten >= 0 and frame - straighten >= 6, "No time to straighten before box")
				_axis(key, JOY_AXIS_LEFT_X, turn[1])
				release = frame + turn[2]
			elif release == frame:
				_axis(key, JOY_AXIS_LEFT_X, 0.0)
				release = -1
				step += 1
		if not hud.hint_panel.visible:
			continue
		aimed = aimed or (s.pos.z < 120.0 and hud.box_aim.visible)
		var cue := hud.hint_title.text
		if "STRAIGHTEN" in cue and straighten < 0:
			straighten = frame
		balanced = balanced or (s.on_rail and hud.rail_meter.visible)
		return_cue = return_cue or (s.pos.z < 186.0 and "CENTER" in cue)
		if cue.begins_with("HOLD"):
			_axis(KEY_SPACE, JOY_AXIS_TRIGGER_LEFT, 1.0)
		elif cue.begins_with("RELEASE"):
			_check(s.pop_charge > 0.9, "Release without a full pop")
			_axis(KEY_SPACE, JOY_AXIS_TRIGGER_LEFT, 0.0)
			pops += 1
		elif cue.begins_with("SAFETY") and not gripping and "HOLD" in cue:
			_check(s.airborne and s.pos.z > 240.0, "Grab prompted before M")
			_button(KEY_Q, JOY_BUTTON_LEFT_SHOULDER, true)
			gripping = true
		elif gripping and "HELD" in cue:
			_button(KEY_Q, JOY_BUTTON_LEFT_SHOULDER, false)
			gripping = false
	if steer:
		_check(balanced and return_cue, "Missing balance or return-to-M guidance")
	_check(aimed and pops == 2 and not gripping, "Missing box alignment, pop or grab cues")
	_check(game.state == Game.State.FINISHED and s.grounded and s.pos.z >= Game.FIRST_LINE_END_Z,
			"Did not finish on snow after M")
	_check(hud.line_landings == [true, steer, true], "Incorrect stage credit")
	var expected := ["Straight Air", "Box 50-50", "Safety"] if steer else ["Straight Air", "Safety"]
	_check(awards == expected and (slide > 8.0 if steer else slide == 0.0), "Wrong tricks or box distance")
	print("First Line %s: %.3f s, %d points, %.2f m on box, %s" %
			["synthetic pad" if pad else "keyboard", game.race_time, game.score, slide, awards])


func _replay(hz: int) -> void:
	var live := _result()
	awards.clear()
	slide = 0.0
	_tap(KEY_F6, JOY_BUTTON_LEFT_STICK)
	_check(game._play != null, "Review did not start")
	for frame in hz * 35:
		game._process(1.0 / hz)
		if game.state != Game.State.RACE:
			break
	_check(game.state == Game.State.FINISHED and _result() == live, "Replay changed results at %d Hz" % hz)


func _run() -> void:
	game._assist_override = 0  # Use the default PRO setting even if the tester saved an easier one.
	root.add_child(game)
	game.set_process(false)
	game.hud.set_hints(true)
	game.skier.trick_done.connect(_trick)
	var keyboard := []
	for device in [false, true]:
		pad = device
		_ride(true)
		if pad:
			_check(_result() == keyboard, "Same commands changed the result across devices")
		else:
			keyboard = _result()
		for hz in ([60] if pad else [30, 144]):
			_replay(hz)
		_ride(false)  # Miss the box on purpose: still finish, but don't award a slide.
		_tap(KEY_BACKSPACE, JOY_BUTTON_BACK)
		_check(game.state == Game.State.TITLE and not game.line_practice, "Did not leave First Line")
	game._rec = null
	game.free()
	print("Summit Line first line ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
