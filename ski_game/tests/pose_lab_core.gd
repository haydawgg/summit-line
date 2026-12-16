extends RefCounted
## Deterministic pose scenarios shared by the pose lab and the rig checks.
##
## Every scenario puts a Skier into a known state using the normal gameplay
## API (respawn, inputs, pop, takeoff, rail mount) and advances the visual
## drivers on the fixed 240 Hz clock. No wall-clock timing or frame rate is
## involved, so two builds produce identical joints for the same scenario.

const DT := 1.0 / 240.0
const Z0 := 30.0
const GRABS := [
	["Safety", 1], ["Safety", -1],
	["Mute", 1], ["Mute", -1],
	["Tip", 1], ["Tip", -1],
	["Japan", 1], ["Japan", -1],
	["Tail", 1], ["Tail", -1],
	["Blunt", 1], ["Blunt", -1],
	["Truck Driver", 0],
]
const GRAB_SCENARIOS := {
	"grab_safety": ["Safety", 1],
	"grab_mute": ["Mute", 1],
	"grab_tip": ["Tip", 1],
	"grab_japan": ["Japan", 1],
	"grab_tail": ["Tail", 1],
	"grab_blunt": ["Blunt", 1],
	"grab_truck": ["Truck Driver", 0],
}


static func scenario_names() -> Array:
	return [
		"idle", "carve_l", "carve_r", "tuck", "brake", "butter_tip",
		"pop_coil", "takeoff_extend", "air_open", "air_spot", "flip_tuck",
		"grab_safety", "grab_mute", "grab_tip", "grab_japan", "grab_tail",
		"grab_blunt", "grab_truck",
		"rail_enter", "rail_balance", "rail_switchup", "sw_leave",
		"landing_compress", "sketch_recover", "pole_plant", "push", "cheer",
	]


static func _clear(s: Skier) -> void:
	for input in ["in_lx", "in_ly", "in_rx", "in_ry", "in_pop", "in_tuck", "in_brake"]:
		s.set(input, 0.0)
	s.in_grab_l = false
	s.in_grab_r = false
	s.controls = false
	s.auto_brake = false


static func _spawn(s: Skier, speed := 0.0, z := Z0) -> void:
	_clear(s)
	var yaw := atan2(s.terrain.center_slope(z), 1.0)
	s.respawn(s.terrain.course_point(z, 0.0), yaw, speed)


static func _steps(s: Skier, n: int) -> void:
	for i in n:
		s.step(DT)


static func _pose_steps(s: Skier, n: int) -> void:
	for i in n:
		s._advance_pose(DT)


static func _longest_rail(s: Skier) -> Dictionary:
	var best := {}
	var best_len := -1.0
	for r in s.rails:
		if not r.has("next") and not r.has("prev"):
			var length: float = (r.b - r.a).length()
			if length > best_len:
				best = r
				best_len = length
	return best


static func _mount_rail(s: Skier, r: Dictionary, t0: float, speed: float) -> bool:
	_clear(s)
	s.controls = true
	var a: Vector3 = r.a
	var b: Vector3 = r.b
	var dir := (b - a).normalized()
	var flat := Vector3(dir.x, 0.0, dir.z).normalized()
	var p := a.lerp(b, t0)
	var rail_yaw := atan2(flat.x, flat.z)
	s.respawn(s.terrain.point(p.x, p.z), rail_yaw, 0.0)
	# respawn with zero speed sets the idle flag; mounting is a moving pose.
	s._still = 0.0
	s._takeoff()
	s.pos = p + Vector3.UP * 0.25
	s.vel = flat * speed
	s.body_basis = Basis(Vector3.UP.cross(flat).normalized(), Vector3.UP, flat)
	return s._try_rail() and s.on_rail


static func apply_grab(s: Skier, grip: String, side: int) -> void:
	_spawn(s, 10.0)
	s._takeoff()
	# This is a mid-flight hold, not a grab on the way into touchdown.
	s._land_eta = 1.0
	s.grab_name = grip
	s.grab_side = side
	_pose_steps(s, 240)


## Put the skier into the named scenario. Caller then renders via update_visual.
static func run(s: Skier, name: String) -> void:
	if GRAB_SCENARIOS.has(name):
		var g: Array = GRAB_SCENARIOS[name]
		apply_grab(s, g[0], g[1])
		return
	match name:
		"idle":
			_spawn(s, 0.0)
			_steps(s, 90)
		"carve_l":
			_spawn(s, 14.0)
			s.controls = true
			s.in_lx = 0.85
			_steps(s, 110)
		"carve_r":
			_spawn(s, 14.0)
			s.controls = true
			s.in_lx = -0.85
			_steps(s, 110)
		"tuck":
			_spawn(s, 14.0)
			s.controls = true
			s.in_tuck = 1.0
			_steps(s, 120)
		"brake":
			_spawn(s, 12.0)
			s.controls = true
			s.in_brake = 1.0
			s.in_lx = 0.5
			_steps(s, 100)
		"butter_tip":
			_spawn(s, 10.0)
			s.controls = true
			s.in_ly = 1.0
			_steps(s, 100)
		"pop_coil":
			_spawn(s, 10.0)
			s.controls = true
			s.in_pop = 1.0
			_steps(s, 110)
		"takeoff_extend":
			_spawn(s, 12.0)
			s.controls = true
			s.in_pop = 1.0
			_steps(s, 110)
			s.in_pop = 0.0
			s.step(DT)
			if not s.airborne:
				s._takeoff()
			_pose_steps(s, 20)
		"air_open":
			_spawn(s, 10.0)
			s._takeoff()
			_pose_steps(s, 140)
		"air_spot":
			_spawn(s, 10.0)
			s._takeoff()
			s.spot = 1.0
			_pose_steps(s, 120)
		"flip_tuck":
			_spawn(s, 10.0)
			s._takeoff()
			s.tuck_s = 1.0
			s._wx = 3.0
			# Match _air(): holding tuck folds the body into a tight ball.
			s.crouch = 0.35 + s.tuck_s * 0.95
			_pose_steps(s, 80)
		"rail_enter":
			var r := _longest_rail(s)
			if not r.is_empty() and _mount_rail(s, r, 0.12, 5.0):
				_pose_steps(s, 36)
		"rail_balance":
			var r := _longest_rail(s)
			if not r.is_empty() and _mount_rail(s, r, 0.12, 5.0):
				s.rail_bal = 0.3
				_pose_steps(s, 48)
		"rail_switchup":
			var r := _longest_rail(s)
			if not r.is_empty() and _mount_rail(s, r, 0.12, 5.0):
				s._rail_switchup()
				_pose_steps(s, 10)
		"sw_leave":
			var r := _longest_rail(s)
			if not r.is_empty() and _mount_rail(s, r, 0.12, 5.0):
				s._leave_rail(false)
				_pose_steps(s, 12)
		"landing_compress":
			_spawn(s, 12.0)
			s.controls = true
			_steps(s, 20)
			s.compression = 1.0
			_pose_steps(s, 16)
		"sketch_recover":
			_spawn(s, 12.0)
			s.controls = true
			s._sketch = 0.85
			s._sketch_t = 0.1
			s._sketch_side = 1.0
			_pose_steps(s, 12)
		"pole_plant":
			_spawn(s, 10.0)
			s.controls = true
			_steps(s, 10)
			s._plant_t = 0.34
			s._plant_side = 1.0
			_pose_steps(s, 6)
		"push":
			_spawn(s, 4.0)
			s.controls = true
			s.in_tuck = 1.0
			_steps(s, 80)
		"cheer":
			_spawn(s, 0.0)
			s.auto_brake = true
			_steps(s, 120)
		_:
			push_error("Unknown pose scenario: " + name)


## Capture a deterministic pose: run the scenario, settle the per-ski
## smoother on the fixed clock, and leave transforms ready for rendering.
static func capture(s: Skier, name: String) -> void:
	run(s, name)
	for i in 32:
		s.update_visual(1.0, DT)


static func transform_array(xf: Transform3D) -> Array:
	var b := xf.basis
	var o := xf.origin
	return [o.x, o.y, o.z,
		b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z]


static func snapshot(s: Skier) -> Dictionary:
	var j := {}
	for k in s.joints.keys():
		var v: Vector3 = s.joints[k]
		j[k] = [v.x, v.y, v.z]
	var rig := {}
	for k in s.rig_pose.keys():
		rig[k] = transform_array(s.rig_pose[k])
	return {"joints": j, "rig": rig}
