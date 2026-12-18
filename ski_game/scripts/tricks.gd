class_name Tricks
extends RefCounted
## Turns raw motion data from the skier into trick names and points.
## Nothing here is triggered by a button: it only describes what the
## physics actually did.


const GRAB_MIN_HOLD := 0.25  # seconds of uninterrupted grip
const RAIL_CLEAN_ENTRY := 30.0  # degrees; mounts above this are sketchy


static func _round_to(deg: float, step: float) -> int:
	return int(roundf(absf(deg) / step)) * int(step)


static func describe(info: Dictionary) -> Dictionary:
	var parts: Array[String] = []
	var pts := 0.0
	var clean: bool = info.get("clean", true)
	var sketchy_rail := false

	if info.kind == "butter":
		var sn := _round_to(float(info.spin), 180.0)
		var nm: String = ("Nose" if info.nose else "Tail") + " Butter"
		if sn >= 180:
			nm += " %d" % sn
		return {"name": nm, "points": 60 + sn / 180 * 90, "spin": sn, "flips": 0, "clean": true}

	var grips: Array = info.get("grabs", [])
	var before_exit := 0
	if info.has("rail"):
		var r: Dictionary = info.rail
		var rel := absf(float(r.rel))
		var rn := "50-50"
		if rel > 150.0:
			rn = "Switch 50-50"
		elif rel > 30.0:
			rn = "Boardslide" if float(r.rel) > 0.0 else "Lipslide"
		if r.kind == "box":
			rn = "Box " + rn
		var on := _round_to(float(r.spin_on), 90.0)
		var mount := int(r.get("grabs_on", 0))
		before_exit = int(r.get("grabs_before_exit", 0))
		var names: Array[String] = []
		for g in grips.slice(0, before_exit):
			names.append(String(g[0]))
		var entry := str(on) if on >= 180 else ""
		if mount > 0:
			entry = (entry + " " if entry != "" else "") + " / ".join(names.slice(0, mount))
		if entry != "":
			rn = entry + " on " + rn
		if before_exit > mount:
			rn += " + " + " / ".join(names.slice(mount)) + " hop"
		var su := int(r.switchups)
		if su > 0:
			rn += " + %d switch-up%s" % [su, "s" if su > 1 else ""]
		if r.get("transferred", false):
			rn += " + rail transfer"
		var rail_clean: bool = bool(r.get("clean_entry",
			float(r.get("entry_deg", 0.0)) <= RAIL_CLEAN_ENTRY))
		if not rail_clean:
			sketchy_rail = true
			clean = false
			rn = "Sketchy " + rn
		parts.append(rn)
		pts += 100.0 + float(r.dist) * 35.0 + su * 150.0 + on / 90 * 60.0

	var air: float = info.get("air", 0.0)
	var spin_n := _round_to(float(info.get("spin", 0.0)), 180.0)
	var flip_f: float = info.get("flip", 0.0)
	var flip_n := int(roundf(absf(flip_f)))
	var an := ""
	if flip_n >= 1:
		var back := flip_f < 0.0
		an = "Backflip" if back else "Frontflip"
		if spin_n >= 180:
			an = ("Rodeo " if back else "Misty ") + str(spin_n)
		if flip_n == 2:
			an = "Double " + an
		elif flip_n >= 3:
			an = "Triple " + an
		pts += flip_n * 450.0 + spin_n / 180 * 120.0
	elif spin_n >= 360 and float(info.get("max_tilt", 0.0)) > 55.0:
		an = "Cork " + str(spin_n)
		pts += spin_n / 180 * 140.0 + 200.0
	elif spin_n >= 180:
		an = ("Left " if float(info.spin) > 0.0 else "Right ") + str(spin_n)
		pts += spin_n / 180 * 110.0
	elif info.get("shifty", false):
		an = "Shifty"
		pts += 90.0
	var gnames: Array[String] = []
	for i in grips.size():
		var g: Array = grips[i]
		if float(g[1]) >= GRAB_MIN_HOLD:
			if i >= before_exit:
				gnames.append(String(g[0]))
			pts += 120.0 + minf(float(g[1]), 2.0) * 120.0
	if not gnames.is_empty():
		an = (an + " " if an != "" else "") + " / ".join(gnames)
	if an == "" and air > 0.9 and not info.has("rail"):
		an = "Straight Air"
		pts += 40.0
	if an != "":
		if info.get("switch", false):
			an = "Switch " + an
			pts *= 1.2
		if info.has("rail"):
			an += " out"
		parts.append(an)
	pts += air * 40.0
	if sketchy_rail:
		pts *= 0.75
	if clean:
		pts *= 1.25
	return {"name": "  →  ".join(parts), "points": int(pts), "spin": spin_n, "flips": flip_n, "clean": clean}
