class_name JumpSession
extends RefCounted
## One short attempt at a real Park kicker. This observes the normal skier's
## reports; it never moves the skier after launch or predicts a landing.

const SIZES := ["S", "M", "L", "XL"]
const SPEEDS := [8.0, 12.0, 14.0, 17.0]
const RUN_IN := 32.0
const LAND := 1
const GRAB := 2
const ROTATE := 4

var selected := 0
var active := false
var picking := false
var ramp := {}
# Session records are per size, deliberately not in the full-run save.
var stamps := [0, 0, 0, 0]
var best := [0, 0, 0, 0]
var tries := [0, 0, 0, 0]

var report := {}
var trick := ""
var points := 0
var outcome := ""
var gained := 0
var playback := false
var _tick := -1
var _earned := 0
var _landed_at := 0.0


func select(terrain: Terrain, index: int) -> bool:
	if index < 0 or index >= SIZES.size():
		return false
	for f in terrain.features:
		if f.kind == "kicker" and f.size == SIZES[index] and f.d == 0.0:
			selected = index
			ramp = f
			return true
	return false


func reset(terrain: Terrain, index: int) -> void:
	picking = false
	active = select(terrain, index)
	report = {}
	outcome = ""
	trick = ""
	points = 0
	gained = 0
	playback = false
	_earned = 0
	_tick = -1


func start(terrain: Terrain) -> Vector3:
	return terrain.course_point(ramp.lip - RUN_IN)


func heading(terrain: Terrain, from: Vector3) -> float:
	return atan2(terrain.center_x(ramp.lip) - from.x, RUN_IN)


func touchdown(j: Dictionary, s: Skier, tick: int, elapsed: float) -> void:
	if not report.is_empty() or j.source != "ground":
		return
	# A flat hop, a jump alongside the ramp or landing back on the ramp
	# cannot masquerade as a completed attempt.
	var p: Vector3 = j.pos
	if p.z < ramp.z0 or p.z > ramp.lip + 1.0 or s.pos.z < ramp.lip:
		return
	if absf(p.x - s.terrain.center_x(p.z)) > float(ramp.w) * 0.5:
		return
	report = j
	_tick = tick
	_landed_at = elapsed
	if s.pos.z < ramp.lip + ramp.t:
		outcome = "SHORT"
	elif j.result == "clean":
		_earned = LAND


func credit(info: Dictionary, result: Dictionary, tick: int) -> bool:
	# trick_done follows the corresponding jump_report on the same substep.
	if tick != _tick or info.kind != "air" or outcome == "SHORT":
		return false
	trick = result.name
	points = int(result.points) if trick != "" else 0
	if _earned == LAND:
		for grip in info.get("grabs", []):
			if float(grip[1]) >= Tricks.GRAB_MIN_HOLD:
				_earned |= GRAB
		if result.spin >= 180 or result.flips > 0:
			_earned |= ROTATE
	return true


func complete(s: Skier, elapsed: float, replay: bool) -> bool:
	if s.is_crashed:
		if s.rag_t < 1.3:
			return false
		outcome = "BAILED"
	elif not report.is_empty():
		if elapsed - _landed_at < 0.65:
			return false
		if outcome == "":
			outcome = "CLEAN" if report.result == "clean" else "SKETCHY"
	elif s.grounded and s.pos.z > ramp.lip + ramp.t:
		outcome = "MISSED"
	elif elapsed >= 14.0:
		outcome = "TIME UP"
	else:
		return false
	playback = replay
	if not replay:
		tries[selected] += 1
		if outcome == "CLEAN":
			gained = _earned & ~stamps[selected]
			stamps[selected] |= _earned
			best[selected] = maxi(best[selected], points)
	return true


func tip() -> String:
	match outcome:
		"MISSED": return "Stay between the blue edges all the way to the lip."
		"SHORT": return "Clear the deck. Hold Space / LT until the blue line."
		"TIME UP": return "Keep your speed. Try coasting straight in."
		"SKETCHY", "BAILED":
			if report.has("tilt"):
				return Hud._landing_tip(report)
			return "Try a smaller rotation. Level your skis before landing."
	if float(report.pop) < 0.0:
		return "For more air, hold Space / LT and release at the lip."
	if float(report.timing) < -Hud.RELEASE_LEAD:
		return "Early pop. Hold a little longer on the next try."
	if float(report.timing) > 0.06:
		return "Late pop. Release as you cross the blue line."
	if not (stamps[selected] & GRAB):
		return "Hold Q / E or LB / RB for %.2f s in the air." % Tricks.GRAB_MIN_HOLD
	if not (stamps[selected] & ROTATE):
		return "Coil with ← / → or right stick. Release at takeoff."
	return "Try combining a rotation and a grab in one jump."
