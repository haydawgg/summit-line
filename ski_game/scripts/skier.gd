class_name Skier
extends Node3D
## Physics-driven freestyle skier.
##
## GROUND: point-mass ski model (gravity along the slope, edge grip that
##         redirects velocity, skid friction, drag), butters, pop charging.
## AIR:    rigid body. Angular momentum is set at takeoff (upper-body wind-up,
##         flip lean, carve rotation, trajectory) and conserved in flight;
##         tucking lowers the moment of inertia and speeds rotation up. The
##         sticks only add a little "body English" torque.
## RAIL:   1-D slide along a rail/box with an unstable balance you correct.
## RAGDOLL: Verlet particle ragdoll on crash.

signal crashed
signal took_off
signal trick_done(info: Dictionary)
signal fence_hit(strength: float)
## One report per jump, from takeoff to touchdown (for tuning and the F7 overlay).
signal jump_report(info: Dictionary)
## Discrete control/contact events for audio and gamepad haptics.
signal popped(charge: float)
signal coil_released(charge: float)
signal pumped(power: float)
signal landed(impact: float, clean: bool, has_trick_report: bool)
signal rail_switchup(count: int)

enum St { GROUND, AIR, RAIL, RAGDOLL }

const SnowWake := preload("res://scripts/snow_wake.gd")
const SKI_FLOW_REVISION := 5
const PHYSICS_REVISION := SKI_FLOW_REVISION
# Older crashes take their elbow/ski hints from the last drawn pose.
# Change the displayed jump only once the crash seed is independent of it.
const FIXED_CRASH_POSE_REVISION := 4
const BUTTER_MIN_SPEED := 3.0  # m/s average over the butter
const G := 9.81
const MASS := 80.0
const MU_SNOW := 0.03
const MU_SKID := 1.05
const CDA_STAND := 0.60
const CDA_TUCK := 0.25
const RHO := 1.1
const MAX_EDGE := 1.08
const EDGE_LOAD_RATE := 3.5  # rad/s
const EDGE_RELEASE_RATE := 7.5
const SIDECUT_R := 14.0
const MAX_LAT_ACC := 24.0
const BRAKE_PIVOT_RATE := 7.0  # rad/s into and out of the slide
const BRAKE_UNLOAD := 0.97    # fraction of lateral grip shed in a neutral speed check
const THIGH := 0.46
const SHIN := 0.46
const UPPER_ARM := 0.30
const FOREARM := 0.28
const POLE_LEN := 1.18

# rigid-body flight (inertia in body frame: x = pitch/flip, y = yaw/spin, z = roll)
const I_OPEN := Vector3(13.0, 2.2, 12.0)
const I_TUCK := Vector3(4.6, 1.15, 5.0)
const SPIN_OPEN := 6.2
const FLIP_OPEN := 4.0
const ROLL_OPEN := 1.6
const AIR_TORQUE := Vector3(5.0, 1.2, 3.0)
const ROLL_TORQUE := 1.5   # subtle left-stick body roll in the air (not during grabs)
const POP_MIN := 1.3
const POP_MAX := 4.3
const COYOTE := 0.1
const RAIL_MAGNET := 0.32
const RAIL_MAX_ENTRY := 62.0  # degrees off the rail line before it catches an edge
const RAIL_GRADE_SKETCH := 30.0  # entry angle (deg) above which a mount is sketchy
const RAIL_BALANCE_LIMIT := 0.6
const RAIL_SWITCHUP_CD := 0.35   # seconds between deliberate switch-up taps
const TRANSFER_WINDOW_START := 0.58
const TRANSFER_WINDOW_END := 0.95
const TRANSFER_STICK := 0.64
const TRANSFER_CHARGE := 0.48
const TRANSFER_PUSH := 3.1       # m/s across the box; no air steering or homing
const SKETCH_STEER_START := 0.26  # limited edges at contact, full control at recovery
# Wind-up release timing: hold the spin stick to coil the upper body, let go to
# fire it. A charge released while still on the snow leaks away; leaving the
# snow still coiled starts the spin already twisted off line.
const WIND_RATE := 4.5
const SPIN_LEAK := 2.4
const HOLD_TWIST := 0.30
const CLEAN_MAX := 0.55
# A fresh grip uses the normal 0.5 boundary. Once held, the stick has to
# cross the wider band before a different grab can take over.
const GRAB_ENTER := 0.58
const GRAB_KEEP := 0.42
# Pumping: hold tuck to absorb terrain compressions and landings, then let go
# to extend the legs and push off along the snow.
const PUMP_CAP := 1.6
const PUMP_ABSORB := 1.2
const PUMP_LAND := 0.075
const PUMP_GAIN := 1.15
const PUMP_MIN := 0.12
const PUMP_DECAY := 0.25
const LAND_TILT := [26.0, 36.0, 50.0]
const LAND_YAW := [20.0, 30.0, 44.0]
const ASSIST_K := [0.0, 0.6, 1.8]

var terrain: Terrain
var rails: Array[Dictionary] = []
var assist := 0

var state := St.GROUND
var pos := Vector3.ZERO
var vel := Vector3.ZERO
var com := Vector3.ZERO
var yaw := 0.0
var edge := 0.0
var ground_n := Vector3.UP
var body_basis := Basis()
var ang_mom := Vector3.ZERO
var controls := false
var auto_brake := false
var physics_revision: int = PHYSICS_REVISION
var legacy_brake := false  # Only for playing input recordings made before speed checks.
var fences_on := true

var grounded: bool:
	get:
		return state == St.GROUND
var is_crashed: bool:
	get:
		return state == St.RAGDOLL
var airborne: bool:
	get:
		return state == St.AIR
var on_rail: bool:
	get:
		return state == St.RAIL

# --- inputs (written by the game every frame)
var in_lx := 0.0
var in_ly := 0.0
var in_rx := 0.0
var in_ry := 0.0
var in_pop := 0.0
var in_tuck := 0.0
var in_brake := 0.0
var in_grab_l := false
var in_grab_r := false

var _lx := 0.0
var _ly := 0.0
var _rx := 0.0
var _ry := 0.0
var _tk := 0.0
var _br := 0.0

# --- derived state
var speed := 0.0
var skid := 0.0
var lat_acc := 0.0
var side_force := 0.0
var wind := 0.0
var pop_charge := 0.0
var _pop_held := false
var _pop_blocked := false
var _pop_peak := 0.0
var _pop_hold := 0.0
var _since_ground := 99.0
var _ground_yaw_rate := 0.0
var tuck_s := 0.0
var brake_s := 0.0
var butter := 0.0
var riding_switch := false

var air_t := 0.0
var air_yaw := 0.0
var air_flip := 0.0
var air_max_tilt := 0.0
var takeoff_switch := false
var grab_name := ""
var grab_side := 0
var grab_t := 0.0
var grabs: Array = []
var shifty_amt := 0.0
var shifty_max := 0.0
var butter_yaw := 0.0
var butter_t := 0.0
var butter_dist := 0.0
## A butter must travel at this average speed to score; 0 for recordings made
## before the scoring rule (spinning on the spot used to count).
var butter_min_speed := BUTTER_MIN_SPEED
var _pending_rail: Dictionary = {}

var rail_i := -1
var rail_t := 0.0
var rail_speed := 0.0
var rail_bal := 0.0
var rail_bal_v := 0.0
var _rail_dir := Vector3.FORWARD
var _rail_exit_t := 0.0
var _rail_switch_cd := 0.0
var _rail_brake_prev := false

# --- visual state
var lean := 0.0
var crouch := 0.25
var compression := 0.0
var smooth_up := Vector3.UP
var twist := 0.0
var joints := {}
## Renderer-agnostic pose output filled by _pose(): bone transforms in body
## space, consumed by the skeletal renderer and the pose lab.
var rig_pose := {}
var rig_mode := "segmented"
var _rig_ready := false
var _rig_skeleton: Skeleton3D
var _rig_meshes: Array[MeshInstance3D] = []
var _rig_rest := {}
const _RIG_HIDE := ["torso", "pelvis", "shin_l", "shin_r", "thigh_l", "thigh_r"]
const RIG_BONES := [
	["pelvis", -1], ["spine_01", 0], ["spine_02", 1], ["chest", 2],
	["neck", 3], ["head", 4],
	["clavicle_l", 3], ["upperarm_l", 6], ["forearm_l", 7],
	["clavicle_r", 3], ["upperarm_r", 9], ["forearm_r", 10],
	["thigh_l", 0], ["shin_l", 12],
	["thigh_r", 0], ["shin_r", 14],
]
const RIG_BONE_INDEX := {
	"pelvis": 0, "spine_01": 1, "spine_02": 2, "chest": 3, "neck": 4, "head": 5,
	"clavicle_l": 6, "upperarm_l": 7, "forearm_l": 8,
	"clavicle_r": 9, "upperarm_r": 10, "forearm_r": 11,
	"thigh_l": 12, "shin_l": 13, "thigh_r": 14, "shin_r": 15,
}
const RIG_PELVIS_Y := 1.12
const RIG_SPINE_LEN := 0.50
var _t := 0.0
var _idle_t := 0.0
var _rng := RandomNumberGenerator.new()
var _previous_transform := Transform3D.IDENTITY
var _previous_focus := Vector3.ZERO
var render_focus := Vector3.ZERO
var _air_weight := 0.0
var _grab_weight := 0.0
var _grab_handoff := false
var _pose_grab := ""
var _pose_side := 0
# Visual-only animation drivers (advanced on the fixed clock in _advance_pose).
var _extend := 0.0       # takeoff leg/arm extension, rising then decaying
var _extend_t := 9.0     # time since the last takeoff
var _extend_amt := 0.6   # nominal power for the original envelope
var _crash_extend_amt := 0.6  # exact previous amplitude for deterministic crash seeds
# Ground jumps have their own presentation envelope. Keep the original
# extension for pumps, rail exits and repeatable crash seeds.
const TAKEOFF_HANDOFF := 0.10
var _takeoff_age := TAKEOFF_HANDOFF
var _takeoff_overlap := 0.0
var _takeoff_wind := 0.0
var _takeoff_load := 0.0
var _takeoff_basis_error := Quaternion.IDENTITY
var _previous_takeoff_rotation := Quaternion.IDENTITY
var _jump_pose_active := false
var _jump_pose_age := 0.0
var _jump_pose_peak := 0.0
var _jump_pose_end := 0.0
var _jump_pose_from := 0.0
var _jump_pose_strength := 0.0
var _lead := 0.0         # upper body leading (+) or checking (-) the spin, rad
var _wrap := 0.0         # arms wrapping into the spin, -1..1
const SPOT_YAW_LIMIT := 1.25
var _head_yaw := 0.0     # head turned beyond the chest, rad
var _shift := 0.0        # shifty: skis and legs swung relative to the body, rad
var _load := 0.0         # flip wind-up on the ground (-1 back .. 1 front)
var _rail_w := 0.0       # balance arms on rails, 0..1
var _rail_antic := 0.0   # approaching a rail ahead, 0..1
var _rail_antic_side := 1.0  # +1 rail lies to the right of travel
var _rail_entry := 0.0   # decaying balance jolt from mounting a rail
var _rail_entry_side := 1.0
var _switchup_t := 9.0   # time since a switch-up re-lock
# Separate from the re-lock pulse: re-landing on the same rail need not flip yaw.
const SWITCH_TURN_TIME := 0.25
var _turn_offset := 0.0
var _turn_time := SWITCH_TURN_TIME
# Render-only residual between the last flight pose and a magnetic rail catch.
const RAIL_CATCH_TIME := 0.08
var _catch_left := 0.0
var _catch_weight := 0.0
var _catch_previous := 0.0
var _catch_offset := Vector3.ZERO
var _catch_tilt := Quaternion.IDENTITY
var _catch_focus := Vector3.ZERO
var _brace := 0.0        # prepare for snow before impact, decay through absorption
var _landing_tuck := 0.0 # last airborne tuck, for the visual handoff only
var _rail_leave_t := 9.0 # time since leaving a rail (pretzel-out)
var _rail_leave_amp := 0.0
var _rail_leave_side := 1.0
var _land_eta := 9.0     # seconds until touchdown, refreshed ten times a second
var _eta_t := 0.0
# Preserve the original extension amount when reconstructing crash poses
# for existing replays. Never use this carry for displayed ground jumps.
var _crash_pop_power := 0.0
# Telemetry for the jump in progress.
var _jump := {}
var _takeoff_pop := -1.0
var _wind_peak := 0.0
var _spin_fire := 0.0     # released spin charge (signed), leaks on the snow
var _coil_fired := false  # current wind-up has been released
var _coil_fire_z := NAN   # world z where the coil was released
var _pump := 0.0          # stored leg compression, released as speed when extending
var _pump_armed := false  # loaded while tucked, ready to extend
var _stagger := 0.0       # seconds of recovery after a sketchy landing
var _stagger_duration := 0.0
var _tweak := 0.0        # how far a held grab has been pulled into its tweak
# Pose-only phase blends: ease coil release into extension, impact into
# absorption, and rail-mount jolt into balance so phase hand-offs never pop.
var _coil_w := 0.0
var _land_w := 0.0
var _land_peak := 0.0   # compression at the last impact, shapes the recovery
var _land_last := 0.0
var _rail_absorb := 0.0
var _ext_pose := 0.0
var _cheer_pose_t := -1.0
var _cheer_fade := 1.0
# Elbow bend-plane hints carried between poses so the arm IK never flips
# through its pole singularity when an arm swings past the fixed pole.
const ELBOW_POLE_L := Vector3(0.7, -0.4, -0.6)
const ELBOW_POLE_R := Vector3(-0.7, -0.4, -0.6)
var _elbow_dir_l := Vector3(0.75, -0.43, 0.47).normalized()
var _elbow_dir_r := Vector3(-0.75, -0.43, 0.47).normalized()
# Secondary motion: jolts the body feels (landings, bumps, turn changes)
# throw the arms and poles off their pose, and the legs absorb them.
var _pv := Vector3.ZERO      # velocity on the previous pose tick
var _sf_lp := Vector3(0.0, G, 0.0)
var _sway := Vector3.ZERO    # hand/pole offset, body frame (m)
var _sway_v := Vector3.ZERO
var _susp := 0.0             # extra hip drop from absorbing terrain (m)
var _susp_v := 0.0
var _ski_prev_l := Transform3D()  # smoothed per-ski pose (snow following)
var _ski_prev_r := Transform3D()
var _ski_prev_valid := false
var _counter := 0.0          # upper body turned toward the fall line (rad)
var _plant_t := 1.0          # pole plant progress 0..1 (1 = idle)
var _plant_side := 1.0       # +1 left hand, -1 right hand
var _plant_pt := Vector3.ZERO
var _plant_fixed := false
var _plant_swing := 0.0      # visual sweep, including interrupted plants
var _plant_reach := Vector3.ZERO
var _edge_sign := 0.0
var _push_w := 0.0           # double-pole push on the flat
var _push_ph := 0.0
var _still := 0.0            # standing still (idle life)
var _sketch := 0.0           # how close the last landing came to a crash
var _sketch_t := 9.0
var _sketch_side := 1.0
var _cheer_t := -1.0         # time since stopping at the finish (-1 = not)

var crash_reason := ""
var debug_rails := false

var pivot: Node3D
var body: Node3D
var ski_l: Node3D
var ski_r: Node3D
var boot_l: Node3D
var boot_r: Node3D
var m := {}
var _wake: SnowWake
var spray: GPUParticles3D
var burst: GPUParticles3D


func _ready() -> void:
	_build_model()


## Select how the rider's deformable body is drawn: "segmented" (overlapping
## rigid segments) or "skeletal" (skinned mesh driven by the rig skeleton).
func set_rig_mode(mode: String) -> void:
	rig_mode = mode
	if _rig_ready:
		_show_rig_mode()


func _show_rig_mode() -> void:
	if not _rig_ready:
		return
	var skeletal := rig_mode == "skeletal"
	if skeletal:
		# Segmented frames keep rig_pose current without writing the hidden skeleton.
		# Catch up before revealing the skin, even between visual updates.
		_apply_rig_pose()
	for key in _RIG_HIDE:
		if m.has(key):
			(m[key] as MeshInstance3D).visible = not skeletal
	for mi in _rig_meshes:
		mi.visible = skeletal


# ============================================================ simulation ==

func idle(dt: float) -> void:
	_idle_t += dt
	_still = move_toward(_still, 1.0, dt * 1.5)


func step(dt: float) -> void:
	_previous_focus = _display_focus()
	if not is_crashed:
		_previous_transform = _visual_transform()
		_previous_takeoff_rotation = _takeoff_rotation()
	_t += dt
	_read_inputs(dt)
	match state:
		St.GROUND:
			_step_ground(dt)
		St.AIR:
			_step_air(dt)
		St.RAIL:
			_step_rail(dt)
		St.RAGDOLL:
			_step_ragdoll(dt)
			return
	if state != St.RAGDOLL:
		_fence()
	if not is_crashed:
		_advance_pose(dt)
	if grounded:
		var scrape := skid + 0.4 * absf(butter)
		_wake.sample(_t, pos, _ground_basis(), vel, lat_acc / MAX_LAT_ACC, scrape)
	speed = vel.length()


## Wind-up coil and spin release. Holding the upper-body stick (left/right)
## coils the body; letting go fires the coil into a spin charge. A charge
## released while still on the snow leaks away, while taking off still coiled
## keeps the spin but leaves the skis twisted off the travel line.
func _update_coil(dt: float) -> void:
	var old := wind
	# Buttering uses the right stick to spin on the press, not to wind up.
	if state == St.GROUND and controls and not auto_brake and absf(_ly) > 0.35 and speed < 22.0:
		_spin_fire = move_toward(_spin_fire, 0.0, dt * SPIN_LEAK)
		return
	wind = move_toward(wind, _rx, dt * WIND_RATE)
	_wind_peak = maxf(absf(wind), _wind_peak - dt * 1.5)
	if old != 0.0:
		if _rx * signf(old) > 0.12:
			# Still pushing the same way: winding or holding, not releasing.
			if _coil_fired:
				_coil_fired = false
				_spin_fire = 0.0
				_coil_fire_z = NAN
			elif absf(wind) > absf(old) + 1e-9:
				# A fresh wind-up overrides any charge still leaking from before.
				_spin_fire = 0.0
				_coil_fire_z = NAN
		elif not _coil_fired:
			# Let go: the coiled body snaps loose as a spin charge.
			_coil_fired = true
			_spin_fire = old
			_coil_fire_z = pos.z
			coil_released.emit(absf(old))
	elif wind != 0.0 and _coil_fired:
		# Starting a new coil once the last one has fully unwound.
		_coil_fired = false
		_spin_fire = 0.0
		_coil_fire_z = NAN
	_spin_fire = move_toward(_spin_fire, 0.0, dt * SPIN_LEAK)


func cancel_pop() -> void:
	_pop_held = false
	_pop_hold = 0.0
	_pop_peak = 0.0
	pop_charge = 0.0
	_pop_blocked = in_pop >= 0.12


func _read_inputs(dt: float) -> void:
	var on := controls and not auto_brake
	_lx = in_lx if on else 0.0
	_ly = in_ly if on else 0.0
	_rx = in_rx if on else 0.0
	_ry = in_ry if on else 0.0
	_tk = in_tuck if on else 0.0
	_br = in_brake if on else 0.0
	if auto_brake:
		_br = 1.0
	_stagger = maxf(0.0, _stagger - dt)
	if _stagger > 0.0:
		# An edge can help catch the slide, but tricks/tuck/pop still have
		# to wait. Let effective steering recover smoothly over the stumble.
		if physics_revision >= SKI_FLOW_REVISION and grounded:
			var recovered := 1.0 - _stagger / maxf(_stagger_duration, dt)
			_lx *= lerpf(SKETCH_STEER_START, 1.0, smoothstep(0.0, 1.0, recovered))
		else:
			_lx = 0.0
		_ly = 0.0
		_rx = 0.0
		_ry = 0.0
		_tk = 0.0
	if state == St.GROUND or state == St.RAIL:
		_update_coil(dt)
	if _stagger > 0.0:
		cancel_pop()
		return
	# Only an existing ground charge can be released during coyote time.
	if not on or is_crashed or (airborne and (not _pop_held or _since_ground >= COYOTE)):
		cancel_pop()
		return
	var p := in_pop
	if _pop_blocked:
		_pop_blocked = p >= 0.12
		return
	if p > 0.22 and not airborne:
		if not _pop_held:
			_pop_held = true
			_pop_hold = 0.0
			_pop_peak = 0.0
		_pop_hold += dt
		_pop_peak = maxf(_pop_peak, p)
		pop_charge = clampf(_pop_hold / 0.38, 0.0, 1.0) * _pop_peak
	elif _pop_held and p < 0.12:
		var charge := pop_charge
		cancel_pop()
		_do_pop(charge)


func _inertia(t: float) -> Vector3:
	return I_OPEN.lerp(I_TUCK, clampf(t, 0.0, 1.0))


func _flight_inertia() -> Vector3:
	var I := _inertia(tuck_s)
	I.y *= 1.0 + 1.1 * spot
	I.x *= 1.0 + 0.45 * spot
	return I


func _com_height() -> float:
	return lerpf(0.92, 0.62, clampf(crouch, 0.0, 1.3) / 1.3)


func _ground_basis() -> Basis:
	var hdir := Vector3(sin(yaw), 0.0, cos(yaw))
	var fwd := (hdir - ground_n * hdir.dot(ground_n)).normalized()
	var left := ground_n.cross(fwd).normalized()
	return Basis(left, ground_n, fwd)


func _do_pop(c: float) -> void:
	_crash_pop_power = c
	popped.emit(c)
	var imp := lerpf(POP_MIN, POP_MAX, c)
	match state:
		St.GROUND:
			vel += ground_n * imp
			_takeoff_pop = c
			_takeoff()
		St.RAIL:
			vel += Vector3.UP * imp * 0.9
			# A deliberate side push at the marked box exit changes only
			# launch velocity. The new rail still requires an actual catch.
			if c >= TRANSFER_CHARGE and _lx >= TRANSFER_STICK and transfer_window():
				vel += _rail_dir.cross(Vector3.UP).normalized() * TRANSFER_PUSH
				_pending_rail["transfer_target"] = rails[rail_i].transfer_to
			_leave_rail(true, c)
		St.AIR:
			if _since_ground < COYOTE:
				vel += ground_n * imp
				# A late pop, just after the skis left the snow.
				_jump["pop"] = c
				_jump["late"] = _since_ground
				# re-aim the neutral rotation for the new, higher trajectory
				var I := _inertia(tuck_s)
				var keep := ang_mom - _neutral_L
				ang_mom = keep
				_add_neutral_rotation(I)
				# The impulse belongs to this jump, not the next natural lip.
				if physics_revision >= FIXED_CRASH_POSE_REVISION:
					_start_jump_pose(c, time_to_land(), _jump_extension())


# ---------------------------------------------------------------- ground --

func _step_ground(dt: float) -> void:
	var n := terrain.normal(pos.x, pos.z)
	ground_n = n
	var spd := vel.length()
	_since_ground = 0.0
	var steer := -_lx if riding_switch else _lx

	# butter: nose/tail press from the lower-body stick
	var bt := 0.0
	if absf(_ly) > 0.35 and spd < 22.0:
		bt = _ly
	butter = move_toward(butter, bt, dt * 5.0)

	# It's quicker to flatten a loaded ski than to build pressure on the
	# other edge. Ease back to the normal rate before crossing flat so
	# small corrections and setting the next edge keep their precision.
	var target_edge := steer * MAX_EDGE * (1.0 - absf(butter) * 0.6)
	var rate := EDGE_LOAD_RATE
	if physics_revision >= 3 and (target_edge - edge) * edge < 0.0:
		rate = lerpf(EDGE_LOAD_RATE, EDGE_RELEASE_RATE, smoothstep(0.1, 0.55, absf(edge)))
	edge = move_toward(edge, target_edge, dt * rate)
	var se := sin(edge)
	var carve_rate := se / SIDECUT_R * spd
	var cap := MAX_LAT_ACC * 1.12 / maxf(spd, 1.0)
	carve_rate = clampf(carve_rate, -cap, cap)
	var pivot_rate := (se / sin(MAX_EDGE)) * lerpf(1.9, 0.0, clampf(spd / 12.0, 0.0, 1.0))
	var yaw_rate := -(carve_rate + pivot_rate)
	if absf(butter) > 0.3:
		yaw_rate += -_rx * 3.4 * absf(butter)

	# A speed check turns the skis across the slide, not the slide into a
	# carve. Unload the edges as the feet pivot; leaning still bites enough
	# to steer the check. Holding the brake continues into a full stop.
	# Old replays use horizontal yaw and keep pivoting through release.
	var releasing := not legacy_brake and _br <= 0.01
	brake_s = move_toward(brake_s, _br, dt * (4.0 if releasing else 5.0))
	var unload := 0.85 * brake_s
	var line := Vector3(vel.x, 0.0, vel.z)
	if brake_s > 0.01 and line.length() > 1.0:
		if not legacy_brake:
			# Inverse of projecting a horizontal heading onto this patch of snow.
			line = vel - n * (vel.y / maxf(n.y, 0.001))
		var vyaw := atan2(line.x, line.z)
		if riding_switch:
			vyaw = wrapf(vyaw + PI, -PI, PI)
		var rel := wrapf(yaw - vyaw, -PI, PI)
		if not releasing:
			var side := 1.0
			if absf(steer) > 0.1:
				side = -signf(steer)
			elif absf(rel) > 0.05:
				side = signf(rel)
			var target := vyaw + side * deg_to_rad(80.0)
			var diff := wrapf(target - yaw, -PI, PI)
			yaw_rate = lerpf(yaw_rate, clampf(diff * 8.0, -BRAKE_PIVOT_RATE, BRAKE_PIVOT_RATE), brake_s)
			if not legacy_brake:
				unload = maxf(brake_s, _br) * lerpf(BRAKE_UNLOAD, 0.85, absf(steer))
		elif controls and _stagger <= 0.0 and absf(butter) < 0.3:
			# Release rolls the skis back onto the current travel line; let
			# the next carve bite as they straighten. This is a foot pivot,
			# not a body rotation to carry into a spin at takeoff.
			yaw -= clampf(rel, -BRAKE_PIVOT_RATE * dt, BRAKE_PIVOT_RATE * dt)
			unload = BRAKE_UNLOAD * smoothstep(0.0, 0.2, absf(rel))
	yaw = wrapf(yaw + yaw_rate * dt, -PI, PI)
	_ground_yaw_rate = yaw_rate
	if absf(butter) > 0.5:
		butter_yaw += -_rx * 3.4 * absf(butter) * (1.0 - brake_s) * dt
		butter_t += dt
		butter_dist += spd * dt
	elif butter_t > 0.0:
		_finish_butter()

	var hdir := Vector3(sin(yaw), 0.0, cos(yaw))
	var f := (hdir - n * hdir.dot(n)).normalized()
	var v_before := vel
	var g_t := Vector3(0.0, -G, 0.0) + n * (G * n.y)
	vel += g_t * dt
	tuck_s = move_toward(tuck_s, _tk, dt * 3.0)
	if controls and tuck_s > 0.5 and spd < 7.0:
		vel += f * (-1.0 if riding_switch else 1.0) * 2.4 * dt
	spd = vel.length()
	skid = 0.0
	lat_acc = 0.0
	if spd > 0.05:
		var vdir := vel / spd
		var fwd := f if vdir.dot(f) >= 0.0 else -f
		var ang := vdir.signed_angle_to(fwd, n)
		var grip := MAX_LAT_ACC * (1.0 - unload) * (1.0 - 0.55 * absf(butter))
		var max_turn := grip * dt / spd
		var turn := clampf(ang, -max_turn, max_turn)
		vel = vel.rotated(n, turn)
		lat_acc = turn / dt * spd
		var s := absf(sin(ang))
		skid = clampf(s * 2.5, 0.0, 1.0) * clampf(spd / 6.0, 0.0, 1.0)
		var load := G * n.y + absf(lat_acc) * 0.18
		var cda := lerpf(CDA_STAND, CDA_TUCK, tuck_s) + 0.25 * brake_s
		var decel := MU_SNOW * load + MU_SKID * G * n.y * s + 0.5 * RHO * cda * spd * spd / MASS
		if brake_s > 0.0 and spd < 4.0:
			decel += 3.0 * brake_s
		vel = vel.normalized() * maxf(spd - decel * dt, 0.0)
		if spd > 1.0:
			riding_switch = vdir.dot(f) < 0.0
	# Extending loaded legs pushes the skis along the snow (pump).
	if controls and not auto_brake and _stagger <= 0.0 and _pump_armed and _tk < 0.25 and _pump >= PUMP_MIN:
		# Keep the downhill component. Flattening before projection kicks
		# a diagonal pump sideways on steep landings.
		var run_dir := vel if physics_revision >= 4 else Vector3(vel.x, 0.0, vel.z)
		var push_dir := (run_dir - n * run_dir.dot(n)).normalized() if run_dir.length() > 0.2 else f
		var power := clampf(_pump / PUMP_CAP, 0.0, 1.0)
		vel += push_dir * (_pump * PUMP_GAIN)
		_extend_t = 0.0
		_extend_amt = 0.35 + 0.4 * power
		_crash_extend_amt = _extend_amt
		_jump_pose_active = false
		pumped.emit(power)
		_pump = 0.0
		_pump_armed = false
	elif _pump > 0.0:
		_pump = move_toward(_pump, 0.0, dt * PUMP_DECAY)
		if _pump < PUMP_MIN:
			_pump_armed = false
	if vel.length() < 0.15 and (g_t.length() < 0.8 or brake_s > 0.5):
		vel = Vector3.ZERO
	var snow_f := (vel - v_before) / dt - g_t
	side_force = lerpf(side_force, snow_f.dot(n.cross(f)), clampf(dt * 12.0, 0.0, 1.0))

	var np := pos + vel * dt
	var h := terrain.height(np.x, np.z)
	# Leave convex lips even at low speed. Allow for float noise far downhill.
	var gap := np.y - h
	var tolerance := maxf(0.0001, (absf(np.y) + absf(np.z)) * 1.2e-7)
	if gap > 0.5 * G * dt * dt + tolerance:
		pos = np
		_takeoff()
		return
	# Redirect along the actual chord. A sudden uphill change absorbs the
	# normal component instead of redirecting full speed up a wall.
	np.y = h
	var disp := np - pos
	var run := Vector2(disp.x, disp.z).length()
	if disp.y > run * 1.5 + 0.001:
		crash_reason = "steep terrain"
		_crash()
		return
	if disp.length_squared() > 1e-10:
		vel = vel.project(disp)
	pos = np
	# Leg absorption: terrain pushing up through the skis loads the pump.
	if controls and not auto_brake and _stagger <= 0.0 and tuck_s > 0.3:
		var excess := ((vel - v_before) / dt).dot(n)
		if excess > 0.4:
			_pump = minf(_pump + excess * dt * PUMP_ABSORB, PUMP_CAP)
			if _pump >= PUMP_MIN:
				_pump_armed = true
	_try_rail()


func _finish_butter() -> void:
	var moving := butter_dist >= butter_min_speed * butter_t
	if butter_t > 0.35 and absf(butter_yaw) > deg_to_rad(150.0) and moving and state != St.RAGDOLL:
		trick_done.emit({"kind": "butter", "nose": butter >= 0.0,
			"spin": rad_to_deg(butter_yaw), "time": butter_t, "clean": true})
	butter_yaw = 0.0
	butter_t = 0.0
	butter_dist = 0.0


func _takeoff() -> void:
	var animate := physics_revision >= FIXED_CRASH_POSE_REVISION
	var departure := _pose_transform().basis if animate else Basis.IDENTITY
	var charge := maxf(0.0, _takeoff_pop)
	if butter_t > 0.0:
		_finish_butter()
	state = St.AIR
	body_basis = _ground_basis()
	crouch = maxf(crouch, 0.3)
	com = pos + body_basis.y * _com_height()
	var I := _inertia(tuck_s)
	# A coil released on the snow carries its (leaked) charge into the spin;
	# leaving while still coiled gives the full spin but starts twisted off line.
	var spin_amt := clampf(_spin_fire if _coil_fired else wind, -1.0, 1.0)
	var twist := 0.0 if _coil_fired else wind
	if twist != 0.0:
		body_basis = Basis(body_basis.y, -twist * HOLD_TWIST) * body_basis
	# Leave the rendered root in the snow pose, then let the physical spin
	# carry it forward without the instantaneous jump into the held twist.
	if animate:
		_takeoff_basis_error = (departure * body_basis.transposed()).get_rotation_quaternion()
		_takeoff_wind = wind
		_takeoff_load = _coil_w
		_takeoff_age = 0.0
		_takeoff_overlap = 1.0
	var cork := clampf(absf(spin_amt) * 2.0, 0.0, 1.0)
	var w_body := Vector3(_ry * FLIP_OPEN, -spin_amt * SPIN_OPEN + _ground_yaw_rate * 0.7, _lx * ROLL_OPEN * cork)
	ang_mom = body_basis * (I * w_body)
	_add_neutral_rotation(I)
	_open_jump("ground", wind)
	takeoff_switch = riding_switch
	spot = 0.0
	_wx = w_body.x
	_wy = w_body.y
	air_t = 0.0
	air_yaw = 0.0
	air_flip = 0.0
	air_max_tilt = 0.0
	grabs = []
	grab_name = ""
	shifty_max = 0.0
	_since_ground = 0.0
	wind = 0.0
	_spin_fire = 0.0
	_coil_fired = false
	_coil_fire_z = NAN
	_extend_t = 0.0
	_extend_amt = 0.55 + 0.45 * charge
	_crash_extend_amt = 0.55 + 0.45 * _crash_pop_power
	_crash_pop_power = 0.0
	_land_eta = time_to_land()
	_eta_t = 0.1
	if animate:
		_start_jump_pose(charge, _land_eta)
	took_off.emit()


# ------------------------------------------------------------------- air --

var _neutral_L := Vector3.ZERO
var spot := 0.0
var _wy := 0.0
var _wx := 0.0


## Body-frame angular velocity in the air (x = flip, y = spin).
func air_rates() -> Vector2:
	return Vector2(_wx, _wy)


func _flight_velocity(v: Vector3, dt: float) -> Vector3:
	v.y -= G * dt
	var cda := lerpf(CDA_STAND, CDA_TUCK, tuck_s)
	return v * (1.0 - 0.5 * RHO * cda * v.length() * dt / MASS)


## Seconds until the skis reach the snow on the current ballistic path.
func time_to_land() -> float:
	var p := pos
	var v := vel
	var t := 0.0
	while t < 4.0:
		v = _flight_velocity(v, 0.02)
		p += v * 0.02
		t += 0.02
		if p.y <= terrain.height(p.x, p.z):
			return t
	return t

## A clean takeoff rotates the body with the trajectory so it arrives square
## to the landing. Predict the flight against the terrain and add exactly that
## rotation (current tuck); tucking or arm-waving then changes it.
func _add_neutral_rotation(I: Vector3) -> void:
	var p := com
	var v := vel
	var t := 0.0
	var dt := 0.02
	var up_land := Vector3.UP
	var found := false
	while t < 5.0:
		v = _flight_velocity(v, dt)
		p += v * dt
		t += dt
		var feet := p - Vector3.UP * _com_height()
		if feet.y <= terrain.height(feet.x, feet.z):
			up_land = terrain.normal(feet.x, feet.z)
			found = true
			break
	if not found or t < 0.15:
		_neutral_L = Vector3.ZERO
		return
	var up0 := body_basis.y
	var axis := up0.cross(up_land)
	var ang := up0.angle_to(up_land)
	if axis.length() < 0.0001:
		_neutral_L = Vector3.ZERO
		return
	var w := axis.normalized() * (ang / t)
	_neutral_L = body_basis * (I * (body_basis.transposed() * w))
	ang_mom += _neutral_L

func _open_jump(source: String, wind_at: float) -> void:
	var wb := (body_basis.transposed() * ang_mom) / _inertia(tuck_s)
	var hv := Vector2(vel.x, vel.z).length()
	var held := 0.0 if _coil_fired else wind_at
	_jump = {"source": source, "pos": pos, "speed": vel.length(),
		"angle": rad_to_deg(atan2(vel.y, hv)), "pop": _takeoff_pop, "late": 0.0,
		"wind": wind_at, "wind_peak": _wind_peak, "spin_q": _spin_fire, "coil": held,
		"spin_fire_z": _coil_fire_z, "spin_rate": rad_to_deg(wb.y),
		"flip_rate": rad_to_deg(wb.x), "tuck": tuck_s, "switch": riding_switch}
	_takeoff_pop = -1.0


func _close_jump(result: String, extra := {}) -> void:
	if _jump.is_empty():
		return
	var info := _jump.duplicate()
	info.merge({"result": result, "air": air_t, "spin": rad_to_deg(air_yaw),
		"flip": air_flip / TAU, "max_tilt": air_max_tilt}, true)
	info.merge(extra, true)
	_jump = {}
	jump_report.emit(info)


func _grab_from_input() -> Array:
	if not (in_grab_l or in_grab_r) or not controls:
		return ["", 0]
	if in_grab_l and in_grab_r:
		return ["Truck Driver", 0]
	var side := 1 if in_grab_r else -1
	var cross_gate := 0.5
	var tip_gate := 0.5
	var tail_gate := 0.5
	if physics_revision >= 3 and side == grab_side and grab_name != "":
		# Keep the cross and fore/aft components independent. A diagonal can
		# become a tip or a mute without first passing through safety.
		cross_gate = GRAB_KEEP if grab_name in ["Mute", "Japan", "Blunt"] else GRAB_ENTER
		tip_gate = GRAB_KEEP if grab_name in ["Tip", "Japan"] else GRAB_ENTER
		tail_gate = GRAB_KEEP if grab_name in ["Tail", "Blunt"] else GRAB_ENTER
	var cross := _lx * side < -cross_gate
	if _ly > tip_gate:
		return ["Japan" if cross else "Tip", side]
	if _ly < -tail_gate:
		return ["Blunt" if cross else "Tail", side]
	return ["Mute" if cross else "Safety", side]


## A release always ends the hold. Each grip must qualify continuously;
## re-grabs add actual held time, not another copy of the base award.
func _bank_grab() -> void:
	if grab_name == "":
		return
	if physics_revision >= 3:
		if grab_t < Tricks.GRAB_MIN_HOLD:
			return
		for grip in grabs:
			if grip[0] == grab_name:
				grip[1] += grab_t
				return
	elif grab_t <= 0.2:
		return  # Original recording cutoff; Tricks still requires a quarter second.
	grabs.append([grab_name, grab_t])


func _step_air(dt: float) -> void:
	_since_ground += dt
	_rail_exit_t = maxf(0.0, _rail_exit_t - dt)
	air_t += dt
	# Only the pose reads this (head spotting the landing), so a coarse
	# refresh is enough.
	_eta_t -= dt
	_land_eta -= dt
	if _eta_t <= 0.0:
		_eta_t = 0.1
		_land_eta = time_to_land()
	vel = _flight_velocity(vel, dt)

	var g: Array = _grab_from_input()
	if g[0] != grab_name or g[1] != grab_side:
		_bank_grab()
		grab_name = g[0]
		grab_side = g[1]
		grab_t = 0.0
	if grab_name != "":
		grab_t += dt
	var tk_target := _tk
	if grab_name != "":
		tk_target = maxf(tk_target, 0.6)
	tuck_s = move_toward(tuck_s, tk_target, dt * 6.0)
	# spotting: pushing the upper body against the spin opens the arms and
	# raises the spin inertia, so the rotation slows down (angular momentum
	# is conserved).
	var spot_t := 0.0
	if absf(_wy) > 0.5:
		spot_t = clampf(_rx * signf(_wy), 0.0, 1.0)
	if absf(_wx) > 0.5:
		spot_t = maxf(spot_t, -_ry * signf(_wx))
	spot = move_toward(spot, spot_t, dt * 6.0)
	var I := _flight_inertia()

	var tq := Vector3(_ry * AIR_TORQUE.x, -_rx * AIR_TORQUE.y, 0.0)
	var shifty := 0.0
	if absf(_lx) > 0.5 and absf(_rx) > 0.5 and signf(_lx) != signf(_rx):
		shifty = signf(_rx) * minf(absf(_lx), absf(_rx))
		tq.y = 0.0
	# Left-stick fore/aft adds a subtle body roll in the air (body English);
	# while grabbing, that stick axis selects tip/tail/japan instead.
	if grab_name == "":
		tq.z = _ly * ROLL_TORQUE
	shifty_amt = move_toward(shifty_amt, shifty, dt * 5.0)
	shifty_max = maxf(shifty_max, absf(shifty_amt))
	ang_mom += body_basis * tq * dt
	if float(ASSIST_K[assist]) > 0.0:
		_air_assist(dt, I)

	var wb := (body_basis.transposed() * ang_mom) / I
	_wy = wb.y
	_wx = wb.x
	var w := body_basis * wb
	var wl := w.length()
	if wl > 0.00001:
		body_basis = (Basis(w / wl, wl * dt) * body_basis).orthonormalized()
	air_yaw += w.y * dt
	air_flip += wb.x * dt
	air_max_tilt = maxf(air_max_tilt, rad_to_deg(body_basis.y.angle_to(Vector3.UP)))

	com += vel * dt
	crouch = lerpf(crouch, 0.35 + tuck_s * 0.95, 1.0 - exp(-10.0 * dt))
	pos = com - body_basis.y * _com_height()
	var head := com + body_basis.y * 0.85
	if head.y < terrain.height(head.x, head.z):
		crash_reason = "head hit snow"
		_close_jump("crash", {"reason": crash_reason})
		_crash()
		return
	var arrival := pos
	if _try_rail():
		if on_rail:
			_begin_rail_catch(arrival)
		return
	var h := terrain.height(pos.x, pos.z)
	if pos.y <= h:
		_land(h)


func _air_assist(dt: float, I: Vector3) -> void:
	var h := terrain.height(pos.x, pos.z)
	var hag := pos.y - h
	var n := terrain.normal(pos.x + vel.x * 0.25, pos.z + vel.z * 0.25)
	var closing := maxf(-vel.dot(n), 1.0)
	if hag / closing > 0.5:
		return
	var k: float = ASSIST_K[assist]
	var up := body_basis.y
	if up.angle_to(n) > deg_to_rad(65.0):
		return
	var w := body_basis * ((body_basis.transposed() * ang_mom) / I)
	var w_pr := w - up * w.dot(up)
	var tq := up.cross(n) * (k * 45.0) - w_pr * (k * 14.0)
	if absf(_rx) < 0.3:
		var vt := vel - n * vel.dot(n)
		var ski := body_basis.z - n * body_basis.z.dot(n)
		if vt.length() > 2.0 and ski.length() > 0.1:
			var target := vt.normalized() * (1.0 if ski.dot(vt) >= 0.0 else -1.0)
			var yerr := ski.normalized().signed_angle_to(target, n)
			if absf(yerr) < deg_to_rad(50.0):
				tq += n * (yerr * k * 9.0) - up * (w.dot(up) * k * 1.8)
	ang_mom += tq * dt


func _air_info() -> Dictionary:
	_bank_grab()
	grab_name = ""
	return {"kind": "air", "air": air_t, "spin": rad_to_deg(air_yaw), "flip": air_flip / TAU,
		"max_tilt": air_max_tilt, "grabs": grabs.duplicate(), "shifty": shifty_max > 0.6,
		"switch": takeoff_switch}


func _land(h: float) -> void:
	var n := terrain.normal(pos.x, pos.z)
	if vel.dot(n) > 0.0:
		# Extending the legs can touch snow while the body is still rising.
		pos.y = h
		return
	cancel_pop()
	var land_tuck := tuck_s
	var up := body_basis.y
	var tilt := rad_to_deg(up.angle_to(n))
	var vt := vel - n * vel.dot(n)
	var ski := body_basis.z - n * body_basis.z.dot(n)
	var yaw_err := 0.0
	var sw := false
	if vt.length() > 2.0 and ski.length() > 0.1:
		var a := rad_to_deg(ski.angle_to(vt))
		if a > 90.0:
			sw = true
			a = 180.0 - a
		yaw_err = a
	var impact := maxf(-vel.dot(n), 0.0)
	var tol_t: float = LAND_TILT[assist]
	var tol_y: float = LAND_YAW[assist]
	var held_grab := grab_name != ""
	if held_grab:
		tol_t *= 0.6
		tol_y *= 0.6
	var info := _air_info()
	# Landing switch makes the trick a switch trick even after a regular takeoff
	# (e.g. a 180 that touches down facing backward).
	info["switch"] = takeoff_switch or sw
	var rail_clean := true
	if not _pending_rail.is_empty():
		info["rail"] = _pending_rail
		rail_clean = bool(_pending_rail.get("clean_entry", true))
		_pending_rail = {}
	var landing := {"tilt": tilt, "tol_tilt": tol_t, "yaw_err": yaw_err, "tol_yaw": tol_y,
		"impact": impact, "held_grab": held_grab, "sketch": maxf(tilt / tol_t, yaw_err / tol_y)}
	if tilt > tol_t or yaw_err > tol_y or impact > 15.0:
		crash_reason = "landing tilt=%.0f/%.0f yaw=%.0f/%.0f impact=%.1f air=%.2f" % [tilt, tol_t, yaw_err, tol_y, impact, air_t]
		landing["reason"] = crash_reason
		_close_jump("crash", landing)
		_crash()
		return
	var sketch := maxf(tilt / tol_t, yaw_err / tol_y)
	var clean := sketch < CLEAN_MAX and rail_clean
	_close_jump("clean" if clean else "sketchy", landing)
	# Graded landings: clean keeps its speed; a sketchy one scrubs speed and
	# briefly takes control away while the rider fights to stay upright.
	var t_sk := clampf((sketch - CLEAN_MAX) / (1.0 - CLEAN_MAX), 0.0, 1.0)
	_stagger = 0.0 if clean else 0.28 + 0.32 * t_sk
	_stagger_duration = _stagger
	# A near miss: arms windmill and the body wobbles while it recovers.
	_sketch = clampf((sketch - 0.4) / 0.5, 0.0, 1.0)
	_sketch_t = 0.0
	_sketch_side = signf(up.dot(n.cross(body_basis.z))) if absf(up.dot(n.cross(body_basis.z))) > 0.01 else 1.0
	pos.y = h
	var loss := (1.0 - t_sk * 0.35) * (1.0 - clampf(impact / 40.0, 0.0, 0.2))
	vel = vt * loss
	if yaw_err > 4.0 and vt.length() > 3.0 and ski.length() > 0.1:
		# Skis catching an edge on a sideways landing bite off the sideways slide.
		var sk := ski.normalized()
		var lateral := vt - sk * vt.dot(sk)
		vel -= lateral * (clampf((yaw_err - 4.0) / 18.0, 0.0, 1.0) * 0.85 * loss)
	if ski.length() > 0.1:
		var sk := ski.normalized()
		if physics_revision >= 4:
			# _ground_basis projects a horizontal heading onto the snow.
			# Invert that projection so the first carve starts on the actual
			# landing edge, not a second projection farther across the hill.
			sk -= n * (sk.y / maxf(n.y, 0.001))
		yaw = atan2(sk.x, sk.z)
	riding_switch = sw
	state = St.GROUND
	_rail_exit_t = 0.0
	ground_n = n
	if not legacy_brake:
		brake_s = 0.0
	smooth_up = up
	edge = 0.0
	ang_mom = Vector3.ZERO
	compression = clampf(impact / 8.0, 0.2, 1.0)
	tuck_s = minf(tuck_s, 0.4)
	_landing_tuck = land_tuck if tuck_s < land_tuck else 0.0
	info["clean"] = clean
	info["land_tilt"] = tilt
	info["land_yaw"] = yaw_err
	info["pitch_sign"] = signf(body_basis.z.dot(n))
	info["impact"] = impact
	info["switch_land"] = sw
	var has_trick_report := air_t > 0.3 or info.has("rail")
	landed.emit(impact, clean, has_trick_report)
	# Absorbing the landing with tucked legs loads the pump for the exit.
	if land_tuck > 0.25:
		_pump = minf(_pump + impact * PUMP_LAND * clampf(land_tuck, 0.0, 1.0), PUMP_CAP)
		if _pump >= PUMP_MIN:
			_pump_armed = true
	if has_trick_report:
		if impact > 1.5:
			_puff(pos + n * 0.05, impact)
		trick_done.emit(info)


# ------------------------------------------------------------------ rails --

func has_box_transfer() -> bool:
	return physics_revision >= SKI_FLOW_REVISION and on_rail and rail_speed > 3.0 \
			and rails[rail_i].has("transfer_to")


func transfer_window() -> bool:
	return has_box_transfer() and rail_t >= TRANSFER_WINDOW_START and rail_t <= TRANSFER_WINDOW_END


func _try_rail() -> bool:
	for i in rails.size():
		var r: Dictionary = rails[i]
		var source := int(r.get("transfer_from", -1))
		if source >= 0 and physics_revision < SKI_FLOW_REVISION:
			continue
		var a: Vector3 = r.a
		var b: Vector3 = r.b
		var d := b - a
		var t := (pos - a).dot(d) / d.length_squared()
		if t < 0.0 or t > 1.0:
			continue
		var p := a + d * t
		var dir := d.normalized()
		var off := pos - p
		var lat := off - dir * off.dot(dir)
		lat.y = 0.0
		var vert := pos.y - p.y
		var v_up := vel.y - dir.y * vel.dot(dir)
		if r.kind == "box" and lat.length() < float(r.half_w) and vert < -0.18:
			crash_reason = "box side"
			_crash()
			return true
		# A rail is solid too: crossing it below the binding catches the legs.
		# Skip the moment after a slide, while the body drops off its side.
		if r.kind == "rail" and _rail_exit_t <= 0.0 and lat.length() < float(r.half_w) + 0.12 \
				and vert < -0.35 and vert > -1.3:
			crash_reason = "rail clip"
			_crash()
			return true
		# A small ollie or balance loss must clear the magnet before re-entry.
		if t <= 0.01 or t >= 0.97 or _rail_exit_t > 0.0:
			continue
		# A pop must clear the takeoff rail on the way up. The ordinary
		# approach magnet otherwise pulls even a fully loaded jump back down.
		var source_line := source >= 0 and int(_pending_rail.get("idx", -1)) == source
		var transfer := source_line and int(_pending_rail.get("transfer_target", -1)) == i
		var continued := source_line and bool(_pending_rail.get("transferred", false))
		var feature := source if transfer or continued else int(r.get("feature", i))
		var same := not _pending_rail.is_empty() and int(_pending_rail.idx) == feature
		if physics_revision >= 4 and same and v_up > 0.0:
			continue
		if OS.has_feature("debug") and lat.length() < 1.0 and debug_rails:
			print("rail%d t=%.2f lat=%.2f vert=%.2f vup=%.2f st=%d" % [i, t, lat.length(), vert, v_up, state])
		if lat.length() < float(r.half_w) + RAIL_MAGNET and vert > (-0.18 if r.kind == "box" else -0.35) and vert < 0.5 and v_up < 2.2:
			var up := body_basis.y if state == St.AIR else ground_n
			if up.angle_to(Vector3.UP) > deg_to_rad(50.0):
				crash_reason = "rail tilt"
				_crash()
				return true
			var fwd := body_basis.z if state == St.AIR else Vector3(sin(yaw), 0.0, cos(yaw))
			fwd.y = 0.0
			if fwd.length() > 0.1:
				yaw = atan2(fwd.x, fwd.z)
			var spin_on := air_yaw if state == St.AIR else 0.0
			# Entry angle: both the travel line and the skis should line up with
			# the rail (regular or switch). Skewed entries scrub speed and throw
			# the balance; a sideways hit catches an edge and bails.
			var rs := vel.dot(dir)
			if absf(rs) < 1.0:
				rs = 1.0
			var rdir := dir * signf(rs)
			var rflat := Vector3(rdir.x, 0.0, rdir.z).normalized()
			var vh := Vector3(vel.x, 0.0, vel.z)
			var vang := 0.0
			if vh.length() > 0.1:
				vang = acos(clampf(absf(vh.normalized().dot(rflat)), 0.0, 1.0))
			var rail_yaw := atan2(rflat.x, rflat.z)
			var dyaw := wrapf(yaw - rail_yaw, -PI, PI)
			var sang := acos(clampf(absf(cos(dyaw)), 0.0, 1.0))
			var entry_ang := maxf(vang, sang)
			if entry_ang > deg_to_rad(RAIL_MAX_ENTRY):
				crash_reason = "rail entry angle %.0f" % rad_to_deg(entry_ang)
				_crash()
				return true
			var skew := sang / (PI * 0.5)
			rs *= clampf(1.0 - 0.3 * skew, 0.7, 1.0)
			var entry_deg := rad_to_deg(entry_ang)
			if physics_revision >= 4:
				# A rail line is one trick, banked only after the exit lands.
				# Close the current grip, not the whole line, at each mount.
				if state == St.AIR:
					_bank_grab()
				else:
					grabs = []  # Ride-on: don't reuse a previous snow landing.
				riding_switch = absf(dyaw) > PI * 0.5
			if state == St.AIR:
				_close_jump("rail")
			cancel_pop()
			grab_name = ""
			spot = 0.0
			state = St.RAIL
			if _takeoff_age == 0.0:
				# Same-tick catches never showed an airborne pose to blend.
				_takeoff_overlap = 0.0
				_jump_pose_active = false
			rail_i = i
			rail_t = t
			rail_speed = rs
			_rail_dir = rdir
			var lat_dir := rdir.cross(Vector3.UP).normalized()
			var lat_v := vh.dot(lat_dir)
			rail_bal = clampf((pos - p).dot(lat_dir) * 0.8 + _rng.randf_range(-0.025, 0.025), -0.18, 0.18)
			rail_bal_v = clampf(lat_v * 0.075 - signf(wrapf(dyaw, -PI * 0.5, PI * 0.5)) * skew * 0.35, -0.85, 0.85)
			pos = p
			vel = dir * rail_speed
			ang_mom = Vector3.ZERO
			wind = 0.0
			var flat_dir := Vector3(_rail_dir.x, 0.0, _rail_dir.z).normalized()
			var rel := rad_to_deg(Vector3(sin(yaw), 0.0, cos(yaw)).signed_angle_to(flat_dir, Vector3.UP))
			if same:
				_pending_rail.rel2 = rel
				# Re-locking is not a switch-up unless the hop reversed stance.
				if physics_revision < 4 or (riding_switch != takeoff_switch and absf(spin_on) >= PI * 0.5):
					_pending_rail.switchups = int(_pending_rail.switchups) + 1
					_switchup_t = 0.0
					if physics_revision >= 4:
						rail_switchup.emit(int(_pending_rail.switchups))
			else:
				_pending_rail = {"idx": feature, "kind": r.kind, "rel": rel, "rel2": rel, "dist": 0.0,
					"switchups": 0, "spin_on": rad_to_deg(spin_on), "entry_deg": entry_deg,
					"clean_entry": entry_deg <= RAIL_GRADE_SKETCH}
			if transfer:
				# One linked box line, banked once on snow. Keep the entry,
				# real slide distance, and Jam slot from the source box.
				_pending_rail["transferred"] = true
			_pending_rail.erase("transfer_target")
			if physics_revision >= 4:
				# Index the ordered, unique grip list by the leg that earned it.
				if not same:
					_pending_rail.grabs_on = grabs.size()
				_pending_rail.grabs_before_exit = grabs.size()
				# Keep the worst entry through the line, including any re-lock.
				entry_deg = maxf(entry_deg, float(_pending_rail.get("entry_deg", 0.0)))
			if physics_revision >= 4 or not _pending_rail.has("entry_deg"):
				_pending_rail["entry_deg"] = entry_deg
				_pending_rail["clean_entry"] = entry_deg <= RAIL_GRADE_SKETCH
			_rail_switch_cd = 0.0
			_rail_brake_prev = _br > 0.35
			_rail_entry = clampf(entry_ang / deg_to_rad(45.0), 0.25, 1.2)
			var side_err := wrapf(dyaw, -PI * 0.5, PI * 0.5)
			_rail_entry_side = signf(side_err) if absf(side_err) > 0.05 else (signf(lat_v) if absf(lat_v) > 0.1 else 1.0)
			# Let the approach anticipation ease out on the rail through its
			# normal decay instead of snapping the reaching pose to zero.
			_rail_leave_t = 9.0
			return true
	return false


func _step_rail(dt: float) -> void:
	var r: Dictionary = rails[rail_i]
	var a: Vector3 = r.a
	var b: Vector3 = r.b
	var d := b - a
	var length := d.length()
	var dir := d / length
	var box: bool = r.kind == "box"
	var acc := -G * dir.y
	acc -= signf(rail_speed) * ((0.05 if box else 0.035) * G + 0.5 * RHO * CDA_STAND * rail_speed * rail_speed / MASS)
	rail_speed += acc * dt
	rail_t += rail_speed * dt / length
	var distance := absf(rail_speed) * dt
	if (rail_t > 1.0 and not r.has("next")) or (rail_t < 0.0 and not r.has("prev")):
		distance -= absf(rail_t - clampf(rail_t, 0.0, 1.0)) * length
	_pending_rail.dist = float(_pending_rail.dist) + distance
	pos = a + d * clampf(rail_t, 0.0, 1.0)
	vel = dir * rail_speed
	ground_n = Vector3.UP
	_since_ground = 0.0
	yaw = wrapf(yaw - _rx * 1.6 * dt, -PI, PI)
	tuck_s = move_toward(tuck_s, _tk, dt * 3.0)
	# Brake is unused for speed on rails: tapping it swaps stance (switch-up).
	_rail_switch_cd = maxf(0.0, _rail_switch_cd - dt)
	var brake_down := _br > 0.35
	if brake_down and not _rail_brake_prev and _rail_switch_cd <= 0.0:
		_rail_switchup()
	_rail_brake_prev = brake_down
	# balance: unstable, the lower-body stick leans you back over the rail
	var wobble := (sin(_t * 7.3) + 0.8 * sin(_t * 12.1 + 1.7) + 0.5 * sin(_t * 3.1)) * (0.7 if box else 1.4)
	wobble *= clampf(absf(rail_speed) / 7.0, 0.4, 1.6)
	rail_bal_v += (rail_bal * 5.5 + wobble + _lx * 7.5 - rail_bal_v * 1.8) * dt
	rail_bal += rail_bal_v * dt
	if absf(rail_bal) > RAIL_BALANCE_LIMIT:
		var side := _rail_dir.cross(Vector3.UP).normalized() * signf(rail_bal)
		vel += side * 2.5
		var bal := rail_bal
		_leave_rail(false)
		body_basis = Basis(_rail_dir, bal * 0.8) * body_basis
		return
	if rail_t >= 1.0 or rail_t <= 0.0:
		var next := int(r.get("next" if rail_t >= 1.0 else "prev", -1))
		if next < 0:
			_leave_rail(false)
			return
		# Carry overshoot, balance and scoring through the joint continuously.
		var over := (rail_t - clampf(rail_t, 0.0, 1.0)) * length
		rail_i = next
		var segment: Dictionary = rails[next]
		var span: Vector3 = segment.b - segment.a
		rail_t = (0.0 if rail_t >= 1.0 else 1.0) + over / span.length()
		pos = segment.a + span * rail_t
		vel = span.normalized() * rail_speed
		_rail_dir = vel.normalized()


## Deliberate rail switch-up: twist 180 degrees to face the other way on the
## rail, count the move and fire the visual flourish + feedback signal.
func _rail_switchup() -> void:
	# Stance and scoring switch immediately. Cancel that half turn on the
	# rendered rig, then ease through it in the direction of the twist stick.
	# An early dismount/re-tap can interrupt the previous pivot.
	var remaining := _turn_remaining()
	if not is_zero_approx(remaining):
		_turn_offset = remaining - signf(remaining) * PI
	elif absf(_rx) > 0.05:
		_turn_offset = PI * signf(_rx)
	else:
		_turn_offset = PI if riding_switch else -PI
	_turn_time = 0.0
	yaw = wrapf(yaw + PI, -PI, PI)
	riding_switch = not riding_switch
	_rail_switch_cd = RAIL_SWITCHUP_CD
	_switchup_t = 0.0
	if not _pending_rail.is_empty():
		_pending_rail["switchups"] = int(_pending_rail.get("switchups", 0)) + 1
		var flat := Vector3(_rail_dir.x, 0.0, _rail_dir.z)
		if flat.length() > 0.001:
			flat = flat.normalized()
			_pending_rail["rel2"] = rad_to_deg(Vector3(sin(yaw), 0.0, cos(yaw)).signed_angle_to(flat, Vector3.UP))
		rail_switchup.emit(int(_pending_rail["switchups"]))
	else:
		rail_switchup.emit(0)


func _rail_basis() -> Basis:
	var hdir := Vector3(sin(yaw), 0.0, cos(yaw))
	var left := Vector3.UP.cross(hdir).normalized()
	return Basis(_rail_dir, rail_bal) * Basis(left, Vector3.UP, hdir)


func _leave_rail(popped: bool, charge := 0.0) -> void:
	var pop_c := _crash_pop_power
	_rail_exit_t = 0.16 if popped else 0.28
	if popped:
		_jump_pose_active = false
		_extend_t = 0.0
		_extend_amt = 0.45 + 0.4 * charge
		_crash_extend_amt = 0.45 + 0.4 * _crash_pop_power
	_crash_pop_power = 0.0
	cancel_pop()
	_neutral_L = Vector3.ZERO
	state = St.AIR
	body_basis = _rail_basis()
	crouch = maxf(crouch, 0.3)
	com = pos + body_basis.y * _com_height()
	var I := _inertia(tuck_s)
	var spin_amt := clampf(_spin_fire if _coil_fired else wind, -1.0, 1.0)
	var twist := 0.0 if _coil_fired else wind
	# turn the skis back in line with travel on the way out (the natural exit move);
	# a popped exit with a released wind-up spins out instead
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
	var travel := Vector3(_rail_dir.x, 0.0, _rail_dir.z).normalized()
	var a_fwd := fwd.signed_angle_to(travel, Vector3.UP)
	var a_sw := fwd.signed_angle_to(-travel, Vector3.UP)
	var out := a_fwd if absf(a_fwd) <= absf(a_sw) else a_sw
	var yaw_w := out / 0.4
	if popped and absf(spin_amt) > 0.05:
		yaw_w = -spin_amt * SPIN_OPEN * 0.8
		if absf(twist) > 0.001:
			body_basis = Basis(body_basis.y, -twist * HOLD_TWIST) * body_basis
	_rail_entry = 0.0
	_rail_leave_t = 0.0
	_rail_leave_side = signf(yaw_w) if absf(yaw_w) > 0.05 else 1.0
	_rail_brake_prev = false
	_rail_switch_cd = 0.0
	var w_body := Vector3(_ry * FLIP_OPEN * 0.6, yaw_w, 0.0)
	ang_mom = body_basis * (I * w_body)
	_takeoff_pop = pop_c if popped else -1.0
	_open_jump("rail", wind)
	_wx = w_body.x
	_wy = w_body.y
	air_t = 0.0
	air_yaw = 0.0
	air_flip = 0.0
	air_max_tilt = 0.0
	if physics_revision < 4:
		grabs = []
	grab_name = ""
	shifty_max = 0.0
	takeoff_switch = physics_revision >= 4 and absf(a_sw) < absf(a_fwd)
	_since_ground = 0.0
	wind = 0.0
	_spin_fire = 0.0
	_coil_fired = false
	_coil_fire_z = NAN


# ---------------------------------------------------------------- crashes --

func _crash() -> void:
	if state == St.RAGDOLL:
		return
	_close_jump("crash", {"reason": crash_reason})
	_pending_rail = {}
	var w := Vector3.ZERO
	if state == St.AIR:
		w = body_basis * ((body_basis.transposed() * ang_mom) / _flight_inertia())
	elif state == St.GROUND:
		w = Vector3.UP * _ground_yaw_rate
	# Seed the ragdoll from this contact, even between rendered frames.
	cancel_pop()
	_pump = 0.0
	_pump_armed = false
	_stagger = 0.0
	# Seed physics from the contact stance, not a cosmetic pivot or brace.
	_turn_time = SWITCH_TURN_TIME
	_brace = 0.0
	update_visual(1.0, 1.0 / 60.0, true)
	_rag_init(w, vel.length())
	state = St.RAGDOLL
	spray.emitting = false
	burst.global_position = pos + Vector3.UP * 0.4
	burst.restart()
	burst.emitting = true
	crashed.emit()


func _fence() -> void:
	if not fences_on:
		return
	if pos.z < -60.0 or pos.z > Terrain.COURSE_LEN + 160.0:
		return
	var c := terrain.center_x(pos.z)
	var hw := terrain.half_width(pos.z)
	var d := pos.x - c
	var lim := hw + 1.3
	if absf(d) <= lim:
		return
	var side := signf(d)
	pos.x = c + side * lim
	var wall_n := Vector3(1.0, 0.0, -terrain.center_slope(pos.z)).normalized() * -side
	var vin := vel.dot(wall_n)
	if vin < 0.0:
		vel -= wall_n * vin * 1.35
		vel *= 0.93
		fence_hit.emit(-vin)
		if -vin > 10.0:
			crash_reason = "fence"
			_crash()
			return
		if state == St.GROUND:
			var vf := Vector3(vel.x, 0.0, vel.z)
			if vf.length() > 1.0:
				yaw = atan2(vf.x, vf.z) + (PI if riding_switch else 0.0)
	if state == St.GROUND:
		pos.y = terrain.height(pos.x, pos.z)
	elif state == St.AIR:
		com = pos + body_basis.y * _com_height()


func respawn(p: Vector3, new_yaw: float, spd: float, switch := false) -> void:
	state = St.GROUND
	_rng.seed = 2718
	_t = 0.0
	_idle_t = 0.0
	side_force = 0.0
	lat_acc = 0.0
	skid = 0.0
	twist = 0.0
	crouch = 0.28
	_ground_yaw_rate = 0.0
	_rail_exit_t = 0.0
	_rail_switch_cd = 0.0
	_rail_brake_prev = false
	_air_weight = 0.0
	_grab_weight = 0.0
	_grab_handoff = false
	_pose_grab = ""
	_coil_w = 0.0
	_land_w = 0.0
	_land_peak = 0.0
	_land_last = 0.0
	_rail_absorb = 0.0
	_ext_pose = 0.0
	_takeoff_age = TAKEOFF_HANDOFF
	_takeoff_overlap = 0.0
	_takeoff_wind = 0.0
	_takeoff_load = 0.0
	_takeoff_basis_error = Quaternion.IDENTITY
	_previous_takeoff_rotation = Quaternion.IDENTITY
	_jump_pose_active = false
	_jump_pose_age = 0.0
	_jump_pose_peak = 0.0
	_jump_pose_end = 0.0
	_jump_pose_from = 0.0
	_jump_pose_strength = 0.0
	_cheer_pose_t = -1.0
	_cheer_fade = 1.0
	_elbow_dir_l = Vector3(0.75, -0.43, 0.47).normalized()
	_elbow_dir_r = Vector3(-0.75, -0.43, 0.47).normalized()
	_extend = 0.0
	_extend_t = 9.0
	_sf_lp = Vector3(0.0, G, 0.0)
	_sway = Vector3.ZERO
	_sway_v = Vector3.ZERO
	_susp = 0.0
	_susp_v = 0.0
	_ski_prev_valid = false
	_counter = 0.0
	_plant_t = 1.0
	_plant_swing = 0.0
	_plant_reach = Vector3.ZERO
	_plant_fixed = false
	_edge_sign = 0.0
	_push_w = 0.0
	_push_ph = 0.0
	_still = 1.0 if spd < 0.3 else 0.0
	_sketch = 0.0
	_sketch_t = 9.0
	_jump = {}
	_takeoff_pop = -1.0
	_wind_peak = 0.0
	_spin_fire = 0.0
	_coil_fired = false
	_coil_fire_z = NAN
	_pump = 0.0
	_pump_armed = false
	_stagger = 0.0
	_stagger_duration = 0.0
	_cheer_t = -1.0
	_tweak = 0.0
	_lead = 0.0
	_wrap = 0.0
	_head_yaw = 0.0
	_shift = 0.0
	_load = 0.0
	_rail_w = 0.0
	_rail_antic = 0.0
	_rail_antic_side = 1.0
	_rail_entry = 0.0
	_rail_entry_side = 1.0
	_switchup_t = 9.0
	_turn_time = SWITCH_TURN_TIME
	_brace = 0.0
	_landing_tuck = 0.0
	_catch_left = 0.0
	_catch_weight = 0.0
	_catch_previous = 0.0
	_rail_leave_t = 9.0
	_rail_leave_amp = 0.0
	_rail_leave_side = 1.0
	_crash_pop_power = 0.0
	spot = 0.0
	_wake.clear()
	spray.emitting = false
	spray.position = Vector3(0, 0.05, -0.35)
	ski_free = [false, false]
	pos = p
	yaw = wrapf(new_yaw + (PI if switch else 0.0), -PI, PI)
	ground_n = terrain.normal(p.x, p.z)
	body_basis = _ground_basis()
	air_t = 0.0
	air_yaw = 0.0
	air_flip = 0.0
	air_max_tilt = 0.0
	_wx = 0.0
	_wy = 0.0
	grab_side = 0
	grab_t = 0.0
	grabs.clear()
	rail_i = -1
	rail_bal = 0.0
	rail_bal_v = 0.0
	var hdir := Vector3(sin(new_yaw), 0.0, cos(new_yaw))
	vel = (hdir - ground_n * hdir.dot(ground_n)).normalized() * spd
	_pv = vel
	riding_switch = switch
	speed = spd
	edge = 0.0
	lean = 0.0
	ang_mom = Vector3.ZERO
	compression = 0.0
	smooth_up = ground_n
	auto_brake = false
	tuck_s = 0.0
	brake_s = 0.0
	butter = 0.0
	butter_t = 0.0
	butter_yaw = 0.0
	butter_dist = 0.0
	wind = 0.0
	_pending_rail = {}
	cancel_pop()
	grab_name = ""
	shifty_amt = 0.0
	_previous_transform = _pose_transform()
	_previous_focus = focus()
	render_focus = _previous_focus


## World position the camera should follow.
func focus() -> Vector3:
	match state:
		St.AIR:
			return com
		St.RAGDOLL:
			return pos + Vector3.UP * 0.3
	return pos + Vector3.UP * 0.9


func ski_contacts() -> Array:
	return [ski_l.global_position, ski_r.global_position]


# ================================================================ ragdoll ==
# Position-based ragdoll. Mass-weighted bone links with fixed lengths, joint
# limits (knee/elbow hinges, hip/neck/spine ranges, limb self-collision),
# Coulomb friction against the snow (skis glide lengthwise, grip sideways),
# a little restitution, muscle tone that damps flailing without killing the
# tumble, poles hanging from their straps, bindings that release on big
# crashes, and sleep once the body has come to rest.

signal rag_impact(at: Vector3, strength: float)

enum { R_HEAD, R_CHEST, R_PELVIS, R_SH_L, R_SH_R, R_EL_L, R_EL_R, R_HAND_L, R_HAND_R,
	R_HIP_L, R_HIP_R, R_KNEE_L, R_KNEE_R, R_ANK_L, R_ANK_R, R_TIP_L, R_TIP_R,
	R_TAIL_L, R_TAIL_R, R_POLE_L, R_POLE_R, R_COUNT }

const RAG_DT := 1.0 / 120.0
const RAG_ITERS := 8
const RAG_KEYS := ["head", "chest", "pelvis", "sh_l", "sh_r", "el_l", "el_r", "hand_l", "hand_r",
	"hip_l", "hip_r", "knee_l", "knee_r", "ankle_l", "ankle_r"]
const RAG_MASS := [5.0, 18.0, 14.0, 3.0, 3.0, 2.0, 2.0, 0.8, 0.8, 6.0, 6.0, 4.5, 4.5, 3.5, 3.5,
	1.0, 1.0, 1.0, 1.0, 0.25, 0.25]
const RAG_RADIUS := [0.13, 0.17, 0.15, 0.08, 0.08, 0.06, 0.06, 0.055, 0.055, 0.1, 0.1, 0.075, 0.075,
	0.08, 0.08, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02]
const RAG_MU := [0.4, 0.26, 0.26, 0.3, 0.3, 0.35, 0.35, 0.45, 0.45, 0.26, 0.26, 0.32, 0.32, 0.35, 0.35,
	0.0, 0.0, 0.0, 0.0, 0.6, 0.6]
# neutral skeleton (body space) used for the rigid torso rest lengths
const RAG_NEUTRAL := {
	R_HEAD: Vector3(0.0, 1.70, 0.03), R_CHEST: Vector3(0.0, 1.48, 0.0), R_PELVIS: Vector3(0.0, 0.98, 0.0),
	R_SH_L: Vector3(0.2, 1.43, 0.0), R_SH_R: Vector3(-0.2, 1.43, 0.0),
	R_HIP_L: Vector3(0.1, 0.95, 0.0), R_HIP_R: Vector3(-0.1, 0.95, 0.0),
}
const SKI_FRONT := 0.8
const SKI_BACK := 0.75
# Snow contact between the particles: [i, j, radius, friction (-1 = ski), samples]
const RAG_SEGMENTS := [
	[R_TIP_L, R_TAIL_L, 0.02, -1.0, [0.2, 0.4, 0.6, 0.8]],
	[R_TIP_R, R_TAIL_R, 0.02, -1.0, [0.2, 0.4, 0.6, 0.8]],
	[R_HAND_L, R_POLE_L, 0.02, 0.5, [0.4, 0.75]],
	[R_HAND_R, R_POLE_R, 0.02, 0.5, [0.4, 0.75]],
	[R_KNEE_L, R_ANK_L, 0.07, 0.32, [0.5]],
	[R_KNEE_R, R_ANK_R, 0.07, 0.32, [0.5]],
	[R_HIP_L, R_KNEE_L, 0.085, 0.28, [0.5]],
	[R_HIP_R, R_KNEE_R, 0.085, 0.28, [0.5]],
	[R_SH_L, R_EL_L, 0.06, 0.3, [0.5]],
	[R_SH_R, R_EL_R, 0.06, 0.3, [0.5]],
	[R_EL_L, R_HAND_L, 0.05, 0.35, [0.5]],
	[R_EL_R, R_HAND_R, 0.05, 0.35, [0.5]],
	[R_CHEST, R_PELVIS, 0.16, 0.26, [0.5]],
]

var rag_p := PackedVector3Array()
var rag_prev := PackedVector3Array()
var rag_last := PackedVector3Array()
var rag_w := PackedFloat32Array()
var rag_links: Array = []      # [i, j, rest, stiffness, tag]  tag 1/2 = left/right binding
var rag_ranges: Array = []     # [i, j, min, max]
var rag_t := 0.0
var rag_acc := 0.0
var rag_still_t := 0.0
var rag_asleep := false
var rag_worst_link := ""
var ski_free := [false, false]
var _ski_up := [Vector3.UP, Vector3.UP]
var _impact_cd := PackedFloat32Array()
var _slide_pt := Vector3.ZERO
var _slide_v := 0.0
var _puffs: Array[GPUParticles3D] = []
var _puff_i := 0


## True once the body has settled (or tumbled long enough) to respawn.
## A slow slide may end the crash after 4 s; a fast one plays out up to 8 s.
func rag_finished() -> bool:
	if state != St.RAGDOLL:
		return false
	return rag_t > 1.3 and (rag_asleep or rag_still_t > 0.35 or (rag_t > 4.0 and speed < 2.5) or rag_t > 8.0)


## Diagnostics: worst bone-length error (m) and worst knee hyperextension (m).
func rag_debug() -> Vector2:
	var worst := 0.0
	for l in rag_links:
		if float(l[3]) >= 1.0:
			var e := absf(rag_p[l[0]].distance_to(rag_p[l[1]]) - float(l[2]))
			if e > worst:
				worst = e
				rag_worst_link = "%d-%d t=%.2f" % [l[0], l[1], rag_t]
	var f := _rag_facing()
	var hyper := 0.0
	for s in 2:
		var hip := rag_p[R_HIP_L + s]
		var axis := (rag_p[R_ANK_L + s] - hip).normalized()
		var off := (rag_p[R_KNEE_L + s] - hip) - axis * (rag_p[R_KNEE_L + s] - hip).dot(axis)
		hyper = maxf(hyper, -off.dot(f))
	return Vector2(worst, hyper)


func _rag_link(i: int, j: int, rest: float, stiff := 1.0, tag := 0) -> void:
	rag_links.append([i, j, rest, stiff, tag])


func _rag_init(w: Vector3, severity: float) -> void:
	var xf := body.global_transform
	rag_p.resize(R_COUNT)
	rag_prev.resize(R_COUNT)
	rag_last.resize(R_COUNT)
	rag_w.resize(R_COUNT)
	_impact_cd.resize(R_COUNT)
	for k in RAG_KEYS.size():
		rag_p[k] = xf * (joints.get(RAG_KEYS[k], Vector3(0, 0.5, 0)) as Vector3)
	for pair in [[R_TIP_L, "tip_l"], [R_TIP_R, "tip_r"], [R_TAIL_L, "tail_l"], [R_TAIL_R, "tail_r"],
			[R_POLE_L, "pole_l"], [R_POLE_R, "pole_r"]]:
		rag_p[pair[0]] = xf * (joints.get(pair[1], Vector3.ZERO) as Vector3)

	var center := Vector3.ZERO
	var mass := 0.0
	for k in R_COUNT:
		rag_w[k] = 1.0 / float(RAG_MASS[k])
		center += rag_p[k] * float(RAG_MASS[k])
		mass += float(RAG_MASS[k])
		_impact_cd[k] = 0.0
	center /= mass
	var facing := (rag_p[R_SH_L] - rag_p[R_SH_R]).cross(rag_p[R_CHEST] - rag_p[R_PELVIS]).normalized()
	for k in R_COUNT:
		var p := rag_p[k]
		var v := vel + w.cross(p - center)
		# a startled reaction: arms fling out, head snaps back a little
		if k == R_HAND_L or k == R_HAND_R or k == R_EL_L or k == R_EL_R:
			v += (p - rag_p[R_CHEST]).normalized() * _rng.randf_range(1.5, 2.8) + Vector3.UP * 1.2
		elif k == R_HEAD:
			v -= facing * 0.8
		rag_prev[k] = p - v * RAG_DT
		rag_last[k] = p

	rag_links.clear()
	rag_ranges.clear()
	# Upper body (chest, shoulders, head) and pelvis (hips) are each rigid; the
	# spine joins them with a fixed length and bends/twists within limits.
	var rigid := [[R_CHEST, R_PELVIS], [R_CHEST, R_SH_L], [R_CHEST, R_SH_R], [R_SH_L, R_SH_R],
		[R_PELVIS, R_HIP_L], [R_PELVIS, R_HIP_R], [R_HIP_L, R_HIP_R],
		[R_HEAD, R_CHEST], [R_HEAD, R_SH_L], [R_HEAD, R_SH_R]]
	for pr in rigid:
		_rag_link(pr[0], pr[1], _neutral_d(pr[0], pr[1]), 0.85 if pr[0] == R_HEAD else 1.0)
	# limbs: true bone lengths
	_rag_link(R_HIP_L, R_KNEE_L, THIGH)
	_rag_link(R_HIP_R, R_KNEE_R, THIGH)
	_rag_link(R_KNEE_L, R_ANK_L, SHIN)
	_rag_link(R_KNEE_R, R_ANK_R, SHIN)
	_rag_link(R_SH_L, R_EL_L, UPPER_ARM)
	_rag_link(R_SH_R, R_EL_R, UPPER_ARM)
	_rag_link(R_EL_L, R_HAND_L, FOREARM)
	_rag_link(R_EL_R, R_HAND_R, FOREARM)
	# skis: rigid rods held by the boot (ankle) and, through the stiff boot, the knee
	for s in 2:
		var tip := R_TIP_L + s
		var tail := R_TAIL_L + s
		var ank := R_ANK_L + s
		var knee := R_KNEE_L + s
		_rag_link(tip, tail, SKI_FRONT + SKI_BACK)
		_rag_link(ank, tip, rag_p[ank].distance_to(rag_p[tip]), 1.0, s + 1)
		_rag_link(ank, tail, rag_p[ank].distance_to(rag_p[tail]), 1.0, s + 1)
		_rag_link(knee, tip, rag_p[knee].distance_to(rag_p[tip]), 0.35, s + 1)
		_rag_link(knee, tail, rag_p[knee].distance_to(rag_p[tail]), 0.35, s + 1)
	# poles hang from the wrist straps
	_rag_link(R_HAND_L, R_POLE_L, POLE_LEN - 0.06)
	_rag_link(R_HAND_R, R_POLE_R, POLE_LEN - 0.06)

	# joint ranges and limb self-collision
	var head_pelvis := (RAG_NEUTRAL[R_HEAD] as Vector3).distance_to(RAG_NEUTRAL[R_PELVIS])
	rag_ranges = [
		[R_HEAD, R_PELVIS, head_pelvis * 0.86, head_pelvis * 1.01],
		# spine: side-bend and twist limits
		[R_CHEST, R_HIP_L, _neutral_d(R_CHEST, R_HIP_L) * 0.92, _neutral_d(R_CHEST, R_HIP_L) * 1.06],
		[R_CHEST, R_HIP_R, _neutral_d(R_CHEST, R_HIP_R) * 0.92, _neutral_d(R_CHEST, R_HIP_R) * 1.06],
		[R_SH_L, R_HIP_L, _neutral_d(R_SH_L, R_HIP_L) * 0.84, _neutral_d(R_SH_L, R_HIP_L) * 1.08],
		[R_SH_R, R_HIP_R, _neutral_d(R_SH_R, R_HIP_R) * 0.84, _neutral_d(R_SH_R, R_HIP_R) * 1.08],
		[R_SH_L, R_HIP_R, _neutral_d(R_SH_L, R_HIP_R) * 0.88, _neutral_d(R_SH_L, R_HIP_R) * 1.1],
		[R_SH_R, R_HIP_L, _neutral_d(R_SH_R, R_HIP_L) * 0.88, _neutral_d(R_SH_R, R_HIP_L) * 1.1],
		[R_HIP_L, R_ANK_L, 0.3, THIGH + SHIN], [R_HIP_R, R_ANK_R, 0.3, THIGH + SHIN],
		[R_SH_L, R_HAND_L, 0.17, 9.0], [R_SH_R, R_HAND_R, 0.17, 9.0],
		[R_KNEE_L, R_KNEE_R, 0.17, 0.95], [R_ANK_L, R_ANK_R, 0.17, 1.3],
		[R_KNEE_L, R_CHEST, 0.36, 9.0], [R_KNEE_R, R_CHEST, 0.36, 9.0],
		[R_ANK_L, R_CHEST, 0.46, 9.0], [R_ANK_R, R_CHEST, 0.46, 9.0],
		[R_HAND_L, R_CHEST, 0.18, 9.0], [R_HAND_R, R_CHEST, 0.18, 9.0],
		[R_HAND_L, R_PELVIS, 0.16, 9.0], [R_HAND_R, R_PELVIS, 0.16, 9.0],
		[R_EL_L, R_CHEST, 0.17, 9.0], [R_EL_R, R_CHEST, 0.17, 9.0],
		[R_HEAD, R_KNEE_L, 0.26, 9.0], [R_HEAD, R_KNEE_R, 0.26, 9.0],
		[R_HEAD, R_HAND_L, 0.14, 9.0], [R_HEAD, R_HAND_R, 0.14, 9.0],
		[R_HAND_L, R_HAND_R, 0.1, 9.0],
	]

	# bindings release on big crashes ("yard sale")
	ski_free = [false, false]
	var chance := clampf((severity - 9.0) / 10.0, 0.0, 0.85)
	for s in 2:
		if _rng.randf() < chance:
			_release_ski(s)
	_ski_up = [ski_l.global_transform.basis.y, ski_r.global_transform.basis.y]
	# Start clear of the snow without gaining speed: lift the whole body by its
	# deepest penetration (keeps its shape), and slide pole tips up their poles.
	var lift := 0.0
	for k in R_COUNT:
		if k == R_POLE_L or k == R_POLE_R:
			continue
		var h := terrain.height(rag_p[k].x, rag_p[k].z) + float(RAG_RADIUS[k])
		lift = maxf(lift, h - rag_p[k].y)
	for k in R_COUNT:
		rag_p[k].y += lift
		rag_prev[k].y += lift
	for s in 2:
		var hand := rag_p[R_HAND_L + s]
		var tip := rag_p[R_POLE_L + s]
		for i in 12:
			if tip.y >= terrain.height(tip.x, tip.z) + 0.03:
				break
			var d := tip - hand
			tip = hand + Vector3(d.x, maxf(d.y, 0.0) + 0.1 * (i + 1), d.z).normalized() * d.length()
		rag_prev[R_POLE_L + s] += tip - rag_p[R_POLE_L + s]
		rag_p[R_POLE_L + s] = tip
	for k in R_COUNT:
		rag_last[k] = rag_p[k]
	rag_t = 0.0
	rag_acc = 0.0
	rag_still_t = 0.0
	rag_asleep = false


func _neutral_d(i: int, j: int) -> float:
	return (RAG_NEUTRAL[i] as Vector3).distance_to(RAG_NEUTRAL[j])


func _release_ski(s: int) -> void:
	if ski_free[s]:
		return
	ski_free[s] = true
	var keep: Array = []
	for l in rag_links:
		if int(l[4]) != s + 1:
			keep.append(l)
	rag_links = keep
	# the ski kicks away from the boot with a little spin
	var tip := R_TIP_L + s
	var tail := R_TAIL_L + s
	var kick := Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(0.8, 2.0), _rng.randf_range(-1.0, 1.0))
	rag_prev[tip] -= (kick + Vector3(_rng.randf_range(-2, 2), 0, _rng.randf_range(-2, 2))) * RAG_DT
	rag_prev[tail] -= kick * RAG_DT


func _rag_facing() -> Vector3:
	var side := rag_p[R_SH_L] - rag_p[R_SH_R]
	var up := rag_p[R_CHEST] - rag_p[R_PELVIS]
	var f := side.cross(up)
	return f.normalized() if f.length() > 0.0001 else Vector3.FORWARD


func _solve(i: int, j: int, target: float, stiff: float) -> void:
	var d := rag_p[j] - rag_p[i]
	var dl := d.length()
	if dl < 0.00001:
		return
	var wi := rag_w[i]
	var wj := rag_w[j]
	var c := (dl - target) / (dl * (wi + wj)) * stiff
	rag_p[i] += d * (c * wi)
	rag_p[j] -= d * (c * wj)


func _hinges() -> void:
	var f := _rag_facing()
	for s in 2:
		# knees only bend forward
		var hip := rag_p[R_HIP_L + s]
		var ank := rag_p[R_ANK_L + s]
		var knee := rag_p[R_KNEE_L + s]
		var axis := (ank - hip).normalized()
		var off := (knee - hip) - axis * (knee - hip).dot(axis)
		var fwd := off.dot(f)
		if fwd < 0.0:
			rag_p[R_KNEE_L + s] = knee - f * fwd
		# the thigh cannot swing far behind the body
		var back := (rag_p[R_KNEE_L + s] - hip).dot(f)
		if back < -0.16:
			rag_p[R_KNEE_L + s] += f * (-0.16 - back)
		# elbows only bend one way (they point back, never hyperextend forward)
		var sh := rag_p[R_SH_L + s]
		var hand := rag_p[R_HAND_L + s]
		var el := rag_p[R_EL_L + s]
		var ax2 := (hand - sh).normalized()
		var off2 := (el - sh) - ax2 * (el - sh).dot(ax2)
		var ef := off2.dot(f)
		if ef > 0.03:
			rag_p[R_EL_L + s] = el - f * (ef - 0.03)
	# neck: the head stays roughly over the shoulders
	var neck := rag_p[R_HEAD] - rag_p[R_CHEST]
	var nf := neck.dot(f)
	if nf < -0.08:
		rag_p[R_HEAD] += f * (-0.08 - nf)
	elif nf > 0.2:
		rag_p[R_HEAD] -= f * (nf - 0.2)


## Damp motion that is not rigid-body motion (muscle tone). The tumble's
## linear and angular momentum survive; flailing and jitter do not.
func _muscle_tone(k: float) -> void:
	var mass := 0.0
	var c := Vector3.ZERO
	var vc := Vector3.ZERO
	for i in R_COUNT:
		var mi := 1.0 / rag_w[i]
		c += rag_p[i] * mi
		vc += (rag_p[i] - rag_prev[i]) * mi
		mass += mi
	c /= mass
	vc /= mass
	var L := Vector3.ZERO
	var ixx := 0.0
	var iyy := 0.0
	var izz := 0.0
	var ixy := 0.0
	var ixz := 0.0
	var iyz := 0.0
	for i in R_COUNT:
		var mi := 1.0 / rag_w[i]
		var r := rag_p[i] - c
		L += r.cross(rag_p[i] - rag_prev[i] - vc) * mi
		ixx += mi * (r.y * r.y + r.z * r.z)
		iyy += mi * (r.x * r.x + r.z * r.z)
		izz += mi * (r.x * r.x + r.y * r.y)
		ixy -= mi * r.x * r.y
		ixz -= mi * r.x * r.z
		iyz -= mi * r.y * r.z
	var I := Basis(Vector3(ixx, ixy, ixz), Vector3(ixy, iyy, iyz), Vector3(ixz, iyz, izz))
	if absf(I.determinant()) < 0.000001:
		return
	var om := I.inverse() * L
	for i in R_COUNT:
		var r := rag_p[i] - c
		var v := rag_p[i] - rag_prev[i]
		var v_rigid := vc + om.cross(r)
		var v_new := v_rigid + (v - v_rigid) * (1.0 - k)
		rag_prev[i] = rag_p[i] - v_new * 0.9995


func _fric(v: Vector3, amount: float) -> Vector3:
	var l := v.length()
	if l <= amount:
		return Vector3.ZERO
	return v * (1.0 - amount / l)


func _rag_collide() -> void:
	_slide_v = 0.0
	for k in R_COUNT:
		var p := rag_p[k]
		var r: float = RAG_RADIUS[k]
		var h := terrain.height(p.x, p.z)
		if p.y - h > r + 0.05:
			continue
		var e := 0.25
		var n := Vector3(h - terrain.height(p.x + e, p.z), e, h - terrain.height(p.x, p.z + e)).normalized()
		var dist := (p.y - h) * n.y
		if dist >= r:
			continue
		var pen := r - dist
		var v_in := p - rag_prev[k]
		var vn := v_in.dot(n)
		var vt := v_in - n * vn
		var budget := maxf(pen, -vn)
		if k >= R_TIP_L and k <= R_TAIL_R:
			# skis glide along their length and bite sideways
			var s := (k - R_TIP_L) % 2
			var axis := rag_p[R_TIP_L + s] - rag_p[R_TAIL_L + s]
			axis = (axis - n * axis.dot(n)).normalized()
			var along := axis * vt.dot(axis)
			vt = _fric(along, 0.06 * budget) + _fric(vt - along, 0.9 * budget)
		else:
			vt = _fric(vt, float(RAG_MU[k]) * budget)
		var speed_in := -vn / RAG_DT
		var vn_out := vn
		if vn < 0.0:
			vn_out = -vn * 0.15 if speed_in > 1.5 else 0.0
		p += n * pen
		rag_p[k] = p
		rag_prev[k] = p - (vt + n * vn_out)
		if speed_in > 3.0 and float(RAG_MASS[k]) >= 3.0 and _impact_cd[k] <= 0.0 and rag_t > 0.04:
			_impact_cd[k] = 0.3
			rag_impact.emit(p, speed_in)
			_puff(p, speed_in)
		var slide := vt.length() / RAG_DT
		if k <= R_KNEE_R and slide > _slide_v:
			_slide_v = slide
			_slide_pt = p
	for seg in RAG_SEGMENTS:
		for at: float in seg[4]:
			_rag_segment_contact(seg[0], seg[1], at, seg[2], seg[3])
	# keep the body inside the course nets
	if fences_on:
		for k in R_COUNT:
			var p := rag_p[k]
			if p.z < -60.0 or p.z > Terrain.COURSE_LEN + 160.0:
				continue
			var c := terrain.center_x(p.z)
			var lim := terrain.half_width(p.z) + 1.9
			if absf(p.x - c) > lim:
				p.x = c + signf(p.x - c) * lim
				var pv := rag_prev[k]
				pv.x = p.x
				pv.z = p.z - (p.z - pv.z) * 0.8
				rag_prev[k] = pv
				rag_p[k] = p


## Contact at a point part-way along a bone, ski or pole. The correction is
## shared between both end particles so the point itself lands on the snow,
## with the same friction model as the particles (no bounce).
func _rag_segment_contact(i: int, j: int, at: float, r: float, mu: float) -> void:
	var pi := rag_p[i]
	var pj := rag_p[j]
	var q := pi.lerp(pj, at)
	var h := terrain.height(q.x, q.z)
	if q.y - h > r + 0.05:
		return
	var e := 0.25
	var n := Vector3(h - terrain.height(q.x + e, q.z), e, h - terrain.height(q.x, q.z + e)).normalized()
	var dist := (q.y - h) * n.y
	if dist >= r:
		return
	var pen := r - dist
	var wi := rag_w[i] * (1.0 - at)
	var wj := rag_w[j] * at
	var share := (1.0 - at) * wi + at * wj
	if share <= 0.0:
		return
	var vi := pi - rag_prev[i]
	var vj := pj - rag_prev[j]
	var v := vi.lerp(vj, at)
	var vn := v.dot(n)
	var vt := v - n * vn
	var budget := maxf(pen, -vn)
	if mu < 0.0:
		# a ski glides along its length and bites sideways
		var axis := pi - pj
		axis = (axis - n * axis.dot(n)).normalized()
		var along := axis * vt.dot(axis)
		vt = _fric(along, 0.06 * budget) + _fric(vt - along, 0.9 * budget)
	else:
		vt = _fric(vt, mu * budget)
	var dv := vt + n * maxf(vn, 0.0) - v
	rag_p[i] = pi + n * (pen * wi / share)
	rag_p[j] = pj + n * (pen * wj / share)
	rag_prev[i] = rag_p[i] - (vi + dv * (wi / share))
	rag_prev[j] = rag_p[j] - (vj + dv * (wj / share))


func _rag_substep() -> void:
	rag_t += RAG_DT
	for k in R_COUNT:
		rag_last[k] = rag_p[k]
		_impact_cd[k] = maxf(_impact_cd[k] - RAG_DT, 0.0)
	if rag_asleep:
		return
	var g := Vector3(0.0, -G * RAG_DT * RAG_DT, 0.0)
	for k in R_COUNT:
		var p := rag_p[k]
		var v := p - rag_prev[k]
		rag_prev[k] = p
		rag_p[k] = p + v + g
	for it in RAG_ITERS:
		for l in rag_links:
			_solve(l[0], l[1], l[2], l[3])
		for r in rag_ranges:
			var i: int = r[0]
			var j: int = r[1]
			var dl := rag_p[i].distance_to(rag_p[j])
			if dl < float(r[2]):
				_solve(i, j, r[2], 1.0)
			elif dl > float(r[3]):
				_solve(i, j, r[3], 1.0)
		_hinges()
	_rag_collide()
	for it in 2:
		for l in rag_links:
			_solve(l[0], l[1], l[2], l[3])
		_hinges()
	for k in R_COUNT:
		var h := terrain.height(rag_p[k].x, rag_p[k].z) + float(RAG_RADIUS[k])
		if rag_p[k].y < h:
			# Position repair must not create an upward Verlet impulse.
			rag_prev[k].y += h - rag_p[k].y
			rag_p[k].y = h
	# tense on impact, going limp as the body comes to rest
	var tone := lerpf(10.0, 2.5, clampf(rag_t / 1.4, 0.0, 1.0))
	_muscle_tone(1.0 - exp(-tone * RAG_DT))
	# sleep once everything is nearly still
	var vmax := 0.0
	for k in R_COUNT:
		vmax = maxf(vmax, (rag_p[k] - rag_prev[k]).length())
	if vmax / RAG_DT < 0.6:
		rag_still_t += RAG_DT
		if rag_still_t > 0.6:
			rag_asleep = true
			for k in R_COUNT:
				rag_prev[k] = rag_p[k]
	else:
		rag_still_t = 0.0


func _step_ragdoll(dt: float) -> void:
	rag_acc += dt
	while rag_acc >= RAG_DT:
		rag_acc -= RAG_DT
		_rag_substep()
	pos = rag_p[R_PELVIS]
	vel = (rag_p[R_PELVIS] - rag_prev[R_PELVIS]) / RAG_DT
	speed = vel.length()


func _puff(at: Vector3, strength: float) -> void:
	if _puffs.is_empty():
		return
	var p := _puffs[_puff_i]
	_puff_i = (_puff_i + 1) % _puffs.size()
	p.global_position = at
	p.amount_ratio = clampf(strength / 9.0, 0.3, 1.0)
	p.restart()
	p.emitting = true


# =============================================================== visuals ==

func _pose_transform() -> Transform3D:
	if airborne:
		return Transform3D(body_basis, pos)
	if on_rail:
		return Transform3D(_rail_basis(), pos)
	var hdir := Vector3(sin(yaw), 0.0, cos(yaw))
	var fwd := hdir.slide(smooth_up).normalized()
	return Transform3D(Basis(smooth_up.cross(fwd).normalized(), smooth_up, fwd), pos)


func _begin_rail_catch(arrival: Vector3) -> void:
	# Physics, scoring and balance lock immediately. Carry only the
	# display error, not a frozen world pose, as the rider slides.
	_catch_offset = arrival - pos
	_catch_offset.y = maxf(0.0, _catch_offset.y)
	_catch_tilt = (body_basis * _rail_basis().transposed()).get_rotation_quaternion()
	_catch_focus = com - focus()
	_catch_left = 1.0


# A rail exit switches from the standing focus to the airborne centre of
# mass. Ease the difference instead of dropping the camera on a short slide.
func _display_focus() -> Vector3:
	if airborne and _rail_leave_t < RAIL_CATCH_TIME:
		return (pos + Vector3.UP * 0.9).lerp(com, smoothstep(0.0, RAIL_CATCH_TIME, _rail_leave_t))
	return focus()


func _turn_remaining() -> float:
	return _turn_offset * (1.0 - smoothstep(0.0, SWITCH_TURN_TIME, _turn_time))


func _visual_transform() -> Transform3D:
	var xf := _pose_transform()
	if _turn_time < SWITCH_TURN_TIME:
		xf.basis *= Basis(Vector3.UP, _turn_remaining())
	return xf


func _takeoff_rotation() -> Quaternion:
	return Quaternion.IDENTITY.slerp(_takeoff_basis_error, _takeoff_overlap) if _takeoff_overlap > 0.0 else Quaternion.IDENTITY


## A quick pulse for a tap, a larger drive for a charged jump. Short air
## gives the knees time to settle before contact. An accepted late pop
## takes over from the current weight, with no hard reset mid-flight.
func _start_jump_pose(charge: float, eta: float, from := 0.0) -> void:
	var window := maxf(0.04, eta)
	var room := smoothstep(0.35, 0.9, window)
	_jump_pose_active = true
	_jump_pose_age = 0.0
	_jump_pose_peak = minf(window * 0.28, lerpf(0.042, 0.105, room * lerpf(0.5, 1.0, charge)))
	_jump_pose_end = minf(window * 0.76, lerpf(0.23, 0.42, room))
	_jump_pose_from = from
	# No strong kick over a tiny terrain seam, even if it starts a jump.
	_jump_pose_strength = lerpf(0.55, 1.0, charge) * smoothstep(0.025, 0.16, window)


func _jump_extension() -> float:
	if not _jump_pose_active or _jump_pose_age >= _jump_pose_end:
		return 0.0
	if _jump_pose_age < _jump_pose_peak:
		return lerpf(_jump_pose_from, 0.91 * _jump_pose_strength,
				smoothstep(0.0, _jump_pose_peak, _jump_pose_age))
	return (0.91 * _jump_pose_strength if _jump_pose_peak > 0.0 else _jump_pose_from) \
			* (1.0 - smoothstep(_jump_pose_peak, _jump_pose_end, _jump_pose_age))


# Crouch sets COM height at takeoff. Keep all pose drivers on the same
# fixed clock, including those used to construct the crash skeleton.
func _advance_pose(delta: float) -> void:
	var tilt_lean := 0.0
	match state:
		St.GROUND:
			smooth_up = smooth_up.slerp(ground_n, 1.0 - exp(-14.0 * delta)).normalized()
			tilt_lean = clampf(-atan2(side_force, G * ground_n.y), -1.1, 1.1)
		St.AIR:
			smooth_up = body_basis.y
		St.RAIL:
			smooth_up = Vector3.UP
	lean = lerpf(lean, tilt_lean, 1.0 - exp(-9.0 * delta))

	var target_crouch := lerpf(0.28, 1.0, tuck_s)
	match state:
		St.GROUND:
			target_crouch = maxf(target_crouch, 0.45 * brake_s + absf(lean) * 0.35)
			target_crouch = maxf(target_crouch, pop_charge * 0.95)
		St.RAIL:
			target_crouch = maxf(0.45 + pop_charge * 0.5, tuck_s)
	if state != St.AIR:
		crouch = lerpf(crouch, target_crouch, 1.0 - exp(-8.0 * delta))
	compression = move_toward(compression, 0.0, delta * 2.2)
	# Phase blend filters (pose only): the body cross-fades between stacked
	# phases instead of inheriting one-frame jumps from gameplay drivers.
	_coil_w = lerpf(_coil_w, pop_charge, 1.0 - exp(-20.0 * delta))
	# Rise out of a landing at the impact's pace, then ease into the stance
	# instead of stopping dead when the linear compression timer runs out.
	# The timer only ever decays, so any rise is a fresh impact.
	if compression > _land_last + 0.0001:
		_land_peak = compression
	_land_last = compression
	var land_target := 0.0
	if compression > 0.0 and _land_peak > 0.0:
		var r := clampf(compression / _land_peak, 0.0, 1.0)
		land_target = clampf(_land_peak, 0.0, 1.0) * r * r * (2.0 - r)
	else:
		_land_peak = 0.0
	_land_w = lerpf(_land_w, land_target, 1.0 - exp(-24.0 * delta))
	var rail_target := clampf(_rail_entry, 0.0, 1.0) if on_rail else 0.0
	_rail_absorb = lerpf(_rail_absorb, rail_target, 1.0 - exp(-(14.0 if on_rail else 8.0) * delta))

	# Takeoff: legs drive straight and arms swing up over ~0.1 s (the crouch
	# was the wind-up), then the body settles into its flight shape.
	_extend_t += delta
	_extend = smoothstep(0.0, 0.09, _extend_t) * (1.0 - smoothstep(0.09, 0.42, _extend_t))
	# Keep the original envelope for the crash pose and non-jump pushes.
	_ext_pose = lerpf(_ext_pose, _extend, 1.0 - exp(-15.0 * delta))
	if _takeoff_overlap > 0.0:
		_takeoff_age += delta
		_takeoff_overlap = 1.0 - smoothstep(0.0, TAKEOFF_HANDOFF, _takeoff_age)
	if _jump_pose_active:
		if not airborne and _jump_pose_peak > 0.0:
			# Terrain can end a hop before the estimate. Ease the remaining
			# push into absorption rather than dropping it or finishing in snow.
			_jump_pose_from = _jump_extension()
			_jump_pose_age = 0.0
			_jump_pose_peak = 0.0
			_jump_pose_end = 0.07
		_jump_pose_age = minf(_jump_pose_age + delta, _jump_pose_end)
		if on_rail and _jump_pose_age >= _jump_pose_end:
			_jump_pose_active = false
	# Shifty swings the skis; the upper body counters to keep facing the fall line.
	_shift = lerpf(_shift, shifty_amt * 1.2 if airborne else 0.0, 1.0 - exp(-12.0 * delta))
	# Spins: shoulders and head lead, arms wrap in; spotting opens the arms and
	# checks the rotation. Near touchdown the head finds the landing.
	var lead := 0.0
	var wrap := 0.0
	var head := 0.0
	if airborne:
		var check := clampf(spot, 0.0, 1.0)
		lead = clampf(_wy * 0.11, -0.55, 0.55) * (1.0 - check) - signf(_wy) * check * 0.3
		wrap = clampf(_wy / 5.0, -1.0, 1.0) * (1.0 - check) * (1.0 - _extend)
		head = clampf(_wy * 0.1, -0.5, 0.5)
		var find := maxf(check, 1.0 - smoothstep(0.25, 0.65, _land_eta))
		if find > 0.0:
			var vb := body_basis.transposed() * Vector3(vel.x, 0.0, vel.z)
			if vb.length() > 0.5:
				var travel := atan2(vb.x, vb.z)
				var sight := clampf(travel - lead, -SPOT_YAW_LIMIT, SPOT_YAW_LIMIT)
				if physics_revision >= SKI_FLOW_REVISION:
					# Both shoulders can spot a line directly behind the rider.
					# Ease into the established glance there: an atan2 wrap
					# must not ask the neck to turn through its full range.
					var turn := angle_difference(lead, travel)
					var committed := smoothstep(0.35, 0.75, absf(_head_yaw))
					var rear := smoothstep(PI * 0.60, PI * 0.86, absf(turn))
					sight = lerpf(clampf(turn, -SPOT_YAW_LIMIT, SPOT_YAW_LIMIT),
							SPOT_YAW_LIMIT * signf(_head_yaw), rear * committed)
				head = lerpf(head, sight, find)
	# Start switch looking over the usual left shoulder. On a switch
	# landing, keep the established glance rather than crossing the face.
	if grounded and riding_switch and speed > 1.5:
		head = -1.2 if physics_revision >= SKI_FLOW_REVISION and _head_yaw < -0.35 else 1.2
		lead = 0.35
	_lead = lerpf(_lead, lead, 1.0 - exp(-8.0 * delta))
	_wrap = lerpf(_wrap, wrap, 1.0 - exp(-8.0 * delta))
	# Carving on the snow, _advance_secondary aims the head into the turn.
	# Filtering it toward zero here as well pulled against that every tick
	# and left the eyes at about a third of their lead into each turn.
	if not (grounded and not riding_switch):
		_head_yaw = lerpf(_head_yaw, head, 1.0 - exp(-9.0 * delta))
	# Loading a flip on the approach: torso pitches, arms swing.
	_load = lerpf(_load, _ry if grounded else 0.0, 1.0 - exp(-6.0 * delta))
	_rail_w = move_toward(_rail_w, 1.0 if on_rail else 0.0, delta * 5.0)
	# Rail body language: anticipate a rail ahead, absorb the mount, pulse on
	# switch-ups and unwind in a pretzel-out after leaving the rail.
	_rail_entry = move_toward(_rail_entry, 0.0, delta * 2.8)
	_switchup_t += delta
	_turn_time = minf(_turn_time + delta, SWITCH_TURN_TIME)
	_catch_previous = _catch_weight
	if _catch_left > 0.0:
		# Keep moving through the catch, then ease to rest on the metal.
		_catch_left = move_toward(_catch_left, 0.0, delta / RAIL_CATCH_TIME)
		_catch_weight = _catch_left * _catch_left * (2.0 - _catch_left)
	_rail_leave_t += delta
	_rail_leave_amp = 0.0
	if _rail_leave_t < 0.5:
		_rail_leave_amp = smoothstep(0.0, 0.06, _rail_leave_t) * (1.0 - smoothstep(0.14, 0.5, _rail_leave_t))
	var antic_target := 0.0
	var antic_side := _rail_antic_side
	if controls and speed > 2.0 and (state == St.GROUND or state == St.AIR):
		var vh := Vector3(vel.x, 0.0, vel.z)
		var hdir := vh.normalized() if vh.length() > 0.5 else Vector3(sin(yaw), 0.0, cos(yaw))
		var best := 1e9
		for rr in rails:
			if rr.has("transfer_from") and not _pending_rail.has("transfer_target"):
				continue
			var seg: Vector3 = rr.b - rr.a
			var tt := clampf((pos - rr.a).dot(seg) / maxf(seg.length_squared(), 0.0001), 0.0, 1.0)
			var cp: Vector3 = rr.a + seg * tt
			var to := cp - pos
			to.y = 0.0
			var ahead := to.dot(hdir)
			var side := hdir.x * to.z - hdir.z * to.x
			if ahead > 0.2 and ahead < 7.0 and absf(side) < 2.6 and ahead < best:
				best = ahead
				antic_target = clampf(1.0 - (ahead - 0.6) / 6.0, 0.35, 1.0)
				antic_side = signf(side) if absf(side) > 0.05 else 1.0
	_rail_antic = lerpf(_rail_antic, antic_target, 1.0 - exp(-8.0 * delta))
	if antic_target > 0.0:
		_rail_antic_side = antic_side
	_advance_secondary(delta)

	var tw := 0.0
	match state:
		St.GROUND:
			tw = wind * 1.15 + _lead + _counter
		St.AIR:
			tw = _lead - _shift * 0.15 - _rail_leave_side * _rail_leave_amp * 0.65
		St.RAIL:
			var fwd2 := Vector3(sin(yaw), 0.0, cos(yaw))
			var dir2 := Vector3(_rail_dir.x, 0.0, _rail_dir.z).normalized()
			var rel := fwd2.signed_angle_to(dir2, Vector3.UP)
			if absf(rel) > PI * 0.5:
				rel = wrapf(rel + PI, -PI, PI)
			var su := smoothstep(0.0, 0.05, _switchup_t) * (1.0 - smoothstep(0.16, 0.5, _switchup_t))
			var side_err := wrapf(rel, -PI * 0.5, PI * 0.5)
			tw = clampf(rel, -1.3, 1.3) * 0.8 + _rail_entry_side * _rail_absorb * 0.45
			tw += (signf(side_err) if absf(side_err) > 0.05 else 1.0) * su * 0.45
	twist = lerpf(twist, tw, 1.0 - exp(-10.0 * delta))

	# Filter the coarse landing prediction. Ignore terrain chatter and short
	# hops; the hands should settle more slowly than the skis on contact.
	var prepare := 0.0
	if airborne:
		prepare = smoothstep(0.16, 0.36, air_t) * (1.0 - smoothstep(0.065, 0.32, _land_eta))
	_brace = lerpf(_brace, prepare, 1.0 - exp(-(24.0 if airborne else 10.0) * delta))
	_air_weight = move_toward(_air_weight, 1.0 if airborne else 0.0, delta * 7.5)
	# A new input still releases the old contact before moving the glove,
	# but the handoff has its own timing. An isolated grab keeps its pose.
	var handoff := physics_revision >= SKI_FLOW_REVISION and airborne and grab_name != "" \
			and _pose_grab != "" and (grab_name != _pose_grab or grab_side != _pose_side)
	if _grab_weight <= 0.0:
		_pose_grab = grab_name
		_pose_side = grab_side
		_grab_handoff = handoff
		if handoff:
			_tweak = 0.0  # Old ski emphasis is invisible at zero grip.
	elif handoff:
		_grab_handoff = true  # Keep the release arc even if the new grip is canceled.
	var reaching := airborne and grab_name != "" and grab_name == _pose_grab and grab_side == _pose_side
	var grip_rate := (8.4 if _grab_handoff else 5.5) if reaching else (14.0 if handoff else 5.0)
	_grab_weight = move_toward(_grab_weight, 1.0 if reaching else 0.0, delta * grip_rate)
	# Once the hand has the ski, the rider pulls it into the tweak; it springs
	# back as the grab is released.
	_tweak = move_toward(_tweak, 1.0 if reaching and _grab_weight > 0.9 else 0.0, delta * (2.2 if reaching else 6.0))


## Subtle, physically driven motion layered over the pose. Pose only:
## nothing here feeds back into the simulation.
func _advance_secondary(delta: float) -> void:
	var b := _pose_transform().basis.orthonormalized()
	# Specific force (what the rider feels), and its slow average; the
	# difference is the jolt that throws loose limbs about.
	var sf := (vel - _pv) / delta + Vector3(0.0, G, 0.0)
	_pv = vel
	sf = sf.limit_length(300.0)
	_sf_lp = _sf_lp.lerp(sf, 1.0 - exp(-3.0 * delta))
	var jolt := b.transposed() * (sf - _sf_lp)
	# Arms: ~2.2 Hz, lightly damped, so they swing through and settle.
	_sway_v += (-_sway * 196.0 - _sway_v * 9.8 - jolt * 0.8) * delta
	_sway = (_sway + _sway_v * delta).limit_length(0.14)
	# Legs: stiffer, better damped; push up on landing, give over bumps.
	var leg := 1.0 if grounded or on_rail else 0.35
	_susp_v += (-_susp * 144.0 - _susp_v * 14.4 + jolt.y * 0.45 * leg) * delta
	_susp = clampf(_susp + _susp_v * delta, -0.05, 0.14)

	# Upper body faces down the fall line while the skis carve across it;
	# skidding or a hockey stop turns it right round to face the travel.
	var counter := 0.0
	var head := 0.0
	if grounded and not riding_switch and speed > 1.5:
		var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
		var fall := Vector3(ground_n.x, 0.0, ground_n.z)
		if fall.length() > 0.02:
			counter = clampf(fwd.signed_angle_to(fall, Vector3.UP) * 0.25, -0.3, 0.3)
		var travel := Vector3(vel.x, 0.0, vel.z)
		var slip := clampf(skid * 1.4 + brake_s, 0.0, 1.0)
		if travel.length() > 1.0:
			counter += clampf(fwd.signed_angle_to(travel, Vector3.UP), -1.4, 1.4) * 0.6 * slip
		counter = clampf(counter, -0.95, 0.95)
		# The eyes lead a carved turn. In a skid or hockey stop the skis swing
		# round under a body that keeps facing the travel, so the head stays
		# with the chest instead of following the skis.
		head = clampf(_ground_yaw_rate * 0.2, -0.4, 0.4) * (1.0 - slip)
	_counter = lerpf(_counter, counter, 1.0 - exp(-5.0 * delta))
	if grounded and not riding_switch:
		_head_yaw = lerpf(_head_yaw, head, 1.0 - exp(-4.0 * delta))

	# Pole plants: a light touch on the new inside at each change of edge.
	if grounded and absf(edge) > 0.3:
		var sgn := signf(edge)
		if _edge_sign != 0.0 and sgn != _edge_sign and _plant_t >= 1.0 and speed > 3.0 \
				and speed < 26.0 and tuck_s < 0.4 and brake_s < 0.3 and not riding_switch:
			_plant_t = 0.0
			_plant_side = -sgn
			_plant_fixed = false
		_edge_sign = sgn
	if _plant_t < 1.0:
		_plant_t = minf(_plant_t + delta / 0.55, 1.0)
		if not grounded:
			_plant_t = 1.0
		elif not _plant_fixed and _plant_t >= 0.38:
			# The tip bites the snow here and stays put as the skier passes.
			_plant_pt = _pose_transform() * Vector3(_plant_side * 0.48, 0.0, 1.2)
			_plant_pt.y = terrain.height(_plant_pt.x, _plant_pt.z)
			_plant_fixed = true
	# If the lip interrupts a plant, finish the wrist swing in the air.
	if _plant_t < 1.0:
		_plant_reach = _plant_offset(_plant_t)
		var out := clampf(_plant_t / 0.38, 0.0, 1.0)
		_plant_swing = lerpf(out, smoothstep(0.0, 1.0, out), 0.32) * (1.0 - smoothstep(0.40, 0.96, _plant_t))
	else:
		_plant_swing = move_toward(_plant_swing, 0.0, delta * 3.5)
		_plant_reach = _plant_reach.move_toward(Vector3.ZERO, delta * 1.5)

	_sketch_t += delta
	# Stopped at the finish: celebrate, then settle onto the poles. The pose
	# clock is kept separate so releasing auto_brake fades the pose out instead
	# of snapping it off.
	if auto_brake and grounded and speed < 1.0:
		_cheer_t = maxf(_cheer_t, 0.0) + delta
		_cheer_pose_t = _cheer_t
		_cheer_fade = 1.0
	else:
		if not auto_brake:
			_cheer_t = -1.0
		_cheer_fade = move_toward(_cheer_fade, 0.0, delta / 0.25)
	# Double-pole push whenever the skier is shoving along the flat.
	var pushing := grounded and controls and not auto_brake and tuck_s > 0.5 and speed < 7.5
	_push_w = move_toward(_push_w, 1.0 if pushing else 0.0, delta * 4.0)
	_push_ph = fmod(_push_ph + delta * 1.2, 1.0) if _push_w > 0.0 else 0.0
	_still = move_toward(_still, 1.0 if grounded and speed < 0.3 else 0.0, delta * (1.5 if speed < 0.3 else 4.0))


func update_visual(alpha := 1.0, delta := 1.0 / 60.0, crash_seed := false) -> void:
	_wake.draw_at(_t)
	render_focus = _previous_focus.lerp(_display_focus(), alpha)
	if is_crashed:
		_visual_ragdoll(alpha)
		return
	global_transform = _previous_transform.interpolate_with(_visual_transform(), alpha)
	if not crash_seed and physics_revision >= FIXED_CRASH_POSE_REVISION \
			and (_takeoff_overlap > 0.0 or _previous_takeoff_rotation != Quaternion.IDENTITY):
		var xf := global_transform
		xf.basis = Basis(_previous_takeoff_rotation.slerp(_takeoff_rotation(), alpha)) * xf.basis
		global_transform = xf
	var b_ang := butter * 0.24 if state == St.GROUND else 0.0
	var piv_pt := Vector3(0, 0, 0.75 * signf(butter)) if absf(butter) > 0.01 else Vector3.ZERO
	var rot := Basis(Vector3.RIGHT, b_ang)
	pivot.transform = Transform3D(rot, piv_pt - rot * piv_pt)
	body.transform = Transform3D.IDENTITY
	_pose(delta, crash_seed)
	# Apply after pose history so neither ski contact nor a later crash seed
	# sees this correction. Interpolate on the same clock as the body.
	var catch := lerpf(_catch_previous, _catch_weight, alpha)
	if catch > 0.0 and not crash_seed:
		var xf := global_transform
		xf.origin += _catch_offset * catch
		xf.basis = Basis(Quaternion.IDENTITY.slerp(_catch_tilt, catch)) * xf.basis
		global_transform = xf
		render_focus += _catch_focus * catch

	# The general-purpose particle system still handles rails and ragdolls.
	spray.amount_ratio = 0.12
	# Do not throw spray until the visible skis reach the feature.
	spray.emitting = on_rail and _catch_offset.length() * catch < 0.08


## Project the previous bend direction (or the fallback pole) perpendicular to
## the current limb axis. Carrying the hint between frames keeps the bend
## plane continuous when the limb sweeps across the fixed pole direction.
func _stable_pole(a: Vector3, b: Vector3, fallback: Vector3, prev: Vector3) -> Vector3:
	var ab := b - a
	if ab.length_squared() < 1e-8:
		return prev
	var dir := ab.normalized()
	var cand := prev - dir * prev.dot(dir)
	if cand.length() < 0.2:
		cand = fallback - dir * fallback.dot(dir)
		if cand.length() < 0.05:
			cand = Vector3.UP - dir * dir.y
			if cand.length() < 0.05:
				cand = Vector3.RIGHT - dir * dir.x
	return cand.normalized()


func _two_bone(a: Vector3, b: Vector3, l1: float, l2: float, pole: Vector3) -> Vector3:
	var ab := b - a
	var d := clampf(ab.length(), 0.02, l1 + l2 - 0.002)
	var dir := ab.normalized()
	var x := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var y := sqrt(maxf(l1 * l1 - x * x, 0.0))
	var perp := (pole - dir * pole.dot(dir)).normalized()
	return a + dir * x + perp * y


func _seg(mi: Node3D, a: Vector3, b: Vector3, hint := Vector3.RIGHT, scale_xz := Vector2.ONE) -> void:
	var y := b - a
	if y.length() < 0.0001:
		return
	y = y.normalized()
	var x := hint - y * hint.dot(y)
	if x.length() < 0.01:
		x = Vector3.FORWARD - y * Vector3.FORWARD.dot(y)
	x = x.normalized()
	var z := x.cross(y)
	mi.transform = Transform3D(Basis(x * scale_xz.x, y, z * scale_xz.y), (a + b) * 0.5)


## Fit one ski to the snow under its own footprint: pitch follows the chord
## between the snow ahead of and behind the binding, roll follows the local
## terrain normal (plus the edge cant), and the binding is lifted so the rigid
## ski clears lips, knuckles and rollers across its whole flat body.
func _ski_follow(world_xf: Transform3D, body_xf: Transform3D, cant: float) -> Transform3D:
	var o := world_xf.origin
	var fwd := Vector3(world_xf.basis.z.x, 0.0, world_xf.basis.z.z)
	if fwd.length_squared() < 0.0001:
		fwd = Vector3(body_xf.basis.z.x, 0.0, body_xf.basis.z.z)
	if fwd.length_squared() < 0.0001:
		return body_xf.affine_inverse() * world_xf
	fwd = fwd.normalized()
	var d := 0.58
	var hf := terrain.height(o.x + fwd.x * d, o.z + fwd.z * d)
	var hb := terrain.height(o.x - fwd.x * d, o.z - fwd.z * d)
	var n := terrain.normal(o.x, o.z)
	var chord := Vector3(fwd.x * 2.0 * d, hf - hb, fwd.z * 2.0 * d)
	if chord.length_squared() < 1e-8:
		return body_xf.affine_inverse() * world_xf
	chord = chord.normalized()
	var up := n - chord * n.dot(chord)
	if up.length_squared() < 1e-6:
		return body_xf.affine_inverse() * world_xf
	up = up.normalized()
	var basis_t := Basis(up.cross(chord).normalized(), up, chord) * Basis(Vector3.BACK, cant)
	var cant_lift := 0.0375 * absf(sin(cant))
	var pos_t := Vector3(o.x, (hf + hb) * 0.5 + cant_lift, o.z)
	# Clear the snow over the rigid flat body (curved tips sit outside this).
	var xf_t := Transform3D(basis_t.orthonormalized(), pos_t)
	var lift := 0.0
	for i in 17:
		var z := -0.72 + 0.09 * i
		var p: Vector3 = xf_t * Vector3(0.0, 0.003, z)
		lift = maxf(lift, terrain.height(p.x, p.z) - p.y)
	if lift > 0.0:
		pos_t.y += lift + 0.006
	pos_t.y = clampf(pos_t.y, o.y - 0.24, o.y + 0.24)
	return body_xf.affine_inverse() * Transform3D(basis_t, pos_t)


func _plant_offset(t: float, air := 0.0) -> Vector3:
	var weight := smoothstep(0.0, 0.3, t) * (1.0 - smoothstep(0.6, 1.0, t)) * (1.0 - air)
	return Vector3(_plant_side * 0.05, 0.03 - 0.08 * smoothstep(0.3, 0.5, t), 0.2) * weight


# Swing the basket around the outside of the wrist instead of crossing
# through the snow. The tip can bite but the shaft keeps its full length.
func _plant_arc(hand: Vector3, shaft: Vector3, side: float) -> Vector3:
	var goal := Vector3(side * 0.48, 0.0, 1.2)
	if _plant_fixed and _plant_t < 0.46:
		var anchor := (global_transform * pivot.transform).affine_inverse() * _plant_pt
		goal = anchor.lerp(goal, smoothstep(0.39, 0.46, _plant_t))
	var tip := (goal - hand).normalized()
	var aim := _plant_swing * (1.0 - smoothstep(0.0, 1.0, _grab_weight))
	var back := PI - atan2(side * shaft.x, -shaft.z)
	var arc := lerpf(back, atan2(side * tip.x, tip.z), aim)
	var drop := lerpf(shaft.y, tip.y, aim)
	var radius := sqrt(maxf(0.0, 1.0 - drop * drop))
	return Vector3(side * sin(arc) * radius, drop, cos(arc) * radius)


# In a deep carve the trailing pole can already be buried before the next
# plant begins. Keep both baskets clear across that hand-off, not just at
# the peak of the swing. Re-pitch the shaft without shortening it.
func _clear_pole(hand: Vector3, shaft: Vector3, weight: float) -> Vector3:
	var limit := -(hand.y + 0.08) / (POLE_LEN - 0.06)
	if shaft.y >= limit:
		return shaft
	var y := lerpf(shaft.y, limit, weight)
	var bearing := Vector2(shaft.x, shaft.z).normalized()
	var radius := sqrt(maxf(0.0, 1.0 - y * y))
	return Vector3(bearing.x * radius, y, bearing.y * radius)


enum PosePass { NORMAL, HISTORY, DISPLAY, CRASH }


func _pose(delta := 1.0 / 60.0, crash_seed := false) -> void:
	if crash_seed:
		_solve_pose(delta, PosePass.CRASH)
		return
	# Keep the grab held but set the skis for contact. Fold to reach a low
	# binding both before the skier pulls it up and as the tweak unwinds.
	if _grab_weight > 0.0:
		var settle := smoothstep(0.0, 0.8, _brace + _land_w) * smoothstep(0.0, 0.45, _grab_weight)
		var fold := settle
		if _pose_grab in ["Japan", "Tail", "Blunt", "Truck Driver"]:
			fold = maxf(fold, (1.0 - smoothstep(0.15, 1.0, _tweak)) * _grab_weight)
		if fold > 0.0:
			# Only during a correction, advance the original ski and elbow
			# filters separately. Rendering the correction cannot steer a crash.
			_solve_pose(delta, PosePass.HISTORY)
			_solve_pose(delta, PosePass.DISPLAY, settle, fold)
			return
	_solve_pose(delta, PosePass.NORMAL)


func _solve_pose(delta: float, mode: PosePass, settle := 0.0, fold := 0.0) -> void:
	var air := smoothstep(0.0, 1.0, _air_weight)
	var grip := smoothstep(0.0, 1.0, _grab_weight)
	var tail := _pose_grab == "Tail" or _pose_grab == "Blunt"
	var display := mode != PosePass.CRASH
	# Contact caps the physical tuck immediately. Carry the airborne silhouette
	# while the arms open into the snow stance, not in the physics or crash pose.
	var pose_tuck := tuck_s
	if display and physics_revision >= SKI_FLOW_REVISION and grounded and _landing_tuck > tuck_s:
		pose_tuck = lerpf(tuck_s, _landing_tuck, air)
	var jump_presentation := display and physics_revision >= FIXED_CRASH_POSE_REVISION
	var extend_amt := _extend_amt if jump_presentation else _crash_extend_amt
	var ext := smoothstep(0.0, 1.0, _ext_pose) * extend_amt
	if jump_presentation and _jump_pose_active:
		# Let the legs stay under the torso during a spin instead of
		# fighting the wrap with the full straight jump silhouette.
		var spin := smoothstep(1.5, 4.0, absf(_wy))
		var flip_tuck := smoothstep(0.55, 0.95, pose_tuck) * smoothstep(1.4, 3.0, absf(_wx))
		var drive := _jump_extension() * (1.0 - _brace) * lerpf(1.0, 0.46, spin)
		if on_rail:
			# Keep the moving stance at the catch, then return to the
			# previous rail pose as its absorption takes over.
			ext = lerpf(_jump_pose_from, ext, smoothstep(0.0, _jump_pose_end, _jump_pose_age))
		else:
			ext = lerpf(drive, ext, flip_tuck)
	ext *= 1.0 - grip
	var push := smoothstep(0.0, 1.0, _push_w) * (1.0 - air)
	var still := smoothstep(0.0, 1.0, _still) * (1.0 - air)
	# Spin coil: the torso is twisted by `twist`; the arms wrap and the knees dip
	# to show the load before it is released.
	var ground_pose := 1.0 if grounded else (_takeoff_overlap if jump_presentation and airborne else 0.0)
	var pose_wind := _takeoff_wind if jump_presentation and not grounded else wind
	var coil := clampf(absf(pose_wind) - 0.06, 0.0, 1.0) * (1.0 - air) * ground_pose * (1.0 - grip)
	var antic := _rail_antic * (1.0 - grip)
	var rail_e := clampf(_rail_absorb, 0.0, 1.2)
	var rail_w := smoothstep(0.0, 1.0, _rail_w)
	var su := 0.0
	if on_rail:
		su = smoothstep(0.0, 0.05, _switchup_t) * (1.0 - smoothstep(0.16, 0.5, _switchup_t))
	var leave_a := _rail_leave_amp * (1.0 - grip)
	# Finish celebration weight (lifts the shoulder girdle and arms below).
	# A slower attack keeps the overhead pole swing readable, and the fade
	# keeps the pose continuous when the celebration ends.
	var cheer := 0.0
	var cheer_bob := 0.0
	if _cheer_pose_t >= 0.0 and _cheer_fade > 0.0:
		var ci := smoothstep(0.0, 0.45, _cheer_pose_t)
		var co := smoothstep(1.7, 2.3, _cheer_pose_t)
		cheer = ci * (1.0 - co) * _cheer_fade
		cheer_bob = (1.0 - co) * _cheer_fade
	var it := _t + _idle_t
	# Athletic stance when moving: ankles and knees flexed, deeper through
	# each turn and rising between them. (crouch itself feeds the physics.)
	var moving := ground_pose * (1.0 - still) * clampf(speed / 4.0, 0.0, 1.0)
	var c := maxf(crouch, lerpf(crouch, 0.4 + 0.32 * absf(clampf(lean, -1.0, 1.0)), moving))
	c = lerpf(lerpf(lerpf(c, 0.5, push), -0.1, ext), 1.28, grip)
	var tuck := pose_tuck * (1.0 - air) * (1.0 - push)
	var stance := 0.12
	var inside := clampf(lean, -1.0, 1.0) * 0.12
	var lf := Vector3(stance, 0.0, -inside)
	var rf := Vector3(-stance, 0.0, inside)
	# Edge each ski about its own inside edge. Move the hips across the
	# boots instead of rolling the entire stance through the snow.
	var cant := edge * (1.0 - air) if grounded else 0.0
	var ski_basis := Basis(Vector3.BACK, cant)
	lf.y = absf(sin(cant)) * 0.0375
	rf.y = lf.y
	var lower := Basis(Vector3.UP, _shift)
	lf = lower * lf
	rf = lower * rf
	# Only the held ski follows the reaching hand. The free leg extends
	# away from it after contact, then draws back in on release. Keep the
	# offsets in ski space so a shifty swings both feet together.
	var cross_grab := _pose_grab in ["Mute", "Japan", "Blunt"]
	var held_right := (_pose_side > 0) != cross_grab
	var tk := smoothstep(0.0, 1.0, _tweak) * grip
	var tweak_l := Basis()
	var tweak_r := Basis()
	if tk > 0.0:
		lf.y += 0.06 * tk
		rf.y += 0.06 * tk
		if _pose_grab == "Truck Driver":
			# Both hands pull the skis up to different angles.
			tweak_l = Basis(Vector3.RIGHT, -0.78 * tk)
			tweak_r = Basis(Vector3.RIGHT, -0.30 * tk)
		else:
			var pitch_t := 0.0
			var roll_t := 0.0
			var free_pitch := 0.0
			match _pose_grab:
				"Tip":
					pitch_t = -0.42
					free_pitch = 0.12
				"Japan":
					pitch_t = -0.28
					roll_t = 0.50
					free_pitch = 0.19
				"Tail":
					pitch_t = 0.38
					free_pitch = -0.14
				"Blunt":
					pitch_t = 0.30
					roll_t = -0.35
					free_pitch = -0.23
				"Mute":
					roll_t = 0.55
					free_pitch = -0.24
				"Safety":
					roll_t = -0.45
					free_pitch = 0.17
			var held_tweak := Basis(Vector3.RIGHT, pitch_t * tk) * Basis(Vector3.BACK, roll_t * tk * float(_pose_side))
			# Once in flight, level the free ski ahead of touchdown even if
			# the player keeps holding on. Never move the grip target for it.
			var free_w := tk * smoothstep(0.08, 0.30, _land_eta)
			var free_tweak := Basis(Vector3.RIGHT, free_pitch * free_w)
			var free_offset := lower * Vector3(0.07 if held_right else -0.07, -0.12, 0.09 if tail else -0.09) * free_w
			if held_right:
				tweak_r = held_tweak
				tweak_l = free_tweak
				lf += free_offset
			else:
				tweak_l = held_tweak
				tweak_r = free_tweak
				rf += free_offset
	if mode != PosePass.DISPLAY:
		var body_xf := global_transform * pivot.transform
		var body_l := Transform3D(lower * tweak_l * ski_basis, lf)
		var body_r := Transform3D(lower * tweak_r * ski_basis, rf)
		var want_l := body_l
		var want_r := body_r
		if grounded and grip <= 0.001:
			want_l = _ski_follow(body_xf * body_l, body_xf, cant)
			want_r = _ski_follow(body_xf * body_r, body_xf, cant)
		# Never mix the last displayed frame into a new ragdoll's seed.
		if not _ski_prev_valid or (mode == PosePass.CRASH and physics_revision >= FIXED_CRASH_POSE_REVISION):
			_ski_prev_l = want_l
			_ski_prev_r = want_r
			_ski_prev_valid = true
		else:
			# Smoothly settle between the snow-followed pose and the flight pose so
			# takeoffs, landings and rail entries never snap the skis.
			var k := 1.0 - exp(-38.0 * delta)
			_ski_prev_l = Transform3D(_ski_prev_l.basis.slerp(want_l.basis.orthonormalized(), k),
				_ski_prev_l.origin.lerp(want_l.origin, k))
			_ski_prev_r = Transform3D(_ski_prev_r.basis.slerp(want_r.basis.orthonormalized(), k),
				_ski_prev_r.origin.lerp(want_r.origin, k))
	if settle > 0.0:
		var level := lower * ski_basis
		var y := absf(sin(cant)) * 0.0375
		var planted_l := Transform3D(level, lower * Vector3(stance, y, -inside))
		var planted_r := Transform3D(level, lower * Vector3(-stance, y, inside))
		ski_l.transform = _ski_prev_l.interpolate_with(planted_l, settle)
		ski_r.transform = _ski_prev_r.interpolate_with(planted_r, settle)
		lf = ski_l.position
		rf = ski_r.position
	else:
		ski_l.transform = _ski_prev_l
		ski_r.transform = _ski_prev_r
	boot_l.transform = ski_l.transform
	boot_r.transform = ski_r.transform
	var ankle_l := ski_l.transform * Vector3(0, 0.2, -0.02)
	var ankle_r := ski_r.transform * Vector3(0, 0.2, -0.02)

	var hip_h := lerpf(0.98, 0.60, minf(c, 1.0)) - maxf(c - 1.0, 0.0) * 0.4 - _land_w * 0.24
	hip_h -= _susp * (1.0 - grip) + 0.045 * coil + 0.045 * antic + 0.05 * minf(rail_e, 1.0) + 0.03 * su
	if cheer_bob > 0.0 and _cheer_pose_t >= 0.0 and _cheer_pose_t < 2.3:
		var bt := clampf(_cheer_pose_t - 0.25, 0.0, 1.1)
		hip_h += pow(absf(sin(bt * PI / 0.55)), 0.6) * 0.05 * cheer_bob
	# Double pole: rise tall to reach, crunch down through the push.
	var pk := 0.0
	var crunch := 0.0
	if push > 0.0:
		var u := _push_ph
		pk = smoothstep(0.0, 0.4, u) if u < 0.4 else 1.0 - smoothstep(0.4, 1.0, u)
		crunch = smoothstep(0.0, 0.35, u) if u < 0.4 else 1.0 - smoothstep(0.4, 0.75, u)
		hip_h += (0.05 * (1.0 - pk) - 0.04 * crunch) * push
	var hip_back := lerpf(0.0, -0.17, minf(c, 1.0)) + butter * 0.12
	hip_back -= 0.05 * _coil_w * (1.0 - air)
	var wob := 0.0
	var wa := 0.0
	if _sketch > 0.0 and _sketch_t < 0.9:
		wa = _sketch * pow(1.0 - _sketch_t / 0.9, 2.0) * (1.0 - air)
		wob = sin(_sketch_t * 11.0) * 0.22 * wa * _sketch_side
	var hip := Vector3(-sin(lean + wob * 0.5) * 0.52, hip_h - 0.23 * (1.0 - cos(lean)), hip_back)
	# Standing: a slow weight shift from foot to foot.
	hip += Vector3(sin(it * 0.43) * 0.028, -absf(sin(it * 0.43)) * 0.01, 0.0) * still
	# On a rail: hips drift with the balance wobble.
	hip += Vector3(rail_bal * 0.2 * rail_w * (1.0 - grip), 0.0, 0.0)
	# Front grabs fold over the skis. Tail grabs pull the feet up under the
	# hips and twist the upper body round to reach back, staying upright.
	# Each grab gets its own body fold so the silhouettes read apart: method
	# and mute stay compact, tip stretches forward, japan sits back with the
	# ski pulled up, tail/blunt twist out and truck driver stays upright.
	var grab_hip := Vector3(0, 0.575, -0.14)
	var grab_pitch := 1.44
	match _pose_grab:
		"Safety":
			grab_hip = Vector3(0.0, 0.585, -0.14)
			grab_pitch = 1.44
		"Mute":
			grab_hip = Vector3(0.18 * _pose_side, 0.55, -0.08)
			grab_pitch = 1.28
		"Tip":
			grab_hip = Vector3(0.04 * _pose_side, 0.575, -0.24)
			grab_pitch = 1.58
		"Japan":
			grab_hip = Vector3(0.08 * _pose_side, 0.555, -0.10)
			grab_pitch = 1.16 + 0.18 * fold
		"Tail":
			grab_hip = Vector3((-0.06 + 0.12 * fold) * _pose_side, 0.52, -0.22)
			grab_pitch = 0.8 + 0.59 * fold
		"Blunt":
			# Shift across the boots to reach the opposite tail without stretching.
			grab_hip = Vector3((0.22 + 0.05 * fold) * _pose_side, 0.52, -0.2)
			grab_pitch = 0.9 + 0.42 * fold
		"Truck Driver":
			# Upright and square, pulling both tips up like a trailer bar.
			grab_hip = Vector3(0.0, 0.63, -0.20)
			grab_pitch = 1.10 + 0.52 * fold
	hip = hip.lerp(grab_hip, grip)
	var roll := lean * 0.48 * (1.0 - grip) + wob
	roll += (rail_bal * 0.8 * rail_w + _rail_entry_side * rail_e * 0.3 + _rail_leave_side * leave_a * 0.18) * (1.0 - grip)
	var side_v := Vector3(1, 0, 0).rotated(Vector3(0, 0, 1), roll)
	# The pelvis turns halfway with the skis; knees track the feet.
	var hip_side := Basis(Vector3.UP, _shift * 0.5) * side_v
	var hip_l := hip + hip_side * 0.1 + Vector3(0, -0.03, 0)
	var hip_r := hip - hip_side * 0.1 + Vector3(0, -0.03, 0)
	var knee_l := _two_bone(ankle_l, hip_l, SHIN, THIGH, lower * Vector3(0.12, 0.0, 1.0))
	var knee_r := _two_bone(ankle_r, hip_r, SHIN, THIGH, lower * Vector3(-0.12, 0.0, 1.0))

	var pitch := lerpf(0.32, 1.18, minf(c, 1.0)) + maxf(c - 1.0, 0.0) * 0.5 + butter * 0.25
	pitch += _load * 0.22 * (1.0 - air) + 0.22 * _coil_w * (1.0 - air)
	pitch += 0.45 * crunch * push
	pitch = lerpf(pitch, grab_pitch, grip)
	var spine := Vector3(0, cos(pitch), sin(pitch)).rotated(Vector3(0, 0, 1), roll)
	var chest := hip + spine * 0.50
	var neck := (spine + Vector3(0, 0.9, 0.25)).normalized()
	var head := chest + neck * 0.2
	# Breathing lifts the chest and shoulders.
	var breath := sin(it * 1.9) * (0.4 + 0.6 * still)
	chest += Vector3(0.0, 0.006, 0.003) * breath
	head += Vector3(0.0, 0.006, 0.003) * breath
	var sh_l := chest + side_v * 0.2 - spine * 0.05 + Vector3(0.0, 0.004, 0.0) * breath
	var sh_r := chest - side_v * 0.2 - spine * 0.05 + Vector3(0.0, 0.004, 0.0) * breath

	# Ground hands sit wider on the poles so the elbows stay open; in flight the
	# original carry pose is kept.
	var hand_y := lerpf(0.0, 0.2, air)
	var hand_x := lerpf(0.45, 0.30, air)
	var hand_l := (hip + Vector3(hand_x, hand_y, 0.46)).lerp(chest + Vector3(0.11, -0.16, 0.30), tuck)
	var hand_r := (hip + Vector3(-hand_x, hand_y, 0.46)).lerp(chest + Vector3(-0.11, -0.16, 0.30), tuck)
	# Carving: the inside hand leads the turn, the outside hand stays low.
	var lin := clampf(lean, -1.0, 1.0) * (1.0 - tuck) * (1.0 - air) * clampf(speed / 4.0, 0.0, 1.0)
	hand_r += Vector3(0.0, 0.0, 0.10) * maxf(lin, 0.0) + Vector3(0.0, -0.05, -0.02) * maxf(-lin, 0.0)
	hand_l += Vector3(0.0, 0.0, 0.10) * maxf(-lin, 0.0) + Vector3(0.0, -0.05, -0.02) * maxf(lin, 0.0)
	# Standing: hands rest on the pole grips beside the boots. The rest pose
	# blends opposite the cheer weight so starting or ending a celebration
	# never snaps the arms.
	still *= maxf(0.0, 1.0 - cheer)
	hand_l = hand_l.lerp(hip + Vector3(0.48, 0.2, 0.30), still)
	hand_r = hand_r.lerp(hip + Vector3(-0.48, 0.2, 0.30), still)
	# Pole plant: the planting hand flicks forward and down.
	var plant := _plant_offset(_plant_t, air) if _plant_t < 1.0 else Vector3.ZERO
	if plant != Vector3.ZERO:
		if _plant_side > 0.0:
			hand_l += plant
		else:
			hand_r += plant
	# Loading a pop: arms swing back as the legs sink, ready to drive up.
	var load := _coil_w
	if jump_presentation and airborne:
		load = lerpf(load, _takeoff_load, _takeoff_overlap)
	load *= 1.0 - air
	hand_l += Vector3(0.05, -0.12, -0.40) * load
	hand_r += Vector3(-0.05, -0.12, -0.40) * load
	# Coil: the leading arm wraps across the body, the trailing arm opens out.
	if coil > 0.0:
		if pose_wind > 0.0:
			hand_l += Vector3(-0.14, 0.08, 0.08) * coil
			hand_r += Vector3(-0.10, 0.14, -0.10) * coil
		else:
			hand_r += Vector3(0.14, 0.08, 0.08) * coil
			hand_l += Vector3(0.10, 0.14, -0.10) * coil
	# Follow through from the wind-up around the knees, not across them.
	if jump_presentation and airborne and _takeoff_overlap > 0.0:
		var arc_out := 0.08 * smoothstep(0.15, 0.9, absf(_takeoff_wind)) \
				* smoothstep(0.0, 0.035, _takeoff_age) * _takeoff_overlap * (1.0 - grip)
		hand_l.x += arc_out
		hand_r.x -= arc_out
	# Rail approach: the line-side hand reaches toward the rail, the other arm
	# opens for balance and the eyes find the line.
	if antic > 0.0:
		if _rail_antic_side > 0.0:
			hand_r += Vector3(-0.05, -0.08, 0.10) * antic
			hand_l += Vector3(0.10, 0.06, -0.04) * antic
		else:
			hand_l += Vector3(0.05, -0.08, 0.10) * antic
			hand_r += Vector3(-0.10, 0.06, -0.04) * antic
	# Mounting a rail and switch-ups throw both arms wide to catch balance.
	if rail_e > 0.0:
		var re := minf(rail_e, 1.0)
		hand_l += Vector3(0.14, 0.06, 0.0) * re
		hand_r += Vector3(-0.14, 0.06, 0.0) * re
	if su > 0.0:
		hand_l += Vector3(0.13, 0.10, 0.0) * su
		hand_r += Vector3(-0.13, 0.10, 0.0) * su
	# Pretzel out: the arms unwind across the body as the skis come back in line.
	if leave_a > 0.0:
		hand_l += Vector3(0.09, 0.05, 0.02) * leave_a
		hand_r += Vector3(-0.09, 0.05, 0.02) * leave_a
		if _rail_leave_side > 0.0:
			hand_r += Vector3(0.18, 0.03, 0.05) * leave_a
		else:
			hand_l += Vector3(-0.18, 0.03, 0.05) * leave_a
	# Butter: arms open wide to balance on the pressed tip or tail.
	var bw := smoothstep(0.3, 0.8, absf(butter)) * (1.0 if grounded else 0.0)
	if bw > 0.0:
		var by := 0.36 + 0.08 * signf(butter)
		hand_l = hand_l.lerp(hip + Vector3(0.58, by, 0.2), bw)
		hand_r = hand_r.lerp(hip + Vector3(-0.58, by, 0.2), bw)
	# Sketchy landing: arms windmill to catch the balance.
	if wa > 0.0:
		var th := _sketch_t * 15.0
		hand_l += Vector3(0.1, sin(th), cos(th)) * 0.26 * wa
		hand_r += Vector3(-0.1, sin(th + PI), cos(th + PI)) * 0.26 * wa
	# Double pole: hands swing high in front, then drive down past the hips.
	if push > 0.0:
		var front := Vector3(0.28, 0.40, 0.44)
		var back := Vector3(0.34, -0.10, -0.36)
		var ph := front.lerp(back, pk)
		hand_l = hand_l.lerp(hip + ph, push)
		hand_r = hand_r.lerp(hip + Vector3(-ph.x, ph.y, ph.z), push)
	if air > 0.0:
		var spread := maxf(spot, 1.0 - clampf(pose_tuck * 1.5, 0.0, 1.0))
		# Open flight shape: hands forward at chest height, a little wide.
		var offset := Vector3(-0.08, -0.1, 0.1).lerp(Vector3(0.14 + spot * 0.2, 0.26 + spot * 0.08, 0.1 - spot * 0.15), spread)
		hand_l += offset * air
		hand_r += Vector3(-offset.x, offset.y, offset.z) * air
		# The leading arm sweeps across the chest, the other tucks back.
		var wl := maxf(_wrap, 0.0) * air
		var wr := maxf(-_wrap, 0.0) * air
		hand_r += Vector3(0.34, 0.08, 0.04) * wl + Vector3(-0.04, 0.0, -0.2) * wr
		hand_l += Vector3(-0.34, 0.08, 0.04) * wr + Vector3(0.04, 0.0, -0.2) * wl
	# Takeoff: arms drive up and forward with the extension.
	hand_l += Vector3(0.05, 0.24, 0.18) * ext
	hand_r += Vector3(-0.05, 0.24, 0.18) * ext
	# Flip load: arms back for a backflip, forward and high for a frontflip.
	var ld := _load * (1.0 - air)
	hand_l += Vector3(0.0, -0.05, -0.32) * maxf(-ld, 0.0) + Vector3(0.0, 0.12, 0.14) * maxf(ld, 0.0)
	hand_r += Vector3(0.0, -0.05, -0.32) * maxf(-ld, 0.0) + Vector3(0.0, 0.12, 0.14) * maxf(ld, 0.0)
	# Landing: hands reach forward while the legs soak up the impact.
	hand_l += Vector3(0.0, -0.04, 0.2) * _land_w
	hand_r += Vector3(0.0, -0.04, 0.2) * _land_w
	# Rails: arms out wide, see-sawing against the roll to hold balance.
	if _rail_w > 0.0:
		var rw := smoothstep(0.0, 1.0, _rail_w)
		var bal := clampf(rail_bal * 1.4 + rail_bal_v * 0.12, -0.6, 0.6)
		hand_l = hand_l.lerp(hip + Vector3(0.62, 0.46 - bal * 0.3, 0.12), rw)
		hand_r = hand_r.lerp(hip + Vector3(-0.62, 0.46 + bal * 0.3, 0.12), rw)

	# Fold into the grab and turn the reaching shoulder toward the binding.
	var reach_turn := 0.0
	if tail:
		reach_turn = -1.32 if _pose_grab == "Tail" else -1.6
	elif _pose_grab == "Mute":
		reach_turn = 0.55
	elif _pose_grab == "Japan":
		reach_turn = 0.34
	var body_twist_angle := lerpf(twist, reach_turn * float(_pose_side), grip)
	var tb := Basis(Vector3.UP, body_twist_angle)
	chest = hip + tb * (chest - hip)
	head = hip + tb * (head - hip)
	sh_l = hip + tb * (sh_l - hip)
	sh_r = hip + tb * (sh_r - hip)
	hand_l = hip + tb * (hand_l - hip)
	hand_r = hip + tb * (hand_r - hip)
	spine = tb * spine
	side_v = tb * side_v

	# Shoulder girdle: shrug into a tuck, extension, push and finish, and
	# protract the reaching shoulder toward the binding during a grab. The
	# clavicle bones follow these shoulder points.
	var shrug := 0.02 * tuck + 0.02 * ext + 0.012 * push * pk + 0.012 * air * (1.0 - grip) + 0.022 * cheer
	sh_l += spine * shrug
	sh_r += spine * shrug
	if grip > 0.0:
		if _pose_side > 0:
			sh_r += side_v * 0.024 * grip
		else:
			sh_l -= side_v * 0.024 * grip
	if coil > 0.0:
		if pose_wind > 0.0:
			sh_l += side_v * 0.014 * coil
			sh_r -= spine * 0.01 * coil
		else:
			sh_r -= side_v * 0.014 * coil
			sh_l -= spine * 0.01 * coil
	if su > 0.0:
		sh_l += spine * 0.014 * su
		sh_r += spine * 0.014 * su

	# Tucked in a flip, the hands pull the shins in to the chest.
	var hug := smoothstep(0.55, 0.95, pose_tuck) * smoothstep(1.5, 3.5, absf(_wx)) * air * (1.0 - grip)
	if hug > 0.0:
		# Grip the outside/front of the shin so the hands stay clear of the
		# knee and shin meshes while still hugging the legs to the chest.
		hand_l = hand_l.lerp((knee_l + ankle_l) * 0.5 + Vector3(0.13, -0.02, 0.12), hug)
		hand_r = hand_r.lerp((knee_r + ankle_r) * 0.5 + Vector3(-0.13, -0.02, 0.12), hug)
	if grip > 0.0:
		if _pose_grab == "Truck Driver":
			hand_l = hand_l.lerp(ski_l.transform * Vector3(0, 0.07, 0.58), grip)
			hand_r = hand_r.lerp(ski_r.transform * Vector3(0, 0.07, 0.58), grip)
		else:
			var held := ski_r if held_right else ski_l
			var reach := 0.23
			match _pose_grab:
				"Tip": reach = 0.5
				"Japan": reach = 0.35
				"Tail", "Blunt": reach = -0.43
			var target := held.transform * Vector3(0, 0.07, reach)
			# The free arm counterbalances differently per grab.
			var free_arm := Vector3(0.4, 0.08, 0.2)
			match _pose_grab:
				"Safety": free_arm = Vector3(0.42, 0.02, 0.24)
				"Mute": free_arm = Vector3(0.38, 0.22, 0.06)
				"Tip": free_arm = Vector3(0.46, -0.04, 0.10)
				"Japan": free_arm = Vector3(0.36, 0.16, 0.26)
				"Tail": free_arm = Vector3(0.44, 0.10, 0.05)
				"Blunt": free_arm = Vector3(0.42, 0.06, 0.16)
			if _pose_side > 0:
				hand_r = hand_r.lerp(target, grip)
				hand_l = hand_l.lerp(sh_l + tb * free_arm, grip)
			else:
				hand_l = hand_l.lerp(target, grip)
				hand_r = hand_r.lerp(sh_r + tb * Vector3(-free_arm.x, free_arm.y, free_arm.z), grip)
	# The short switch path clears the knee on release and reach. The
	# arc is zero at both ends, so contact and the neutral carry don't jump.
	if _grab_handoff and grip > 0.0 and grip < 1.0:
		var arc := 4.0 * grip * (1.0 - grip)
		var lateral := 0.19 if not cross_grab else 0.12
		var forward := 0.06 if not cross_grab else 0.13
		if _pose_side >= 0:
			hand_r += Vector3(-lateral, 0.0, forward) * arc
		if _pose_side <= 0:
			hand_l += Vector3(lateral, 0.0, forward) * arc
	# On release, sweep the crossing glove around, not through, the knee.
	if settle > 0.0 and _pose_grab in ["Japan", "Mute"]:
		var reach_out := (0.42 if _pose_grab == "Japan" else 0.18) * grip * (1.0 - grip) * settle
		if _pose_side > 0:
			hand_r.z += reach_out
		else:
			hand_l.z += reach_out
	# Follow-through: hands lag the body's jolts (the held ski keeps a grab hand).
	var sway := _sway * (1.0 - 0.7 * grip) * (1.0 - 0.6 * still)
	hand_l += Vector3(sway.x * 1.1, sway.y, sway.z)
	hand_r += Vector3(sway.x * 0.9, sway.y * 1.1, sway.z * 0.9)
	# Finish: poles thrust overhead, a couple of pumps, then relax.
	if cheer > 0.0:
		# Two sharp pumps, each a quick thrust up and a slower drop.
		var pt := clampf(_cheer_pose_t - 0.25, 0.0, 1.1)
		var pump := pow(absf(sin(pt * PI / 0.55)), 0.6) * 0.2
		# Stay inside arm's reach so the pump is not clamped flat.
		hand_l = hand_l.lerp(sh_l + Vector3(0.14, 0.3 + pump, 0.12), cheer)
		hand_r = hand_r.lerp(sh_r + Vector3(-0.14, 0.3 + pump, 0.12), cheer)
	# Reach redistribution: when a hand target is out of arm span, slide the
	# shoulder toward it (up to 7 cm) before clamping so the hand still lands
	# on its binding or grip instead of hovering short.
	var reach_cap := UPPER_ARM + FOREARM - 0.01
	for side_i in 2:
		var sh_dir: Vector3 = (hand_l - sh_l) if side_i == 0 else (hand_r - sh_r)
		var over := sh_dir.length() - reach_cap
		if over > 0.0:
			sh_dir = sh_dir.normalized() * minf(over, 0.07)
			if side_i == 0:
				sh_l += sh_dir
			else:
				sh_r += sh_dir
	hand_l = sh_l + (hand_l - sh_l).limit_length(reach_cap)
	hand_r = sh_r + (hand_r - sh_r).limit_length(reach_cap)
	if mode == PosePass.CRASH and physics_revision >= FIXED_CRASH_POSE_REVISION:
		# Open the elbows in the twisting torso's frame. Render-history
		# hints depend on FPS, and fixed bend hints can flip a spinning arm.
		_elbow_dir_l = tb * Vector3(1.0, 0.2, 0.3).normalized()
		_elbow_dir_r = tb * Vector3(-1.0, 0.2, 0.3).normalized()
	if mode != PosePass.DISPLAY:
		_elbow_dir_l = _stable_pole(sh_l, hand_l, ELBOW_POLE_L, _elbow_dir_l)
		_elbow_dir_r = _stable_pole(sh_r, hand_r, ELBOW_POLE_R, _elbow_dir_r)
	if mode == PosePass.HISTORY:
		return
	if mode != PosePass.CRASH and _plant_t >= 1.0 and _plant_reach != Vector3.ZERO:
		var carry := tb * _plant_reach * (1.0 - grip) * (1.0 - rail_w)
		if _plant_side > 0.0:
			hand_l = sh_l + (hand_l + carry - sh_l).limit_length(reach_cap)
		else:
			hand_r = sh_r + (hand_r + carry - sh_r).limit_length(reach_cap)
	# A charged pop off a rising lip: swing the hands in arcs around the
	# shoulders instead of folding both elbows halfway through the drive.
	# ground_n stays at the launch normal in flight. A flat hop or roll-off
	# keeps the quiet carry; reaching for a ski at takeoff skips the sweep.
	if display and airborne and air_t < 0.44:
		var power := _jump_pose_strength if jump_presentation and _jump_pose_active else extend_amt
		var drive := smoothstep(0.0, 0.12, -ground_n.z) * smoothstep(0.55, 1.0, power)
		drive *= smoothstep(0.0, 0.18, _air_weight - 2.0 * _grab_weight) * (1.0 - smoothstep(0.18, 0.44, air_t))
		if jump_presentation and _jump_pose_active:
			drive *= smoothstep(0.0, 0.032, _jump_pose_age) * (1.0 - _brace)
		drive *= (1.0 - smoothstep(0.0, 0.28, _grab_weight)) * (1.0 - tuck_s)
		drive *= 1.0 - smoothstep(0.4, 2.0, maxf(absf(_wx), absf(_wy)))
		if drive > 0.0:
			var swing := smoothstep(0.0, 0.18, air_t)
			var arc := Vector3(0.34, -0.28, -0.32).slerp(Vector3(0.39, 0.17, 0.31), swing)
			hand_l = hand_l.lerp(sh_l + tb * arc, drive)
			hand_r = hand_r.lerp(sh_r + tb * Vector3(-arc.x, arc.y, arc.z), drive)
	# Set the knees before the snow arrives, then carry the arm sweep
	# through compression. Leave grabs, flips and rail balance in charge.
	# Apply after the bend-plane history so this cannot steer a later ragdoll.
	var brace := _brace * (1.0 - grip) * (1.0 - hug) * (1.0 - rail_w) * (1.0 - antic)
	if brace > 0.001:
		if airborne:
			var sink := maxf(0.0, 0.4 - c) * brace * clampf(speed / 4.0, 0.0, 1.0)
			var hip_drop := Vector3(0.0, -0.38, -0.17) * sink
			hip += hip_drop
			hip_l += hip_drop
			hip_r += hip_drop
			knee_l = _two_bone(ankle_l, hip_l, SHIN, THIGH, lower * Vector3(0.12, 0.0, 1.0))
			knee_r = _two_bone(ankle_r, hip_r, SHIN, THIGH, lower * Vector3(-0.12, 0.0, 1.0))
			chest += hip_drop
			head += hip_drop
			sh_l += hip_drop
			sh_r += hip_drop
			hand_l += hip_drop
			hand_r += hip_drop
		var sweep := Vector3(0.14, -0.22 * air, -0.08) * brace
		hand_l = sh_l + (hand_l + tb * sweep - sh_l).limit_length(reach_cap)
		hand_r = sh_r + (hand_r + tb * Vector3(-sweep.x, sweep.y, sweep.z) - sh_r).limit_length(reach_cap)
	_seg(m.shin_l, ankle_l, knee_l)
	_seg(m.shin_r, ankle_r, knee_r)
	_seg(m.thigh_l, knee_l, hip_l)
	_seg(m.thigh_r, knee_r, hip_r)
	var elbow_l := _two_bone(sh_l, hand_l, UPPER_ARM, FOREARM, _elbow_dir_l)
	var elbow_r := _two_bone(sh_r, hand_r, UPPER_ARM, FOREARM, _elbow_dir_r)

	var torso_basis := _bone_y_basis(hip + spine * 0.04, chest, side_v)
	var torso_frame := Transform3D(torso_basis, (hip + spine * 0.04 + chest) * 0.5)
	m.torso.transform = torso_frame
	_seg(m.pelvis, hip_r + Vector3(0, 0.03, 0), hip_l + Vector3(0, 0.03, 0), Vector3.UP)
	# Look around while standing; otherwise the head yaw drivers apply.
	var look := (0.45 * sin(it * 0.31) + 0.2 * sin(it * 0.83 + 1.3)) * still
	look -= 0.42 * antic * _rail_antic_side
	var hb := Basis(spine.normalized(), _head_yaw * (1.0 - grip) + look)
	var face := hb * (tb * Vector3(0, 0, 1))
	# The eyes stay level: the neck undoes most of the torso's roll.
	var head_side := Basis(face.normalized(), -roll * 0.75) * (hb * side_v)
	head += _sway * 0.12
	_place_head(head, face, head_side)
	_seg(m.uarm_l, sh_l, elbow_l)
	_seg(m.uarm_r, sh_r, elbow_r)
	_seg(m.farm_l, elbow_l, hand_l)
	_seg(m.farm_r, elbow_r, hand_r)
	m.hand_l.position = hand_l
	m.hand_r.position = hand_r

	var pd_l := Vector3(0.10, -0.58, -0.80).lerp(Vector3(0.06, 0.28, -1.0), tuck).normalized()
	var pd_r := Vector3(-0.10, -0.58, -0.80).lerp(Vector3(-0.06, 0.28, -1.0), tuck).normalized()
	if air > 0.0:
		# Poles angle back past the hips, tips out of the way of the skis.
		pd_l = pd_l.lerp(Vector3(0.28, -0.42, -0.86), 0.8 * air).normalized()
		pd_r = pd_r.lerp(Vector3(-0.28, -0.42, -0.86), 0.8 * air).normalized()
	# Loading a pop: the poles trail back behind the boots.
	var pl := _coil_w * (1.0 - air)
	if pl > 0.0:
		pd_l = pd_l.lerp(Vector3(0.16, -0.24, -0.95), pl).normalized()
		pd_r = pd_r.lerp(Vector3(-0.16, -0.24, -0.95), pl).normalized()
	pd_l = tb * pd_l
	pd_r = tb * pd_r
	# Absorbing a landing, the poles sweep back clear of the knees.
	if _land_w > 0.0:
		var cw := smoothstep(0.0, 0.6, _land_w)
		pd_l = pd_l.lerp(Vector3(0.18, -0.3, -0.94), cw).normalized()
		pd_r = pd_r.lerp(Vector3(-0.18, -0.3, -0.94), cw).normalized()
	# Standing: poles planted upright beside the skis.
	if still > 0.0:
		pd_l = pd_l.lerp((Vector3(0.48, 0.0, 0.55) - hand_l).normalized(), still).normalized()
		pd_r = pd_r.lerp((Vector3(-0.48, 0.0, 0.55) - hand_r).normalized(), still).normalized()
	# Double pole: tips planted by the boots through the push, then swung
	# forward low for the next stroke.
	if push > 0.0:
		var u := _push_ph
		var tip_z := 0.15 - 0.9 * smoothstep(0.0, 0.4, u)
		var planted := 1.0 - smoothstep(0.4, 0.55, u)
		var swing_l := Vector3(0.12, -0.55, -0.8).lerp(Vector3(0.08, -0.85, 0.5), smoothstep(0.55, 1.0, u)).normalized()
		var dl := (Vector3(0.34, 0.0, tip_z) - hand_l).normalized().lerp(swing_l, 1.0 - planted).normalized()
		var dr := (Vector3(-0.34, 0.0, tip_z) - hand_r).normalized().lerp(Vector3(-swing_l.x, swing_l.y, swing_l.z), 1.0 - planted).normalized()
		pd_l = pd_l.lerp(dl, push).normalized()
		pd_r = pd_r.lerp(dr, push).normalized()
	# The simulation still seeds crashes from the original pole aim.
	if plant != Vector3.ZERO and mode == PosePass.CRASH:
		var tip := Vector3(_plant_side * 0.48, 0.0, 1.2)
		if _plant_fixed:
			tip = (global_transform * pivot.transform).affine_inverse() * _plant_pt
		var aim := smoothstep(0.05, 0.35, _plant_t) * (1.0 - smoothstep(0.55, 0.9, _plant_t))
		if _plant_side > 0.0:
			pd_l = pd_l.lerp((tip - hand_l).normalized(), aim).normalized()
		else:
			pd_r = pd_r.lerp((tip - hand_r).normalized(), aim).normalized()
	if cheer > 0.0:
		pd_l = pd_l.slerp(Vector3(0.45, 0.85, -0.25).normalized(), cheer)
		pd_r = pd_r.slerp(Vector3(-0.45, 0.85, -0.25).normalized(), cheer)
	# Loose poles swing with the hands' follow-through, tips furthest.
	if sway.length() > 0.0001:
		pd_l = (pd_l + sway * 1.4 * (1.0 - still)).normalized()
		pd_r = (pd_r + sway * 1.4 * (1.0 - still)).normalized()
	# Holding a grab, both poles stream back along the skis instead of hanging.
	if grip > 0.0:
		var back := (lower * Vector3(0, lerpf(-0.25, -0.04, settle), -1)).normalized()
		pd_l = pd_l.lerp((back + Vector3(0.18, 0.0, 0.0)).normalized(), grip).normalized()
		pd_r = pd_r.lerp((back + Vector3(-0.18, 0.0, 0.0)).normalized(), grip).normalized()
	if mode != PosePass.CRASH and _plant_swing > 0.0:
		if _plant_side > 0.0:
			pd_l = _plant_arc(hand_l, pd_l, 1.0)
		else:
			pd_r = _plant_arc(hand_r, pd_r, -1.0)
	if mode != PosePass.CRASH and grounded and speed > 1.0:
		var clearance := smoothstep(1.0, 3.0, speed)
		pd_l = _clear_pole(hand_l, pd_l, clearance)
		pd_r = _clear_pole(hand_r, pd_r, clearance)
	_seg(m.pole_l, hand_l - pd_l * 0.06, hand_l + pd_l * (POLE_LEN - 0.06))
	_seg(m.pole_r, hand_r - pd_r * 0.06, hand_r + pd_r * (POLE_LEN - 0.06))
	_seg(m.basket_l, hand_l + pd_l * 1.0, hand_l + pd_l * 1.01)
	_seg(m.basket_r, hand_r + pd_r * 1.0, hand_r + pd_r * 1.01)

	# joints in body space (children of `body`), used to seed the ragdoll
	var to_body := Transform3D.IDENTITY
	joints = {
		"head": to_body * head, "chest": to_body * chest, "pelvis": to_body * hip,
		"sh_l": to_body * sh_l, "sh_r": to_body * sh_r, "el_l": to_body * elbow_l,
		"el_r": to_body * elbow_r, "hand_l": to_body * hand_l, "hand_r": to_body * hand_r,
		"hip_l": to_body * hip_l, "hip_r": to_body * hip_r, "knee_l": to_body * knee_l,
		"knee_r": to_body * knee_r, "ankle_l": to_body * ankle_l, "ankle_r": to_body * ankle_r,
		"toe_l": to_body * (lf + Vector3(0, 0.03, 0.8)), "toe_r": to_body * (rf + Vector3(0, 0.03, 0.8)),
		"tip_l": ski_l.transform * Vector3(0, 0.03, SKI_FRONT), "tip_r": ski_r.transform * Vector3(0, 0.03, SKI_FRONT),
		"tail_l": ski_l.transform * Vector3(0, 0.03, -SKI_BACK), "tail_r": ski_r.transform * Vector3(0, 0.03, -SKI_BACK),
		"pole_l": hand_l + pd_l * (POLE_LEN - 0.06), "pole_r": hand_r + pd_r * (POLE_LEN - 0.06),
	}

	# Renderer-agnostic rig pose in body space.
	# Articulated spine: the pelvis takes the roll, part of the twist and a
	# partial hip hinge; the chest keeps the torso frame; the spine bones ease
	# between them along a gently bowed curve so folds read as a back, not a
	# rigid plank. Clavicles follow the shoulder points.
	var pelvis_pitch := 0.16 + 0.35 * clampf(pitch - 0.30, 0.0, 1.4)
	var pelvis_roll := roll * 0.65
	var pelvis_yaw := body_twist_angle * 0.38 + _shift * 0.5
	var pyaw := Basis(Vector3.UP, pelvis_yaw)
	var pelvis_up := pyaw * (Vector3(0.0, cos(pelvis_pitch), sin(pelvis_pitch)).rotated(Vector3(0, 0, 1), pelvis_roll))
	var pelvis_side := pyaw * (Vector3(1.0, 0.0, 0.0).rotated(Vector3(0, 0, 1), pelvis_roll))
	var pelvis_basis := _bone_y_basis(Vector3.ZERO, pelvis_up, pelvis_side)
	var flex := clampf((pitch - 0.35) / 0.90, 0.0, 1.0)
	var bow := -0.032 * flex * (1.0 - 0.25 * grip) - 0.006 * grip + 0.012 * ext \
		+ 0.008 * cheer + 0.006 * air * (1.0 - grip)
	var sp_ctrl := (hip + chest) * 0.5 + torso_basis.z * (bow * 2.0)
	var sp1_pos := hip.lerp(sp_ctrl, 1.0 / 3.0).lerp(sp_ctrl.lerp(chest, 1.0 / 3.0), 1.0 / 3.0)
	var sp2_pos := hip.lerp(sp_ctrl, 2.0 / 3.0).lerp(sp_ctrl.lerp(chest, 2.0 / 3.0), 2.0 / 3.0)
	var qp := Quaternion(pelvis_basis)
	var qc := Quaternion(torso_basis)
	var sp1_basis := Basis(qp.slerp(qc, 1.0 / 3.0))
	var sp2_basis := Basis(qp.slerp(qc, 2.0 / 3.0))
	var clav_l := chest + torso_basis * Vector3(0.045, -0.02, 0.0)
	var clav_r := chest + torso_basis * Vector3(-0.045, -0.02, 0.0)
	var hf := face.normalized()
	var hup := hf.cross(head_side).normalized()
	var head_basis := Basis(head_side.normalized(), hup, hf).orthonormalized()
	var neck_q := Quaternion(torso_basis).slerp(Quaternion(head_basis), 0.35)
	rig_pose = {
		"pelvis": Transform3D(pelvis_basis, hip),
		"spine_01": Transform3D(sp1_basis, sp1_pos),
		"spine_02": Transform3D(sp2_basis, sp2_pos),
		"chest": Transform3D(torso_basis, chest),
		"neck": Transform3D(Basis(neck_q), chest.lerp(head, 0.3)),
		"head": Transform3D(head_basis, head),
		"clavicle_l": Transform3D(_bone_y_basis(clav_l, sh_l, torso_basis.z), clav_l),
		"clavicle_r": Transform3D(_bone_y_basis(clav_r, sh_r, torso_basis.z), clav_r),
		"upperarm_l": Transform3D(_bone_y_basis(sh_l, elbow_l, _elbow_dir_l), sh_l),
		"forearm_l": Transform3D(_bone_y_basis(elbow_l, hand_l, _elbow_dir_l), elbow_l),
		"upperarm_r": Transform3D(_bone_y_basis(sh_r, elbow_r, _elbow_dir_r), sh_r),
		"forearm_r": Transform3D(_bone_y_basis(elbow_r, hand_r, _elbow_dir_r), elbow_r),
		"thigh_l": Transform3D(_bone_y_basis(hip_l, knee_l), hip_l),
		"shin_l": Transform3D(_bone_y_basis(knee_l, ankle_l), knee_l),
		"thigh_r": Transform3D(_bone_y_basis(hip_r, knee_r), hip_r),
		"shin_r": Transform3D(_bone_y_basis(knee_r, ankle_r), knee_r),
	}
	_apply_rig_pose()


func _place_head(head: Vector3, facing: Vector3, side_v: Vector3) -> void:
	var f := facing.normalized()
	var up := f.cross(side_v).normalized()
	var basis := Basis(side_v.normalized(), up, f).orthonormalized()
	m.head.transform = Transform3D(basis, head)
	m.helmet.transform = Transform3D(basis, head + basis * Vector3(0, 0.025, -0.01))


func _visual_ragdoll(alpha: float) -> void:
	# The ragdoll lives in world space; this node sits at the origin with
	# identity pivot/body so part transforms are world transforms. Positions
	# are interpolated between fixed physics steps for smooth motion.
	global_transform = Transform3D.IDENTITY
	pivot.transform = Transform3D.IDENTITY
	body.transform = Transform3D.IDENTITY
	var a := clampf(rag_acc / RAG_DT + alpha * 0.5, 0.0, 1.0)
	var p := PackedVector3Array()
	p.resize(R_COUNT)
	for k in R_COUNT:
		p[k] = rag_last[k].lerp(rag_p[k], a)
	var side := (p[R_SH_L] - p[R_SH_R]).normalized()
	var up := (p[R_CHEST] - p[R_PELVIS]).normalized()
	var facing := side.cross(up).normalized()
	var torso_b := _bone_y_basis(p[R_PELVIS] + up * 0.04, p[R_CHEST], side)
	var torso_xf := Transform3D(Basis(torso_b.x * 1.25, torso_b.y, torso_b.z * 0.85),
		(p[R_PELVIS] + up * 0.04 + p[R_CHEST]) * 0.5)
	m.torso.transform = torso_xf
	_seg(m.pelvis, p[R_HIP_R], p[R_HIP_L], up)
	_seg(m.thigh_l, p[R_KNEE_L], p[R_HIP_L], side)
	_seg(m.thigh_r, p[R_KNEE_R], p[R_HIP_R], side)
	_seg(m.shin_l, p[R_ANK_L], p[R_KNEE_L], side)
	_seg(m.shin_r, p[R_ANK_R], p[R_KNEE_R], side)
	_seg(m.uarm_l, p[R_SH_L], p[R_EL_L], facing)
	_seg(m.uarm_r, p[R_SH_R], p[R_EL_R], facing)
	_seg(m.farm_l, p[R_EL_L], p[R_HAND_L], facing)
	_seg(m.farm_r, p[R_EL_R], p[R_HAND_R], facing)
	m.hand_l.position = p[R_HAND_L]
	m.hand_r.position = p[R_HAND_R]
	var neck_up := (p[R_HEAD] - p[R_CHEST]).normalized()
	var head_f := side.cross(neck_up)
	_place_head(p[R_HEAD], head_f.normalized() if head_f.length() > 0.01 else facing, side)
	rig_pose = _ragdoll_rig_pose(p, side, up, facing)
	_apply_rig_pose()

	for s in 2:
		var tip: Vector3 = p[R_TIP_L + s]
		var tail: Vector3 = p[R_TAIL_L + s]
		var ank: Vector3 = p[R_ANK_L + s]
		var knee: Vector3 = p[R_KNEE_L + s]
		var z := (tip - tail).normalized()
		var shin := (knee - ank).normalized()
		var su: Vector3 = _ski_up[s]
		if not ski_free[s]:
			su = shin
		su = su - z * su.dot(z)
		if su.length() < 0.01:
			su = Vector3.UP - z * z.y
		su = su.normalized()
		_ski_up[s] = su
		var ski := ski_l if s == 0 else ski_r
		var mid := (tip + tail) * 0.5
		ski.transform = Transform3D(Basis(su.cross(z).normalized(), su, z), mid - z * ((SKI_FRONT - SKI_BACK) * 0.5) - su * 0.03)
		var bootn := boot_l if s == 0 else boot_r
		if ski_free[s]:
			var bz := facing - shin * facing.dot(shin)
			bz = bz.normalized() if bz.length() > 0.01 else z
			bootn.transform = Transform3D(Basis(shin.cross(bz).normalized(), shin, bz), ank - shin * 0.2)
		else:
			bootn.transform = ski.transform

	for s in 2:
		var hand: Vector3 = p[R_HAND_L + s]
		var ptip: Vector3 = p[R_POLE_L + s]
		var dirp := (ptip - hand).normalized()
		_seg(m.pole_l if s == 0 else m.pole_r, hand - dirp * 0.06, ptip)
		_seg(m.basket_l if s == 0 else m.basket_r, ptip - dirp * 0.12, ptip - dirp * 0.11)
		# Keep the joint dictionary in sync with the ragdoll rig pose (world
		# space, like rig_pose while crashed) for overlays and pose checks.
	joints = {
		"head": p[R_HEAD], "chest": p[R_CHEST], "pelvis": p[R_PELVIS],
		"sh_l": p[R_SH_L], "sh_r": p[R_SH_R], "el_l": p[R_EL_L], "el_r": p[R_EL_R],
		"hand_l": p[R_HAND_L], "hand_r": p[R_HAND_R],
		"hip_l": p[R_HIP_L], "hip_r": p[R_HIP_R], "knee_l": p[R_KNEE_L], "knee_r": p[R_KNEE_R],
		"ankle_l": p[R_ANK_L], "ankle_r": p[R_ANK_R],
		"toe_l": p[R_TIP_L], "toe_r": p[R_TIP_R],
		"tip_l": ski_l.transform * Vector3(0, 0.03, SKI_FRONT),
		"tip_r": ski_r.transform * Vector3(0, 0.03, SKI_FRONT),
		"tail_l": ski_l.transform * Vector3(0, 0.03, -SKI_BACK),
		"tail_r": ski_r.transform * Vector3(0, 0.03, -SKI_BACK),
		"pole_l": p[R_POLE_L], "pole_r": p[R_POLE_R],
	}

	# snow sprays off whatever is sliding fastest
	var amt := clampf((_slide_v - 2.0) / 10.0, 0.0, 0.4)
	spray.global_position = _slide_pt
	spray.amount_ratio = amt
	spray.emitting = amt > 0.03 and not rag_asleep


## Rig pose for the ragdoll renderer: bones follow the Verlet particles.
func _ragdoll_rig_pose(p: PackedVector3Array, side: Vector3, up: Vector3, facing: Vector3) -> Dictionary:
	var x := side
	var y := up - x * up.dot(x)
	if y.length() < 0.01:
		y = up
	y = y.normalized()
	var z := facing
	z = z - x * z.dot(x) - y * z.dot(y)
	z = z.normalized() if z.length() > 0.01 else x.cross(y).normalized()
	var sb := Basis(x, y, z).orthonormalized()
	var pelvis := p[R_PELVIS]
	var chest := p[R_CHEST]
	var head := p[R_HEAD]
	var hf := facing
	var hb := Basis(side, hf.cross(side).normalized(), hf).orthonormalized()
	var neck_q := Quaternion(sb).slerp(Quaternion(hb), 0.4)
	var rp := {
		"pelvis": Transform3D(sb, pelvis),
		"spine_01": Transform3D(sb, pelvis.lerp(chest, 1.0 / 3.0)),
		"spine_02": Transform3D(sb, pelvis.lerp(chest, 2.0 / 3.0)),
		"chest": Transform3D(sb, chest),
		"neck": Transform3D(Basis(neck_q), chest.lerp(head, 0.3)),
		"head": Transform3D(hb, head),
		"clavicle_l": Transform3D(sb, chest + sb * Vector3(0.05, -0.02, 0.0)),
		"clavicle_r": Transform3D(sb, chest + sb * Vector3(-0.05, -0.02, 0.0)),
	}
	for s in [[0, "_l"], [1, "_r"]]:
		var si: int = s[0]
		var suf: String = s[1]
		var sh := p[R_SH_L + si]
		var el := p[R_EL_L + si]
		var hand := p[R_HAND_L + si]
		rp["upperarm" + suf] = Transform3D(_bone_y_basis(sh, el), sh)
		rp["forearm" + suf] = Transform3D(_bone_y_basis(el, hand), el)
		var hip := p[R_HIP_L + si]
		var knee := p[R_KNEE_L + si]
		var ank := p[R_ANK_L + si]
		rp["thigh" + suf] = Transform3D(_bone_y_basis(hip, knee), hip)
		rp["shin" + suf] = Transform3D(_bone_y_basis(knee, ank), knee)
	return rp


# ================================================================= model ==

func _mat(col: Color, rough: float, metal := 0.0, clearcoat := 0.0) -> StandardMaterial3D:
	var mt := StandardMaterial3D.new()
	mt.albedo_color = col
	mt.roughness = rough
	mt.metallic = metal
	if clearcoat > 0.0:
		mt.clearcoat_enabled = true
		mt.clearcoat = clearcoat
		mt.clearcoat_roughness = 0.15
	return mt


func _part(key: String, mesh: Mesh, mat: Material, parent: Node3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	parent.add_child(mi)
	m[key] = mi
	return mi


func _capsule(r: float, len: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = len + r * 2.0
	c.radial_segments = 16
	c.rings = 6
	return c


## Outward-oriented triangle indices for a loft.
func _tri(verts: PackedVector3Array, a: int, b: int, c: int, ref: Vector3) -> PackedInt32Array:
	var n := (verts[b] - verts[a]).cross(verts[c] - verts[a])
	if n.dot(ref) < 0.0:
		return PackedInt32Array([a, c, b])
	return PackedInt32Array([a, b, c])


## Closed lofted mesh from rings [y, rx, rz] ordered bottom to top. A zero
## radius makes a shared pole vertex. Cross-sections are superellipses of the
## given power (2 = ellipse, higher = flatter faces / boxier garment).
func _loft_mesh(rings: Array, sides := 16, power := 2.0, race_shell := false) -> ArrayMesh:
	var verts := PackedVector3Array()
	var ring_start := PackedInt32Array()
	var ring_count := PackedInt32Array()
	for ring in rings:
		var y := float(ring[0])
		var rx := float(ring[1])
		var rz := float(ring[2])
		ring_start.append(verts.size())
		if rx <= 0.00001 or rz <= 0.00001:
			verts.append(Vector3(0.0, y, 0.0))
			ring_count.append(1)
			continue
		ring_count.append(sides)
		for i in sides:
			var th := TAU * float(i) / float(sides)
			var c := cos(th)
			var s := sin(th)
			verts.append(Vector3(
				rx * signf(c) * pow(absf(c), 2.0 / power),
				y,
				rz * signf(s) * pow(absf(s), 2.0 / power)))
	var faces := PackedInt32Array()
	var nr := rings.size()
	for r in nr - 1:
		var a0 := ring_start[r]
		var n0 := ring_count[r]
		var b0 := ring_start[r + 1]
		var n1 := ring_count[r + 1]
		if n0 == 1 and n1 == 1:
			continue
		if n0 == 1:
			for i in n1:
				faces.append_array(_tri(verts, a0, b0 + i, b0 + (i + 1) % n1, Vector3(0.0, -1.0, 0.0)))
		elif n1 == 1:
			for i in n0:
				faces.append_array(_tri(verts, a0 + i, a0 + (i + 1) % n0, b0, Vector3(0.0, 1.0, 0.0)))
		else:
			for i in n0:
				var j := (i + 1) % n0
				var va := verts[a0 + i]
				var vc := verts[b0 + i]
				var ref := Vector3(va.x, 0.0, va.z) + Vector3(vc.x, 0.0, vc.z)
				if ref.length_squared() < 1e-10:
					ref = Vector3(0.0, 1.0 if float(rings[r][0]) > 0.0 else -1.0, 0.0)
				faces.append_array(_tri(verts, a0 + i, a0 + j, b0 + i, ref))
				faces.append_array(_tri(verts, a0 + j, b0 + j, b0 + i, ref))
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	for i in faces.size() / 3:
		var ia := faces[i * 3]
		var ib := faces[i * 3 + 1]
		var ic := faces[i * 3 + 2]
		var n := (verts[ib] - verts[ia]).cross(verts[ic] - verts[ia])
		normals[ia] += n
		normals[ib] += n
		normals[ic] += n
	for i in normals.size():
		var n := normals[i]
		normals[i] = n.normalized() if n.length_squared() > 1e-12 else Vector3.UP
	# Godot front faces use clockwise winding, opposite of our outward cross
	# product; flip each triangle for drawing while keeping outward normals.
	var draw_faces := PackedInt32Array()
	draw_faces.resize(faces.size())
	for i in faces.size() / 3:
		draw_faces[i * 3] = faces[i * 3]
		draw_faces[i * 3 + 1] = faces[i * 3 + 2]
		draw_faces[i * 3 + 2] = faces[i * 3 + 1]
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = draw_faces
	if race_shell:
		RiderGear.add_shell_uvs(arrays, 0.0)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Tapered capsule along Y, centred on the origin: radius r0 at the bottom
## joint, r1 at the top, with rounded caps overlapping the joints.
func _limb_mesh(r0: float, r1: float, length: float, sides := 14, cap := 4) -> ArrayMesh:
	var rings := []
	rings.append([-length * 0.5 - r0, 0.0, 0.0])
	for k in range(1, cap + 1):
		var a := float(k) / float(cap) * PI * 0.5
		var r := r0 * sin(a)
		rings.append([-length * 0.5 - r0 * cos(a), r, r])
	for t in [0.25, 0.5, 0.75]:
		var r := lerpf(r0, r1, t)
		rings.append([-length * 0.5 + length * t, r, r])
	for k in range(1, cap + 1):
		var a := float(k) / float(cap) * PI * 0.5
		var r := r1 * cos(a)
		rings.append([length * 0.5 + r1 * sin(a), r, r])
	return _loft_mesh(rings, sides, 2.0)


## Lofted technical jacket profile [offset along spine, rx, rz]: flared hem,
## tapered waist, broad shoulders and a raised collar, slightly flattened
## front/back so the printed number stays legible in chase view.
const JACKET_RINGS := [
	[-0.392, 0.0, 0.0],
	[-0.385, 0.178, 0.124],
	[-0.352, 0.206, 0.143],
	[-0.25, 0.192, 0.133],
	[-0.12, 0.181, 0.126],
	[0.02, 0.196, 0.136],
	[0.15, 0.222, 0.146],
	[0.245, 0.233, 0.140],
	[0.31, 0.160, 0.118],
	[0.358, 0.104, 0.096],
	[0.378, 0.098, 0.092],
	[0.392, 0.0, 0.0],
]


func _jacket_mesh() -> ArrayMesh:
	return _loft_mesh(JACKET_RINGS, 22, 2.6, true)


# ================================================================== rig ==

## +Y along a -> b, +X along the hint projected off the bone (same frame
## convention as _seg), so skinned rest geometry and posed limbs agree.
func _bone_y_basis(a: Vector3, b: Vector3, hint := Vector3.RIGHT) -> Basis:
	var y := b - a
	if y.length() < 0.0001:
		return Basis.IDENTITY
	y = y.normalized()
	var x := hint - y * hint.dot(y)
	if x.length() < 0.01:
		x = Vector3.FORWARD - y * Vector3.FORWARD.dot(y)
	x = x.normalized()
	return Basis(x, y, x.cross(y))


## Upright bind pose for the 16-bone rig, in body space. Legs and spine are
## straight so the skinning rest transforms are trivial and bone lengths match
## the pose solver (THIGH, SHIN, UPPER_ARM, FOREARM, 0.5 m torso).
func _rig_rest_globals() -> Dictionary:
	var rest := {}
	rest["pelvis"] = Transform3D(Basis.IDENTITY, Vector3(0.0, RIG_PELVIS_Y, 0.0))
	rest["spine_01"] = Transform3D(Basis.IDENTITY, Vector3(0.0, RIG_PELVIS_Y + RIG_SPINE_LEN / 3.0, 0.0))
	rest["spine_02"] = Transform3D(Basis.IDENTITY, Vector3(0.0, RIG_PELVIS_Y + RIG_SPINE_LEN * 2.0 / 3.0, 0.0))
	var chest_y := RIG_PELVIS_Y + RIG_SPINE_LEN
	rest["chest"] = Transform3D(Basis.IDENTITY, Vector3(0.0, chest_y, 0.0))
	rest["neck"] = Transform3D(Basis.IDENTITY, Vector3(0.0, chest_y + 0.06, 0.0))
	rest["head"] = Transform3D(Basis.IDENTITY, Vector3(0.0, chest_y + 0.20, 0.0))
	rest["clavicle_l"] = Transform3D(Basis.IDENTITY, Vector3(0.05, chest_y - 0.02, 0.0))
	rest["clavicle_r"] = Transform3D(Basis.IDENTITY, Vector3(-0.05, chest_y - 0.02, 0.0))
	for side in [[1.0, "_l"], [-1.0, "_r"]]:
		var sgn: float = side[0]
		var suf: String = side[1]
		var sh := Vector3(0.2 * sgn, chest_y - 0.05, 0.0)
		var el := sh + Vector3(0.18 * sgn, -1.0, 0.12).normalized() * UPPER_ARM
		var wr := el + Vector3(0.06 * sgn, -1.0, 0.20).normalized() * FOREARM
		rest["upperarm" + suf] = Transform3D(_bone_y_basis(sh, el), sh)
		rest["forearm" + suf] = Transform3D(_bone_y_basis(el, wr), el)
		var hip := Vector3(0.1 * sgn, RIG_PELVIS_Y - 0.03, 0.0)
		var knee := hip + Vector3(0.0, -THIGH, 0.0)
		var ankle := knee + Vector3(0.0, -SHIN, 0.0)
		rest["thigh" + suf] = Transform3D(_bone_y_basis(hip, knee), hip)
		rest["shin" + suf] = Transform3D(_bone_y_basis(knee, ankle), knee)
	return rest


## Skin weights along the torso: pelvis -> spine_01 -> spine_02 -> chest.
func _torso_weights(y: float) -> Array:
	var s1 := RIG_PELVIS_Y + RIG_SPINE_LEN / 3.0
	var s2 := RIG_PELVIS_Y + RIG_SPINE_LEN * 2.0 / 3.0
	var ch := RIG_PELVIS_Y + RIG_SPINE_LEN
	var top := ch - 0.0667  # finish blending into the chest before the shoulders
	if y <= RIG_PELVIS_Y:
		return [[0, 1.0]]
	if y < s1:
		var t := (y - RIG_PELVIS_Y) / (s1 - RIG_PELVIS_Y)
		return [[0, 1.0 - t], [1, t]]
	if y < s2:
		var t := (y - s1) / (s2 - s1)
		return [[1, 1.0 - t], [2, t]]
	if y < top:
		var t := (y - s2) / (top - s2)
		return [[2, 1.0 - t], [3, t]]
	return [[3, 1.0]]


## Skin weights along a leg: thigh above the knee blend, shin below it.
func _leg_weights(y: float, thigh_bone: int, shin_bone: int) -> Array:
	var knee_y := RIG_PELVIS_Y - 0.03 - THIGH
	var lo := knee_y - 0.07
	var hi := knee_y + 0.07
	if y >= hi:
		return [[thigh_bone, 1.0]]
	if y <= lo:
		return [[shin_bone, 1.0]]
	var t := (y - lo) / (hi - lo)
	return [[thigh_bone, t], [shin_bone, 1.0 - t]]


## Loft a skinned surface from rings. Each ring is
## [center: Vector3, x_axis: Vector3, z_axis: Vector3, rx, rz, power, weights]
## where weights is [[bone_index, weight], ...]. A ring with zero radius is a
## shared pole vertex. Returns vertices, normals, indices and bone/weight
## arrays ready for ArrayMesh surface creation.
func _skinned_loft(rings: Array, sides: int) -> Dictionary:
	var verts := PackedVector3Array()
	var ring_start := PackedInt32Array()
	var ring_count := PackedInt32Array()
	var vert_weights: Array = []
	for ring in rings:
		var c: Vector3 = ring[0]
		var ax: Vector3 = ring[1]
		var az: Vector3 = ring[2]
		var rx := float(ring[3])
		var rz := float(ring[4])
		var power := float(ring[5])
		var w: Array = ring[6]
		ring_start.append(verts.size())
		if rx <= 0.00001 or rz <= 0.00001:
			verts.append(c)
			vert_weights.append(w)
			ring_count.append(1)
			continue
		ring_count.append(sides)
		for i in sides:
			var th := TAU * float(i) / float(sides)
			var co := cos(th)
			var si := sin(th)
			var px := rx * signf(co) * pow(absf(co), 2.0 / power)
			var pz := rz * signf(si) * pow(absf(si), 2.0 / power)
			verts.append(c + ax * px + az * pz)
			vert_weights.append(w)
	var faces := PackedInt32Array()
	var nr := rings.size()
	for r in nr - 1:
		var a0 := ring_start[r]
		var n0 := ring_count[r]
		var b0 := ring_start[r + 1]
		var n1 := ring_count[r + 1]
		if n0 == 1 and n1 == 1:
			continue
		if n0 == 1:
			for i in n1:
				faces.append_array(_tri(verts, a0, b0 + i, b0 + (i + 1) % n1, Vector3(0.0, -1.0, 0.0)))
		elif n1 == 1:
			for i in n0:
				faces.append_array(_tri(verts, a0 + i, a0 + (i + 1) % n0, b0, Vector3(0.0, 1.0, 0.0)))
		else:
			for i in n0:
				var j := (i + 1) % n0
				var va := verts[a0 + i]
				var vc := verts[b0 + i]
				var cc: Vector3 = rings[r][0]
				var ref := (va - cc) + (vc - cc)
				if ref.length_squared() < 1e-10:
					ref = Vector3(0.0, 1.0 if float(rings[r][0].y) > float(rings[nr - 1][0].y) else -1.0, 0.0)
				faces.append_array(_tri(verts, a0 + i, a0 + j, b0 + i, ref))
				faces.append_array(_tri(verts, a0 + j, b0 + j, b0 + i, ref))
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	for i in faces.size() / 3:
		var ia := faces[i * 3]
		var ib := faces[i * 3 + 1]
		var ic := faces[i * 3 + 2]
		var n := (verts[ib] - verts[ia]).cross(verts[ic] - verts[ia])
		normals[ia] += n
		normals[ib] += n
		normals[ic] += n
	for i in normals.size():
		var n := normals[i]
		normals[i] = n.normalized() if n.length_squared() > 1e-12 else Vector3.UP
	var draw_faces := PackedInt32Array()
	draw_faces.resize(faces.size())
	for i in faces.size() / 3:
		draw_faces[i * 3] = faces[i * 3]
		draw_faces[i * 3 + 1] = faces[i * 3 + 2]
		draw_faces[i * 3 + 2] = faces[i * 3 + 1]
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	bones.resize(verts.size() * 4)
	weights.resize(verts.size() * 4)
	for v in verts.size():
		var wl: Array = vert_weights[v]
		for j in mini(wl.size(), 4):
			bones[v * 4 + j] = int(wl[j][0])
			weights[v * 4 + j] = float(wl[j][1])
	return {"verts": verts, "normals": normals, "indices": draw_faces, "bones": bones, "weights": weights}


func _skinned_array_mesh(data: Dictionary, race_shell := false) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = data.verts
	arrays[Mesh.ARRAY_NORMAL] = data.normals
	arrays[Mesh.ARRAY_INDEX] = data.indices
	arrays[Mesh.ARRAY_BONES] = data.bones
	arrays[Mesh.ARRAY_WEIGHTS] = data.weights
	if race_shell:
		RiderGear.add_shell_uvs(arrays, RIG_PELVIS_Y + 0.27)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Skinned technical jacket in bind-pose space, centred at pelvis + 0.27 m
## along the spine to match the segmented jacket's placement.
func _rig_jacket_data() -> Dictionary:
	var center_y := RIG_PELVIS_Y + 0.27
	var rings := []
	for ring in JACKET_RINGS:
		var dy := float(ring[0])
		var rx := float(ring[1])
		var rz := float(ring[2])
		rings.append([
			Vector3(0.0, center_y + dy, 0.0), Vector3.RIGHT, Vector3.BACK,
			rx, rz, 2.6, _torso_weights(center_y + dy),
		])
	return _skinned_loft(rings, 22)


## Skinned pants leg: one continuous loft from under the jacket hem, through
## the knee blend, into the boot cuff.
const RIG_LEG_RINGS := [
	[1.18, 0.0], [1.16, 0.082], [1.15, 0.090], [1.09, 0.094], [1.00, 0.090],
	[0.90, 0.085], [0.80, 0.081], [0.70, 0.077], [0.63, 0.075], [0.56, 0.072],
	[0.46, 0.068], [0.36, 0.065], [0.26, 0.061], [0.17, 0.060], [0.12, 0.059],
	[0.10, 0.055], [0.09, 0.0],
]


func _rig_leg_data(sgn: float, thigh_bone: int, shin_bone: int) -> Dictionary:
	var cx := 0.1 * sgn
	var rings := []
	for entry in RIG_LEG_RINGS:
		var y := float(entry[0])
		var r := float(entry[1])
		rings.append([
			Vector3(cx, y, 0.0), Vector3.RIGHT, Vector3.BACK,
			r, r, 2.0, _leg_weights(y, thigh_bone, shin_bone),
		])
	return _skinned_loft(rings, 14)


func _rig_make_instance(mesh: ArrayMesh, skin: Skin, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	body.add_child(mi)
	mi.skin = skin
	mi.skeleton = mi.get_path_to(_rig_skeleton)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_rig_meshes.append(mi)
	return mi


func _build_rig(jacket_mat: Material, pants_mat: Material) -> void:
	_rig_rest = _rig_rest_globals()
	_rig_skeleton = Skeleton3D.new()
	_rig_skeleton.name = "RigSkeleton"
	body.add_child(_rig_skeleton)
	for i in RIG_BONES.size():
		_rig_skeleton.add_bone(RIG_BONES[i][0])
		_rig_skeleton.set_bone_parent(i, int(RIG_BONES[i][1]))
	for i in RIG_BONES.size():
		var name: String = RIG_BONES[i][0]
		var parent: int = RIG_BONES[i][1]
		var g: Transform3D = _rig_rest[name]
		var local := g
		if parent >= 0:
			local = (_rig_rest[RIG_BONES[parent][0]] as Transform3D).affine_inverse() * g
		_rig_skeleton.set_bone_rest(i, local)
	_rig_skeleton.reset_bone_poses()
	var skin := Skin.new()
	for i in RIG_BONES.size():
		var name: String = RIG_BONES[i][0]
		skin.add_bind(i, (_rig_rest[name] as Transform3D).affine_inverse())
	_rig_make_instance(_skinned_array_mesh(_rig_jacket_data(), true), skin, jacket_mat)
	_rig_make_instance(_skinned_array_mesh(_rig_leg_data(1.0, 12, 13)), skin, pants_mat)
	_rig_make_instance(_skinned_array_mesh(_rig_leg_data(-1.0, 14, 15)), skin, pants_mat)


## Drive the skeleton bones from rig_pose (body space). Local bone poses are
## derived from the desired global transforms through the parent chain.
func _apply_rig_pose() -> void:
	if rig_mode != "skeletal" or _rig_skeleton == null or rig_pose.is_empty():
		return
	var globals := {}
	for i in RIG_BONES.size():
		var name: String = RIG_BONES[i][0]
		var parent: int = RIG_BONES[i][1]
		var g: Transform3D = rig_pose.get(name, _rig_rest.get(name, Transform3D.IDENTITY))
		var local := g
		if parent >= 0:
			var pname: String = RIG_BONES[parent][0]
			local = (globals[pname] as Transform3D).affine_inverse() * g
		globals[name] = g
		_rig_skeleton.set_bone_pose(i, local)


const RiderGear = preload("res://scripts/rider_gear.gd")
const RaceShell = preload("res://art/rider/summit_27.gd")


func _build_model() -> void:
	pivot = Node3D.new()
	add_child(pivot)
	body = Node3D.new()
	pivot.add_child(body)

	var sleeve_mat := _mat(Color(0.86, 0.13, 0.05), 0.55)
	var jacket_dark := _mat(Color(0.12, 0.13, 0.17), 0.6)
	var pants := _mat(Color(0.05, 0.06, 0.09), 0.7)
	var helmet := _mat(Color.WHITE, 0.32, 0.0, 0.4)
	helmet.vertex_color_use_as_albedo = true
	var goggle := _mat(Color.WHITE, 0.14, 0.2, 0.95)
	goggle.vertex_color_use_as_albedo = true
	var glove := _mat(Color(0.04, 0.04, 0.05), 0.8)
	var hard_shell := _mat(Color.WHITE, 0.34, 0.0, 0.45)
	hard_shell.vertex_color_use_as_albedo = true
	var fabric := _mat(Color.WHITE, 0.65)
	fabric.vertex_color_use_as_albedo = true
	var jacket := RaceShell.material()
	var skin := _mat(Color(0.85, 0.62, 0.5), 0.6)
	var ski_black := _mat(Color(0.05, 0.05, 0.06), 0.4)
	var pole_m := _mat(Color.WHITE, 0.45, 0.12)
	pole_m.vertex_color_use_as_albedo = true

	# Build each mesh once. The boot must still be able to leave the ski.
	var gear := RiderGear.new()
	var ski_mesh := gear.ski()
	var boot_mesh := gear.boot()
	var band := gear.armband()
	var pole_mesh := gear.pole(POLE_LEN)
	for side in ["l", "r"]:
		var ski := Node3D.new()
		body.add_child(ski)
		_part("ski_body_" + side, ski_mesh, hard_shell, ski)
		var bootn := Node3D.new()
		body.add_child(bootn)
		_part("boot_" + side, boot_mesh, hard_shell, bootn)
		if side == "l":
			ski_l = ski
			boot_l = bootn
		else:
			ski_r = ski
			boot_r = bootn
		_part("shin_" + side, _limb_mesh(0.060, 0.076, SHIN), pants, body)
		_part("thigh_" + side, _limb_mesh(0.076, 0.094, THIGH), pants, body)
		var sleeve := _part("uarm_" + side, _limb_mesh(0.066, 0.055, UPPER_ARM), sleeve_mat, body)
		_part("band_" + side, band, fabric, sleeve)
		# Clear the red sleeve cap through the full bend of the elbow.
		_part("farm_" + side, _limb_mesh(0.060, 0.045, FOREARM), jacket_dark, body)
		var hs := SphereMesh.new()
		hs.radius = 0.055
		hs.height = 0.11
		_part("hand_" + side, hs, glove, body)
		_part("pole_" + side, pole_mesh, pole_m, body)
		var basket := CylinderMesh.new()
		basket.top_radius = 0.045
		basket.bottom_radius = 0.045
		basket.height = 0.012
		basket.radial_segments = 12
		basket.rings = 0
		_part("basket_" + side, basket, ski_black, body)

	_part("torso", _jacket_mesh(), jacket, body)
	_part("pelvis", _capsule(0.09, 0.16), pants, body)
	var head := SphereMesh.new()
	head.radius = 0.1
	head.height = 0.2
	head.radial_segments = 24
	head.rings = 12
	_part("head", head, skin, body)
	# Both curved pieces share the helmet centre; the strap used to clip into its back.
	var shell := _part("helmet", gear.helmet(), helmet, body)
	_part("goggles", gear.visor(), goggle, shell)
	var strap := CylinderMesh.new()
	strap.top_radius = 0.131
	strap.bottom_radius = 0.131
	strap.height = 0.035
	strap.radial_segments = 32
	strap.rings = 0
	_part("strap", strap, _mat(Color(0.08, 0.08, 0.1), 0.6), shell)

	for key in m:
		(m[key] as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

	_build_rig(jacket, pants)
	_rig_ready = true
	_show_rig_mode()

	# The rider and its snow effects live on render layer 2, which the dye-line
	# decals on the snow ignore.
	_set_layers(self)

	_wake = SnowWake.new()
	add_child(_wake)
	spray = _make_particles(false)
	add_child(spray)
	spray.position = Vector3(0, 0.05, -0.35)
	burst = _make_particles(true)
	burst.amount = 36
	_thin(burst, 0.55)
	add_child(burst)
	burst.top_level = true
	for p: VisualInstance3D in [spray, burst]:
		p.layers = 2
	for i in 4:
		var pf := _make_particles(true)
		pf.layers = 2
		pf.amount = 18
		pf.lifetime = 0.9
		_thin(pf, 0.5)
		(pf.process_material as ParticleProcessMaterial).initial_velocity_max = 3.0
		add_child(pf)
		pf.top_level = true
		_puffs.append(pf)


func _set_layers(n: Node) -> void:
	for c in n.get_children():
		if c is VisualInstance3D:
			(c as VisualInstance3D).layers = 2
		_set_layers(c)


## Lower a particle system's opacity so the body stays readable through it.
func _thin(p: GPUParticles3D, alpha: float) -> void:
	var pm := (p.process_material as ParticleProcessMaterial).duplicate() as ParticleProcessMaterial
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, alpha))
	grad.set_color(1, Color(1, 1, 1, 0.0))
	grad.add_point(0.2, Color(1, 1, 1, alpha * 0.8))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	pm.scale_max = 1.1
	p.process_material = pm


func _make_particles(one_shot: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 70 if one_shot else 700
	p.lifetime = 1.3 if one_shot else 1.25
	p.one_shot = one_shot
	p.explosiveness = 0.95 if one_shot else 0.0
	p.local_coords = false
	p.emitting = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-40, -20, -40), Vector3(80, 40, 80))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.6, 0.2, 0.6) if one_shot else Vector3(0.3, 0.04, 0.55)
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 70.0 if one_shot else 55.0
	pm.initial_velocity_min = 2.0 if one_shot else 1.0
	pm.initial_velocity_max = 5.0 if one_shot else 4.5
	pm.gravity = Vector3(0, -6.5, 0)
	pm.damping_min = 1.5
	pm.damping_max = 3.5
	pm.scale_min = 0.6
	pm.scale_max = 1.6 if one_shot else 1.3
	pm.inherit_velocity_ratio = 0.0 if one_shot else 0.55
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.3))
	curve.add_point(Vector2(0.3, 1.0))
	curve.add_point(Vector2(1.0, 1.8))
	var ct := CurveTexture.new()
	ct.curve = curve
	pm.scale_curve = ct
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0.9))
	grad.set_color(1, Color(1, 1, 1, 0.0))
	grad.add_point(0.15, Color(1, 1, 1, 0.75))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.32, 0.32) if not one_shot else Vector2(0.4, 0.4)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(0.97, 0.98, 1.0)
	mat.roughness = 1.0
	var dot := GradientTexture2D.new()
	dot.fill = GradientTexture2D.FILL_RADIAL
	dot.fill_from = Vector2(0.5, 0.5)
	dot.fill_to = Vector2(0.5, 0.0)
	var dg := Gradient.new()
	dg.set_color(0, Color(1, 1, 1, 1))
	dg.set_color(1, Color(1, 1, 1, 0))
	dot.gradient = dg
	dot.width = 64
	dot.height = 64
	mat.albedo_texture = dot
	quad.material = mat
	p.draw_pass_1 = quad
	return p
