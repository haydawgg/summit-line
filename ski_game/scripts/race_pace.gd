class_name RacePace
extends RefCounted
## One pace sheet belongs to one *complete run*. Compare at actual gate
## crossings, never against ideal sectors pieced together from different runs.

const SECTORS := 4
const HALF_WINDOW := Course.GATE_HALF + 0.35
# Independent of replay physics. The gate sequence and scoring are unchanged,
# so existing Classic/Daily splits and position ghosts keep their filenames.
const SAVE_KEY := "pace_gs1_r4"

var best := PackedFloat64Array()
var target := PackedFloat64Array()
var splits := PackedFloat64Array()
var misses := PackedByteArray()
var total := 0


func load_best(value: Variant) -> void:
	best = PackedFloat64Array()
	if not value is PackedFloat64Array:
		return
	for t: float in value:
		if not is_finite(t) or t <= 0.0:
			return
	best = value


func begin(gate_count: int) -> void:
	total = gate_count
	if best.size() != total + 1:
		best = PackedFloat64Array()
	target = best  # Freeze the comparison for the finish board, even on a new PB.
	splits = PackedFloat64Array()
	misses = PackedByteArray()


func cross(index: int, clear: bool, adjusted: float) -> void:
	# A debug start or partial replay must not compare gate 34 to gate 1.
	if index == splits.size() and index < total:
		splits.append(adjusted)
		misses.append(0 if clear else 1)


func finish(adjusted: float, eligible: bool) -> bool:
	if total == 0 or splits.size() != total:
		return false
	splits.append(adjusted) # Include the run-out after the final gate.
	if eligible and (target.is_empty() or adjusted < target[-1]):
		best = splits
		return true
	return false


## End of each timing sector in gates completed (also the next gate's index).
static func sector_end(gate_count: int, sector: int) -> int:
	@warning_ignore("integer_division")
	return (sector + 1) * gate_count / SECTORS


## Zero-based index, including the run-out in the last timing sector.
static func sector_for_gate(gate_count: int, index: int) -> int:
	for sector in SECTORS - 1:
		if index < sector_end(gate_count, sector):
			return sector
	return SECTORS - 1


## Sections are deltas, not cumulative splits. Penalties and trick credits
## only affect the section in which they were earned.
func sectors() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if total < SECTORS or splits.size() != total + 1:
		return rows
	var first := 0
	for i in SECTORS:
		var end := sector_end(total, i)
		var boundary := total if end == total else end - 1
		var duration := splits[boundary] - (0.0 if first == 0 else splits[first - 1])
		var gap := NAN
		if not target.is_empty():
			gap = duration - (target[boundary] - (0.0 if first == 0 else target[first - 1]))
		rows.append({"start": first + 1, "end": end, "missed": misses.slice(first, end).count(1),
				"time": duration, "gap": gap})
		first = end
	return rows


## Horizontal distance along the gate normal and projected crossing in
## skier's-right coordinates. The dot is a heading cue, not an assist.
static func approach(gate: Dictionary, position: Vector3, velocity: Vector3) -> Vector2:
	var forward: Vector3 = gate.forward
	var offset: Vector3 = position - gate.center
	var distance := maxf(0.0, -offset.dot(forward))
	var speed := velocity.dot(forward)
	if speed < 1.0:
		return Vector2(distance, NAN)
	var crossing := offset + velocity * (distance / speed)
	return Vector2(distance, crossing.dot(forward.cross(Vector3.UP)))


static func signed_time(gap: float) -> String:
	if absf(gap) < 0.005:
		return "0.00"
	return ("−" if gap < 0.0 else "+") + "%.2f" % absf(gap)
