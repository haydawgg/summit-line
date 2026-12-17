extends SceneTree
## godot --headless --path ski_game --script res://tests/score_farming.gd
## Park score must come from riding, not from chaining one cheap trick:
## butters only count while moving, exact repeats inside a combo decay, and
## the combo multiplier is capped. Old recordings keep their original rules.

const Game = preload("res://scripts/main.gd")
const DT := Game.SUBSTEP

var game: Game
var failures := 0
var butters := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error(what)


func _on_trick(info: Dictionary) -> void:
	if info.kind == "butter":
		butters += 1


func _steps(seconds: float) -> void:
	for i in int(seconds / DT):
		game._tick(DT)


## Nose press with the upper body wound round, held long enough for a 180.
func _butter(start_z: float, speed: float) -> int:
	butters = 0
	game.skier.respawn(game.terrain.course_point(start_z), 0.0, speed)
	game.skier.controls = true
	_steps(0.3)
	Input.action_press("lower_fwd")
	Input.action_press("upper_right")
	_steps(1.3)
	Input.action_release("lower_fwd")
	Input.action_release("upper_right")
	_steps(0.4)
	return butters


func _run() -> void:
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name",
			"Summit Line scoring regression %d" % OS.get_process_id())
	root.size = Vector2i(1600, 900)
	game = Game.new()
	root.add_child(game)
	game.set_process(false)
	await process_frame
	game.skier.trick_done.connect(_on_trick)
	game._start_countdown()
	game._go()

	# Repeats decay; different tricks keep full value.
	game._clear_combo()
	var takes := []
	for i in 3:
		takes.append(game._combo_points("Nose Butter 180", 150))
	_check(takes == [150, 75, 37], "Repeated butter points did not decay: %s" % [takes])
	_check(game._combo_points("Left 360", 330) == 330, "A different trick lost value")
	game.combo_n = 25
	_check(game._combo_mult() == Game.COMBO_MULT_CAP, "Combo multiplier was not capped")
	game.scoring_revision = 1
	_check(game._combo_mult() == 25 and game._combo_points("Nose Butter 180", 150) == 150,
			"Legacy scoring changed for old recordings")
	game._clear_combo()
	game.scoring_revision = Game.SCORING_REVISION

	# Spinning a butter on the spot at the top of the park.
	game.skier.butter_min_speed = 0.0
	_check(_butter(Game.START_Z, 0.0) == 1, "Fixture: a standing butter should count under the old rule")
	game.skier.butter_min_speed = Skier.BUTTER_MIN_SPEED
	_check(_butter(Game.START_Z, 0.0) == 0, "A butter spun on the spot still scored")
	# A real butter while riding still scores.
	_check(_butter(60.0, 9.0) == 1, "A ridden butter no longer scored")

	game.free()
	print("Score farming: %s" % ("passed" if failures == 0 else "%d failed" % failures))
	quit(1 if failures else 0)
