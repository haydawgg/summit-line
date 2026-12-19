class_name Progress
extends RefCounted
## Lifetime stats and challenges. Fed only by live, player-controlled runs:
## replays, automation and practice resets never count.

## id, title, description
const CHALLENGES := [
	["first_clean", "First Touchdown", "Land any Park jump clean."],
	["spin_360", "Full Rotation", "Land a clean 360 or bigger."],
	["flip", "Head Over Heels", "Land a clean flip."],
	["grab_hold", "Tweaked", "Hold a grab for a full second and land clean."],
	["big_air", "Hang Time", "Spend 2.5 s in the air and land clean."],
	["rail_10", "Long Slide", "Slide 10 m on one rail or box."],
	["switchup", "Switch It Up", "Switch up on a rail or box."],
	["combo_4", "Chain Four", "Bank a combo of four tricks."],
	["park_10k", "Big Run", "Score 10,000 in one Park run."],
	["race_clean", "Clean Sheet", "Finish a Race without missing a gate."],
	["race_bonus", "Style Points", "Earn a trick time bonus in a Race."],
	["jumps_all", "Session Master", "Earn every goal on all four Jump Session kickers."],
]
const STAT_NAMES := [
	["park_runs", "Park runs finished"], ["race_runs", "Races finished"],
	["tricks", "Tricks landed"], ["clean", "Clean landings"], ["air", "Seconds in the air"],
	["rail", "Metres on rails and boxes"], ["gates", "Gates cleared"], ["crashes", "Bails"],
	["best_combo", "Best combo banked"],
]

var done := {}   # challenge id -> true
var stats := {}  # stat id -> number


func _init() -> void:
	for s in STAT_NAMES:
		stats[s[0]] = 0


func load_from(cf: ConfigFile) -> void:
	for c in CHALLENGES:
		if bool(cf.get_value("challenges", c[0], false)):
			done[c[0]] = true
	for s in STAT_NAMES:
		var v = cf.get_value("stats", s[0], 0)
		stats[s[0]] = v if (v is int or v is float) else 0


func store(cf: ConfigFile) -> void:
	for id in done:
		cf.set_value("challenges", id, true)
	for id in stats:
		cf.set_value("stats", id, stats[id])


func completed() -> int:
	return done.size()


## Mark a challenge; returns its title the first time, "" after that.
func complete(id: String) -> String:
	if done.has(id):
		return ""
	done[id] = true
	for c in CHALLENGES:
		if c[0] == id:
			return c[1]
	return ""


func _note(out: Array[String], id: String) -> void:
	var title := complete(id)
	if title != "":
		out.append(title)


func _add(id: String, amount: float) -> void:
	stats[id] = stats[id] + (int(roundf(amount)) if stats[id] is int else amount)


## A real touchdown counts even if the jump was too short to name.
func on_landing(air: float, clean: bool, park: bool) -> Array[String]:
	var out: Array[String] = []
	stats.air = float(stats.air) + air
	if clean:
		_add("clean", 1)
		if park:
			_note(out, "first_clean")
			if air >= 2.5:
				_note(out, "big_air")
	return out


## Named tricks are counted separately: a plain hop isn't a scored trick.
func on_trick(info: Dictionary, res: Dictionary, park: bool) -> Array[String]:
	var out: Array[String] = []
	_add("tricks", 1)
	if info.has("rail"):
		_add("rail", float(info.rail.dist))
		if float(info.rail.dist) >= 10.0:
			_note(out, "rail_10")
		if int(info.rail.get("switchups", 0)) > 0:
			_note(out, "switchup")
	if park and info.kind == "air" and res.clean:
		if int(res.spin) >= 360:
			_note(out, "spin_360")
		if int(res.flips) >= 1:
			_note(out, "flip")
		for g in info.get("grabs", []):
			if float(g[1]) >= 1.0:
				_note(out, "grab_hold")
	return out


func on_combo(tricks: int, total: int) -> Array[String]:
	var out: Array[String] = []
	stats.best_combo = maxi(int(stats.best_combo), total)
	if tricks >= 4:
		_note(out, "combo_4")
	return out


func on_crash() -> void:
	_add("crashes", 1)


func on_park_finish(score: int) -> Array[String]:
	var out: Array[String] = []
	_add("park_runs", 1)
	if score >= 10000:
		_note(out, "park_10k")
	return out


func on_race_finish(passed: int, total: int, bonus: float) -> Array[String]:
	var out: Array[String] = []
	_add("race_runs", 1)
	_add("gates", passed)
	if passed == total:
		_note(out, "race_clean")
	if bonus > 0.0:
		_note(out, "race_bonus")
	return out


func on_jump_stamps(stamps: Array) -> Array[String]:
	var out: Array[String] = []
	var all := 7  # LAND | GRAB | ROTATE
	if stamps.all(func(s: int) -> bool: return s & all == all):
		_note(out, "jumps_all")
	return out


func challenge_lines() -> Array[String]:
	var lines: Array[String] = []
	for c in CHALLENGES:
		lines.append("%s   %s  —  %s" % ["✓" if done.has(c[0]) else "·", c[1].to_upper(), c[2]])
	return lines


func stat_lines() -> Array[String]:
	var lines: Array[String] = []
	for s in STAT_NAMES:
		var v = stats[s[0]]
		var text := ("%.0f" % v) if v is float else Hud.fmt_int(int(v))
		lines.append("%s   %s" % [s[1].to_upper(), text])
	return lines
