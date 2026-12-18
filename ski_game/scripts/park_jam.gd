class_name ParkJam
extends RefCounted
## A judge for one existing Park line. It only observes landed trick reports:
## no changes to terrain, skier, ordinary score, or the player's practice setup.

const TRIES := 3
const RUN_IN := 32.0
const START_SPEED := 12.0
const TIME_LIMIT := 35.0
const LABELS := ["M KICKER", "BOX / RAIL", "L KICKER"]

var active := false
var attempt := 0
var playback := false
var requested_end := false
var reason := ""
var points: Array[int] = [0, 0, 0]
var landed: Array[bool] = [false, false, false]
var route := ""
var reference: Array = [] # Frozen before drop-in, one complete previous line.
var reference_route := ""
var record_route := ""
var record: Array = [] # A real line, never per-feature maxima.
## A live Jam holds at most three sealed takes. Scores, comparisons and the
## input recording travel together; an imported replay is never a series take.
class Take:
	var number: int
	var points: Array[int]
	var landed: Array[bool]
	var route: String
	var reference: Array
	var reference_route: String
	var reason: String
	var replay: Replay

	func _init(j: ParkJam, recording: Replay) -> void:
		number = j.attempt
		points = j.points.duplicate()
		landed = j.landed.duplicate()
		route = j.route
		reference = j.reference.duplicate()
		reference_route = j.reference_route
		reason = j.reason
		replay = recording

var takes: Array[Take] = []
var result: Take # Also set for standalone playback, which is never filed in takes.
var selected := -1
var ramps: Array = []
var rails := {}
var finish_z := 0.0
var _air_slot := -1
var _air_tick := -1


func setup(t: Terrain) -> void:
	ramps.clear()
	rails.clear()
	for size_name in ["M", "L"]:
		for f in t.features:
			if f.kind == "kicker" and f.size == size_name and f.d == 0.0:
				ramps.append(f)
				break
	for i in t.rails.size():
		if t.rails[i].name in ["long box", "down rail"]:
			rails[i] = t.rails[i].name
	if ramps.size() == 2:
		finish_z = ramps[1].lip + ramps[1].t + 12.0


static func checked_row(value: Variant) -> Array:
	if not value is Array or value.size() != 3:
		return []
	for x in value:
		if not x is int or x < 0 or x > 10000000:
			return []
	return value.duplicate()


static func total(row: Array) -> int:
	return 0 if row.is_empty() else int(row[0]) + int(row[1]) + int(row[2])


func new_series() -> void:
	takes.clear()
	result = null
	selected = -1


static func checked_route(value: Variant) -> String:
	return str(value) if value in ["long box", "down rail"] else ""


func begin(number: int, watch: bool, previous: Variant, previous_route := "", recording: Replay = null) -> void:
	active = true
	attempt = clampi(number, 1, TRIES)
	playback = watch
	result = null
	selected = -1
	if watch and recording != null:
		# Use object identity, not a run number shared with an imported file.
		for i in takes.size():
			if takes[i].replay == recording:
				selected = i
				break
	reference = checked_row(previous)
	reference_route = checked_route(previous_route) if not reference.is_empty() else ""
	requested_end = false
	reason = ""
	points = [0, 0, 0]
	landed = [false, false, false]
	route = ""
	_air_slot = -1
	_air_tick = -1


func start(t: Terrain) -> Vector3:
	return t.course_point(ramps[0].lip - RUN_IN)


func touchdown(j: Dictionary, s: Skier, tick: int) -> void:
	_air_slot = -1
	_air_tick = tick
	if j.source != "ground" or j.result not in ["sketchy", "clean"]:
		return
	var p: Vector3 = j.pos
	for i in ramps.size():
		var f: Dictionary = ramps[i]
		if p.z >= f.z0 and p.z <= f.lip + 1.0 and s.pos.z >= f.lip + f.t \
				and absf(p.x - s.terrain.center_x(p.z) - f.d) <= f.w * 0.5:
			_air_slot = i * 2
			return


## A report arriving later (or a butter on the deck) is not the jump.
## Either rail resolves the same middle slot only after a landed exit.
func credit(info: Dictionary, trick: Dictionary, tick: int) -> bool:
	if not active or reason != "" or info.kind != "air":
		return false
	var slot := _air_slot if _air_tick == tick else -1
	var id := int(info.get("rail", {}).get("idx", -1))
	if info.has("rail"):
		slot = 1 if rails.has(id) else -1
	if slot < 0 or landed[slot]:
		return false
	landed[slot] = true
	points[slot] = int(trick.points) if String(trick.name) != "" else 0
	if slot == 1:
		route = rails[id]
	return true


func ending(s: Skier, elapsed: float) -> String:
	if requested_end:
		return "RUN ENDED"
	if s.is_crashed and s.rag_t >= 0.75:
		return "BAILED"
	if not s.is_crashed and s.grounded and s.pos.z >= finish_z:
		return "LINE COMPLETE"
	if elapsed >= TIME_LIMIT:
		return "TIME UP"
	return ""


func seal(outcome: String, eligible: bool, recording: Replay) -> bool:
	if reason != "":
		return false
	reason = outcome
	result = Take.new(self, recording)
	if playback:
		return false
	takes.append(result)
	selected = takes.size() - 1
	if eligible and (record.is_empty() or total(points) > total(record)):
		record = points.duplicate()
		record_route = route
		return true
	return false


func series_winner() -> int:
	var best := -1
	for i in takes.size():
		if best < 0 or total(takes[i].points) > total(takes[best].points):
			best = i
	return best


## Switching cards never starts a run or changes the winning line.
func step_selection(direction: int) -> bool:
	if result == null or selected < 0 or takes.size() < 2:
		return false
	selected = wrapi(selected + direction, 0, takes.size())
	return true


func shown_take() -> Take:
	return takes[selected] if selected >= 0 else result


## Stop a local replay without judging the half-watched run or losing the series.
func return_to_selected() -> bool:
	if not playback or selected < 0:
		return false
	result = takes[selected]
	points = result.points.duplicate()
	landed = result.landed.duplicate()
	route = result.route
	reason = result.reason
	return true
