extends SceneTree
## godot --headless --path ski_game --script res://tests/park_respawn.gd
## A Park respawn without a marker must never land on, or straight into, a
## centre-line rail or box. A spawn there bails at once, and the automatic
## respawn after the bail goes back to the same checkpoint: a crash loop.

const Game = preload("res://scripts/main.gd")
const DT := Game.SUBSTEP
## Hands-off seconds a respawn must survive. Enough for the old traps (they
## bailed within 0.4 s on the feature and ~5 s from 40 m above the kink).
const SURVIVE := 5.0

var game: Game
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error(what)


func _respawn_at(z: float) -> Dictionary:
	game.checkpoint_z = z - 2.0
	game.has_marker = false
	game._respawn()
	var lane := game.skier.pos.x - game.terrain.center_x(game.skier.pos.z)
	var bail := -1.0
	for i in int(SURVIVE / DT):
		game._tick(DT)
		if game.skier.is_crashed:
			bail = i * DT
			break
	game.respawn_t = -1.0
	return {"lane": lane, "bail": bail, "why": game.skier.crash_reason}


func _run() -> void:
	ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
	ProjectSettings.set_setting("application/config/custom_user_dir_name",
			"Summit Line respawn regression %d" % OS.get_process_id())
	root.size = Vector2i(1600, 900)
	game = Game.new()
	root.add_child(game)
	game.set_process(false)
	await process_frame
	_check(game.mode == Game.Mode.PARK, "Fixture did not start in Park")
	game._start_countdown()
	game._go()

	# Open snow keeps the familiar centre-line respawn.
	var open := _respawn_at(60.0)
	_check(is_zero_approx(open.lane) and open.bail < 0.0, "Open-snow respawn moved off the centre line or bailed")

	# On the kink rail, on the down box, and in the straight run-in above each.
	for z in [490.0, 512.0, 522.0, 528.0, 536.0, 1000.0, 1027.0, 1031.0, 1035.0]:
		var r := _respawn_at(z)
		_check(not is_zero_approx(r.lane), "Respawn at z=%.0f stayed in the rail/box lane" % z)
		_check(r.bail < 0.0, "Respawn at z=%.0f bailed after %.2f s (%s)" % [z, r.bail, r.why])

	# Guard future layout changes: sweep the whole Park, then every Race gate.
	var traps := []
	for z in range(40, 1420, 6):
		var r := _respawn_at(float(z))
		if r.bail >= 0.0:
			traps.append("%d (%.2f s, %s)" % [z, r.bail, r.why])
	_check(traps.is_empty(), "Park respawns that bail hands-off: %s" % [traps])
	game._transition_to(Game.Mode.RACE)
	while game._switching:
		await process_frame
	game._start_countdown()
	game._go()
	traps.clear()
	for g in game.course.gates:
		var r := _respawn_at(float(g.z) + 2.0)
		if r.bail >= 0.0:
			traps.append("gate z=%.0f (%.2f s, %s)" % [g.z, r.bail, r.why])
	_check(traps.is_empty(), "Race respawns that bail hands-off: %s" % [traps])

	game.free()
	print("Park respawn: %s" % ("passed" if failures == 0 else "%d failed" % failures))
	quit(1 if failures else 0)
