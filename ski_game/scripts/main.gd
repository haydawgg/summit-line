extends Node3D
## Summit Line — world setup, modes (giant slalom / freestyle park), twin-stick
## input, trick scoring, HUD, audio, and an automation mode for screenshots.

enum State { TITLE, COUNTDOWN, RACE, FINISHED }
enum Mode { RACE, PARK }

const START_Z := -12.0
const START_YAW := 0.0
const MISS_PENALTY := 2.0
const SUBSTEP := 1.0 / 240.0
const SAVE_PATH := "user://summit_line.cfg"
const COMBO_WINDOW := 2.6
const FIRST_LINE_END_Z := 274.0  # Past the M knuckle; wait for snow contact.
const DEFAULT_SPAWN := 2
const SPAWN_SPEEDS := [0.0, 4.0, 8.0, 12.0, 16.0]
const ASSIST_NAMES := ["PRO", "NORMAL", "EASY"]
const QUALITY_NAMES := ["LOW", "MEDIUM", "HIGH"]
const REPLAY_DIR := "user://replays"
const LAST_REPLAY := "user://replays/last.replay"
# Stick shaping: radial dead zone, a soft response curve around centre, and
# light frame-rate-independent smoothing. Keyboard keys get the same ramp.
const STICK_DEAD_LEG := 0.12
const STICK_DEAD_UPPER := 0.10
const ACTION_DEAD := 0.06
const STICK_CURVE := 1.35
const STICK_SMOOTH := 30.0
const RUMBLE_FRAME := 0.08
# Park respawns without a marker: lanes to try, and the clearance from any
# rail or box (sideways, and ahead along the run-in) that a lane needs.
const RESPAWN_LANES := [0.0, 4.0, -4.0]
const RESPAWN_RAIL_GAP := 2.5
const RESPAWN_RUN_IN := 45.0

var terrain: Terrain
var skier: Skier
var cam: ChaseCam
var _side_cam: Camera3D
var trails: SkiTrails
var course: Course
var hud: Hud
var sfx: Sfx
var sun: DirectionalLight3D
var valley_mist: MeshInstance3D
var env: Environment
var world: Node3D
var noise_tex: NoiseTexture2D
var cloud_tex: NoiseTexture2D
var snow_mat: ShaderMaterial
var tree_mat: ShaderMaterial
var trail_mat: ShaderMaterial

var mode := Mode.PARK
var state := State.TITLE
var paused := false
var race_time := 0.0
var penalty := 0.0
var bonus := 0.0
var next_gate := 0
var gates_passed := 0
var gates_missed := 0
var count_t := 0.0
var count_n := 0
var respawn_t := -1.0
var orbit_t := -1.0
var best_time := -1.0
var pace := RacePace.new()
var best_score := 0
var checkpoint_z := START_Z
var top_speed := 0.0

# freestyle scoring
var score := 0
var combo_pts := 0
var combo_n := 0
var combo_t := 0.0
var best_trick := ""
var best_trick_pts := 0
var has_marker := false
var marker_pos := Vector3.ZERO
var marker_yaw := 0.0
var line_practice: bool:
	get: return _line_end_z > 0.0
var jumps := JumpSession.new()
var jump_card: JumpCard
var _practice: bool:
	get: return line_practice or jumps.active
var _line_end_z := 0.0
var _park_setup := {}
var spawn_i := DEFAULT_SPAWN
var spawn_switch := false
var assist := 0
var quality := 2
var _switching := false

# automation (screenshots / tests)
var autopilot := false
var auto_lane := 0.0
var auto_speed := 13.0
var auto_trick := {}
var auto_spin_dist := 0.6   # let go of the wind-up this far before the lip
var auto_pop_dist := 0.4    # release the pop this far before the lip
var _spin_dist_set := false # true when --spindist overrides the automatic release
var _auto_R0 := Basis()     # takeoff body orientation for the air reference tracker
var _auto_ref_ready := false
var _auto_ref_q: Array[Quaternion] = []
var _auto_ref_wb: Array[Vector3] = []
const AUTO_T_NOM := 2.4     # nominal park kicker air time
const AUTO_GY := 0.028      # ground carve yaw carried into the park kicker takeoff
const AUTO_TRACK_KP := 2.6  # attitude error -> desired rate (1/s)
const AUTO_TRACK_KL := 4.0  # momentum error -> torque gain (1/s), clamped by stick torque
# Takeoff body rates (rad/s, before the neutral slope-matching rotation) and
# tuck/spot/stick schedules (tuck, right-x, right-y, left-y) optimised for the
# park kicker flight so the flight needs only small real-authority corrections.
# They use the rider's real inertia changes (tuck/spot) and stick torques.
const AUTO_CORK_W := Vector3(-1.676, -5.099, -0.295)
const AUTO_CORK_SEGS := [
	[0.79, 0.0, 0.0, 0.0], [0.51, 0.0, 0.0, 0.0], [0.42, 0.0, 0.0, 0.0],
	[0.15, 0.0, 0.0, 0.0], [0.13, 0.0, 0.0, 0.0], [0.20, 0.0, 0.0, 0.0]]
const AUTO_RODEO_W := Vector3(-3.115, -4.053, -0.203)
const AUTO_RODEO_SEGS := [
	[0.37, -0.64, 0.90, -0.74], [0.01, -0.62, 0.22, -0.57],
	[0.04, 0.69, 0.88, 0.24], [0.04, -0.01, 0.80, 0.08]]
const AUTO_MISTY_W := Vector3(2.751, -4.145, -0.426)
const AUTO_MISTY_SEGS := [
	[0.31, -0.78, -0.87, -0.03], [0.02, -0.32, -0.00, 0.46],
	[0.04, 0.66, -0.43, 0.13], [0.19, 0.70, -0.64, -0.20]]
var shots: Array = []
var shot_prefix := "user://shot"
var shot_idx := 0
var quit_at := -1.0
var start_z_override := -99999.0
var fps_log := false
var game_t := 0.0
var _accumulator := 0.0
var _fps_t := 0.0
var _taking_shot := false
var _orbit_override := -999.0
var _debug_rails := false
var _camview: Array = []
var _film := ""
var _quality_override := -1
var _rig_override := ""
var _assist_override := -1
# Replays: the open input buffer, the last sealed take, and playback.
var _rec: Replay
var last_replay: Replay
var _play: Replay
var _replay_setup := {}
var _reviewed_practice: Replay
var _pending_replay: Replay
var _run_tick := 0
var _start_args := []
var _replay_path := ""
var _record_path := ""
# Jump telemetry (F7 overlay, and the console with --telemetry or autoplay).
var jump_log: Array[Dictionary] = []
var _telemetry_print := false
# Shaped stick state (kept across ticks for smoothing; reset on spawn).
var _shaped_l := Vector2.ZERO
var _shaped_r := Vector2.ZERO
# Keep devices separate: Godot combines action strengths across all matching
# devices, so a second controller could otherwise steer or release a charge.
var _pads: Dictionary[int, Pad] = {}
var _pad := Pad.new(-1)
var _using_pad := false
var _pad_charging := false
# Gamepad rumble: short event pulses over a gentle continuous grip/rail buzz.
var _rumble_pw := 0.0
var _rumble_ps := 0.0
var _rumble_pt := 0.0
var _rumble_pd := 0.0
var _rumble_on := false


func _ready() -> void:
	_parse_args()
	# Load a replay before building the world so it builds only the right mode.
	var replay: Replay = null
	if _replay_path != "":
		replay = Replay.load_file(_replay_path)
		if replay == null:
			push_error("Could not load replay " + _replay_path)
		else:
			mode = int(replay.header.mode)
	_setup_input()
	noise_tex = _noise_tex(0.012, 5, 512, false, 3)
	_setup_environment()
	snow_mat = ShaderMaterial.new()
	snow_mat.shader = load("res://shaders/snow.gdshader")
	snow_mat.set_shader_parameter("noise_tex", noise_tex)
	snow_mat.set_shader_parameter("normal_fine", _noise_tex(0.05, 3, 512, true, 8))
	snow_mat.set_shader_parameter("normal_mid", _noise_tex(0.01, 4, 512, true, 9))
	snow_mat.set_shader_parameter("course_len", Terrain.COURSE_LEN)
	snow_mat.set_shader_parameter("cloud_tex", cloud_tex)
	snow_mat.set_shader_parameter("sun_dir", sun.global_transform.basis.z)
	snow_mat.set_shader_parameter("cloud_shadow", 0.55)
	tree_mat = ShaderMaterial.new()
	tree_mat.shader = load("res://shaders/tree.gdshader")
	tree_mat.set_shader_parameter("noise_tex", noise_tex)
	trail_mat = ShaderMaterial.new()
	trail_mat.shader = load("res://shaders/trail.gdshader")
	trail_mat.set_shader_parameter("noise_tex", noise_tex)

	skier = Skier.new()
	add_child(skier)
	skier.crashed.connect(_on_crash)
	skier.rag_impact.connect(_on_rag_impact)
	skier.trick_done.connect(_on_trick)
	skier.fence_hit.connect(_on_fence)
	skier.jump_report.connect(_on_jump_report)
	skier.popped.connect(_on_popped)
	skier.coil_released.connect(_on_coil_released)
	skier.pumped.connect(_on_pumped)
	skier.landed.connect(_on_landed)
	skier.rail_switchup.connect(_on_rail_switchup)
	skier.took_off.connect(func():
		if autopilot:
			_auto_R0 = skier.body_basis
			_auto_ref_ready = false
			var v := skier.vel
			print("TAKEOFF t=%.2f z=%.1f v=%.1f angle=%.1f deg" % [game_t, skier.pos.z, v.length(), rad_to_deg(atan2(v.y, Vector2(v.x, v.z).length()))]))
	skier.assist = assist
	skier.debug_rails = _debug_rails
	if _rig_override != "":
		skier.set_rig_mode(_rig_override)
	cam = ChaseCam.new()
	cam.target = skier
	add_child(cam)
	cam.current = true
	cam.add_child(_make_dust())
	# Keep the chase camera tracking even in side view, so cutting back
	# mid-spin doesn't reset its heading or inherit the rider's rotation.
	_side_cam = Camera3D.new()
	_side_cam.fov = 47.0
	_side_cam.far = cam.far
	add_child(_side_cam)
	hud = Hud.new()
	add_child(hud)
	jump_card = JumpCard.new()
	jump_card.setup(hud, jumps)
	hud.set_assist(ASSIST_NAMES[assist])
	sfx = Sfx.new()
	add_child(sfx)

	if _telemetry_print:
		hud.toggle_telemetry()
	_build_world(mode)
	_load_best()
	if FileAccess.file_exists(LAST_REPLAY):
		last_replay = Replay.load_file(LAST_REPLAY)
	if _quality_override >= 0:
		quality = _quality_override
	_apply_quality()
	_reset_run()
	_enter_title()
	if autopilot:
		_start_countdown()
		count_t = 0.0
		count_n = 0
	if start_z_override > -9999.0:
		var z := start_z_override
		_start_args = [terrain.course_point(z, auto_lane), atan2(terrain.center_slope(z), 1.0), auto_speed, false,
			Replay.sample(skier)]
		skier.respawn(_start_args[0], _start_args[1], _start_args[2])
		checkpoint_z = z
		while next_gate < course.gates.size() and course.gates[next_gate].z < z:
			next_gate += 1
		cam.snap()
	if replay != null:
		start_replay(replay)


# ------------------------------------------------------------------ setup --

func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=", true, 1)
		var key := kv[0]
		var val := kv[1] if kv.size() > 1 else ""
		match key:
			"autoplay":
				autopilot = true
			"race":
				mode = Mode.RACE
			"park":
				mode = Mode.PARK
			"lane":
				auto_lane = float(val)
			"vtarget":
				auto_speed = float(val)
			"trick":
				# e.g. spin=0.8,spinto=360,tuck=1,grab=r,pop=1
				for part in val.split(","):
					var p := part.split("=")
					if p.size() == 2:
						auto_trick[p[0]] = p[1]
			"spindist":
				auto_spin_dist = float(val)
				_spin_dist_set = true
			"popdist":
				auto_pop_dist = float(val)
			"assist":
				_assist_override = clampi(int(val), 0, ASSIST_NAMES.size() - 1)
				assist = _assist_override
			"shots":
				for s in val.split(","):
					shots.append(float(s))
			"out":
				shot_prefix = val
			"quit":
				quit_at = float(val)
			"startz":
				start_z_override = float(val)
			"orbit":
				_orbit_override = float(val)
			"fpslog":
				fps_log = true
			"film":
				# Track the rider from a fixed side (side/front/back/quarter) for
				# animation review; the HUD is hidden.
				_film = val
			"shotevery":
				var f := val.split(",")
				var t := float(f[0])
				while t <= float(f[1]) + 0.0001:
					shots.append(t)
					t += float(f[2])
			"camview":
				var f := val.split(",")
				_camview = [Vector3(float(f[0]), float(f[1]), float(f[2])), Vector3(float(f[3]), float(f[4]), float(f[5]))]
			"debugrails":
				_debug_rails = true
			"replay":
				_replay_path = val
			"record":
				_record_path = val
			"telemetry":
				_telemetry_print = true
			"quality":
				_quality_override = clampi(int(val), 0, QUALITY_NAMES.size() - 1)
			"rig":
				_rig_override = val


func _setup_input() -> void:
	Input.joy_connection_changed.connect(_pad_connection_changed)
	# Continuous pad inputs are sampled per device below. Keyboard actions
	# remain usable independently, including alongside a controller.
	_action("lower_left", [KEY_A])
	_action("lower_right", [KEY_D])
	_action("lower_fwd", [KEY_W])
	_action("lower_back", [KEY_S])
	_action("upper_left", [KEY_LEFT])
	_action("upper_right", [KEY_RIGHT])
	_action("upper_fwd", [KEY_UP])
	_action("upper_back", [KEY_DOWN])
	_action("pop", [KEY_SPACE, KEY_CTRL])
	_action("tuck", [KEY_SHIFT])
	_action("grab_l", [KEY_Q])
	_action("grab_r", [KEY_E])
	_action("brake", [KEY_X])
	_action("respawn", [KEY_R], [JOY_BUTTON_Y])
	_action("marker", [KEY_T], [JOY_BUTTON_X])
	_action("jump_session", [KEY_J], [JOY_BUTTON_X])
	_action("jump_back", [KEY_ESCAPE], [JOY_BUTTON_B])
	_action("spawn_slower", [KEY_BRACKETLEFT], [JOY_BUTTON_DPAD_LEFT])
	_action("spawn_faster", [KEY_BRACKETRIGHT], [JOY_BUTTON_DPAD_RIGHT])
	_action("stance", [KEY_Z], [JOY_BUTTON_DPAD_DOWN])
	_action("assist", [KEY_F4], [JOY_BUTTON_DPAD_UP])
	_action("overlay", [KEY_F1])
	_action("hints", [KEY_H], [JOY_BUTTON_RIGHT_STICK])
	_action("speed_blur", [KEY_F2])
	_action("quality", [KEY_F3])
	_action("replay_watch", [KEY_F6])
	_action("replay_save", [KEY_F5])
	_action("telemetry", [KEY_F7])
	_action("replay_view", [KEY_C], [JOY_BUTTON_LEFT_STICK])
	_action("restart", [KEY_BACKSPACE], [JOY_BUTTON_BACK])
	_action("start", [KEY_SPACE, KEY_ENTER], [JOY_BUTTON_A, JOY_BUTTON_START])
	_action("mode_switch", [KEY_LEFT, KEY_RIGHT, KEY_TAB], [JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER])
	_action("pause", [KEY_ESCAPE], [JOY_BUTTON_START])
	_action("quit", [KEY_Q])


func _action(name: String, keys: Array, buttons: Array = []) -> void:
	if not InputMap.has_action(name):
		InputMap.add_action(name, ACTION_DEAD)
	for k in keys:
		var e := InputEventKey.new()
		e.physical_keycode = k
		InputMap.action_add_event(name, e)
	for b in buttons:
		var e := InputEventJoypadButton.new()
		e.device = -1  # Any slot; _route_pad filters before dispatch.
		e.button_index = b
		InputMap.action_add_event(name, e)


## Cache both axes, even below the dead zone, so diagonal motion stays radial.
## Discard the whole sample on unplug: device IDs can be reused immediately.
class Pad:
	var device: int
	var legs := Vector2.ZERO
	var upper := Vector2.ZERO
	var lt := 0.0
	var rt := 0.0
	var pop := false
	var brake := false
	var grab_l := false
	var grab_r := false

	func _init(id: int) -> void:
		device = id

	# Return true only for intentional motion or presses, not idle drift.
	func read(event: InputEvent) -> bool:
		if event is InputEventJoypadButton:
			match event.button_index:
				JOY_BUTTON_A: pop = event.pressed
				JOY_BUTTON_B: brake = event.pressed
				JOY_BUTTON_LEFT_SHOULDER: grab_l = event.pressed
				JOY_BUTTON_RIGHT_SHOULDER: grab_r = event.pressed
			return event.pressed
		match event.axis:
			JOY_AXIS_LEFT_X: legs.x = event.axis_value
			JOY_AXIS_LEFT_Y: legs.y = -event.axis_value
			JOY_AXIS_RIGHT_X: upper.x = event.axis_value
			JOY_AXIS_RIGHT_Y: upper.y = -event.axis_value
			JOY_AXIS_TRIGGER_LEFT: lt = clampf(inverse_lerp(ACTION_DEAD, 1.0, event.axis_value), 0.0, 1.0)
			JOY_AXIS_TRIGGER_RIGHT: rt = clampf(inverse_lerp(ACTION_DEAD, 1.0, event.axis_value), 0.0, 1.0)
		match event.axis:
			JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y: return legs.length() > STICK_DEAD_LEG
			JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y: return upper.length() > STICK_DEAD_UPPER
			JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT: return event.axis_value > ACTION_DEAD
		return false


func _route_pad(event: InputEvent) -> bool:
	if not _pads.has(event.device):
		_pads[event.device] = Pad.new(event.device)
	var source := _pads[event.device]
	if source.read(event):
		if source != _pad:
			# An idle pad cannot take over during a run, including the pause
			# between unplugging and pressing Start on the replacement.
			var title_press := state == State.TITLE and event is InputEventJoypadButton
			if _pad.device >= 0 and not title_press:
				return false
			if paused and not event.is_action_pressed("pause"):
				# Allow pause-screen shortcuts like R3 without taking ownership.
				return event is InputEventJoypadButton
			_stop_rumble()
			_pad = source
		_using_pad = true
	return _pad == source


func _pad_connection_changed(device: int, connected: bool) -> void:
	if connected:
		return
	_pads.erase(device)
	if _pad.device != device:
		return
	_stop_rumble()
	_pad = Pad.new(-1)
	_rumble_pt = 0.0
	if not autopilot and _play == null and not _switching and (state == State.COUNTDOWN or state == State.RACE):
		# A lost trigger isn't a deliberate release. Record the cancellation
		# before resuming, or playback would turn a disconnect into a jump.
		if _pad_charging and skier.pop_charge > 0.0 and not Input.is_action_pressed("pop"):
			_run_event("cancel_pop")
		if _using_pad:
			_shaped_l = Vector2.ZERO
			_shaped_r = Vector2.ZERO
			_set_paused(true)
	_pad_charging = false
	_using_pad = false


## Ice crystals drifting around the camera (they stay put in the world, so
## the rider streams through them).
func _make_dust() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "DiamondDust"
	p.amount = 900
	p.lifetime = 6.0
	p.preprocess = 6.0
	p.local_coords = false
	p.position = Vector3(0, 0, -9)
	p.visibility_aabb = AABB(Vector3(-40, -20, -40), Vector3(80, 40, 80))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(16, 7, 16)
	pm.direction = Vector3(1, -0.1, 0.4)
	pm.spread = 50.0
	pm.initial_velocity_min = 0.2
	pm.initial_velocity_max = 0.9
	pm.gravity = Vector3(0.25, -0.12, 0.08)
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.04, 0.04)
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/dust.gdshader")
	quad.material = sm
	p.draw_pass_1 = quad
	return p


func _noise_tex(freq: float, octaves: int, size: int, as_normal: bool, seed_v: int) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.fractal_octaves = octaves
	n.seed = seed_v
	var t := NoiseTexture2D.new()
	t.width = size
	t.height = size
	t.seamless = true
	t.noise = n
	t.as_normal_map = as_normal
	t.bump_strength = 6.0
	t.generate_mipmaps = true
	return t


func _setup_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/sky.gdshader")
	cloud_tex = _noise_tex(0.006, 6, 1024, false, 21)
	sky_mat.set_shader_parameter("cloud_tex", cloud_tex)
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.85
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.ssao_enabled = true
	env.ssao_radius = 1.4
	env.ssao_intensity = 1.8
	env.ssao_power = 1.4
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.2
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.fog_enabled = true
	env.fog_light_color = Color(0.52, 0.68, 0.89)
	env.fog_density = 0.00014
	env.fog_sun_scatter = 0.20
	env.fog_aerial_perspective = 0.28
	env.fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.12
	env.adjustment_contrast = 1.03
	# Gentle split tone: cooler shadows, warmer highlights.
	var grade := Gradient.new()
	grade.set_color(0, Color(0.0, 0.0, 0.0))
	grade.set_color(1, Color(1.0, 1.0, 1.0))
	grade.add_point(0.25, Color(0.236, 0.25, 0.272))
	grade.add_point(0.75, Color(0.762, 0.75, 0.732))
	var lut := GradientTexture1D.new()
	lut.gradient = grade
	lut.width = 256
	env.adjustment_color_correction = lut
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.89, 0.75)
	sun.light_energy = 1.94
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 360.0
	sun.directional_shadow_split_1 = 0.03
	sun.directional_shadow_split_2 = 0.10
	sun.directional_shadow_split_3 = 0.32
	sun.directional_shadow_blend_splits = true
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 1.2
	sun.shadow_blur = 1.2
	sun.light_angular_distance = 0.6
	# Cross the piste through the low saddle so both runs keep the rider's shadow.
	sun.rotation_degrees = Vector3(-35.0, 64.0, 0.0)
	add_child(sun)

	# The entire course sits inside this ellipse. Its open sides catch
	# patches of mist on the distant valley walls, never over the rider.
	var belt := CylinderMesh.new()
	belt.cap_top = false
	belt.cap_bottom = false
	belt.radial_segments = 48
	belt.rings = 0
	var mist_material := ShaderMaterial.new()
	mist_material.shader = load("res://shaders/valley_mist.gdshader")
	mist_material.set_shader_parameter("cloud_tex", cloud_tex)
	mist_material.set_shader_parameter("sun_dir", sun.global_transform.basis.z)
	belt.material = mist_material
	valley_mist = MeshInstance3D.new()
	valley_mist.mesh = belt
	valley_mist.position = Vector3(0.0, -350.0, 1500.0)
	valley_mist.scale = Vector3(1900.0, 800.0, 4200.0)
	valley_mist.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(valley_mist)


func _build_world(m: int) -> void:
	if world:
		world.queue_free()
	world = Node3D.new()
	world.name = "World"
	add_child(world)
	var t0 := Time.get_ticks_msec()
	terrain = Terrain.new(m == Mode.PARK)
	# Race drops farther than the park. Follow each valley to its own floor.
	var mist := valley_mist.get_active_material(0) as ShaderMaterial
	mist.set_shader_parameter("valley_end", Vector2(Terrain.COURSE_LEN, terrain.base_height(Terrain.COURSE_LEN)))
	terrain.build_terrain(world, snow_mat)
	var peaks := snow_mat.duplicate() as ShaderMaterial
	peaks.set_shader_parameter("sparkle", 0.0)
	terrain.build_ring(world, peaks)
	var forest := Forest.new()
	world.add_child(forest)
	forest.build(terrain, tree_mat)
	course = Course.new()
	world.add_child(course)
	course.build(terrain)
	trails = SkiTrails.new()
	trails.material = trail_mat
	world.add_child(trails)
	skier.terrain = terrain
	skier.rails = terrain.rails
	cam.terrain = terrain
	cam.park = m == Mode.PARK
	print("world (%s) built in %d ms" % ["park" if m == Mode.PARK else "race", Time.get_ticks_msec() - t0])


# ------------------------------------------------------------ game flow --

## A short attempt borrows the Park world, not its markers or last-run slot.
## Keep the player's setup across retries, playback, and the return to title.
func _prepare_line(end_z: float, jump_index: int, keep_marker: bool) -> void:
	var was_practice := _practice
	var same_practice := (line_practice and end_z == _line_end_z) \
			or (jumps.active and jump_index == jumps.selected)
	jumps.reset(terrain, jump_index if mode == Mode.PARK and end_z <= 0.0 else -1)
	jump_card.refresh(hud.hints_enabled)
	if mode == Mode.PARK and (end_z > 0.0 or jumps.active):
		if not was_practice:
			_park_setup = {"speed": spawn_i, "switch": spawn_switch, "marker": has_marker,
				"pos": marker_pos, "yaw": marker_yaw, "replay": last_replay, "jumps": jump_log}
		_line_end_z = end_z
		jump_log = []
		spawn_i = DEFAULT_SPAWN
		spawn_switch = false
		has_marker = false
		marker_pos = Vector3.ZERO
		marker_yaw = 0.0
		# Re-reviewing the same exercise must not discard its saved take.
		if not same_practice:
			last_replay = null
	elif was_practice:
		_line_end_z = 0.0
		spawn_i = _park_setup.speed
		spawn_switch = _park_setup.switch
		has_marker = _park_setup.marker
		marker_pos = _park_setup.pos
		marker_yaw = _park_setup.yaw
		last_replay = _park_setup.replay
		jump_log = _park_setup.jumps
		_park_setup.clear()
	else:
		if not keep_marker:
			has_marker = false
		return
	hud.set_jumps(jump_log)
	hud.set_line_practice(line_practice)
	course.set_first_line_visible(line_practice)
	cam.first_line = line_practice


func _preview_jump(index: int) -> void:
	if not jumps.select(terrain, wrapi(index, 0, JumpSession.SIZES.size())):
		return
	jumps.picking = true
	hud.title_box.hide()
	var lip := terrain.course_point(jumps.ramp.lip)
	var deck: float = jumps.ramp.t
	var end := terrain.course_point(jumps.ramp.lip + deck)
	cam.mode = ChaseCam.Mode.FIXED
	cam.fixed_from = lip + Vector3(-8.0 - deck, 4.0 + deck * 0.25, -7.0)
	cam.fixed_to = lip + Vector3(0, -0.5, -2.5)
	cam.update_cam(0.0)
	jump_card.preview(cam, lip, end)


func _jump_menu(event: InputEvent) -> void:
	if event.is_action_pressed("jump_back") or event.is_action_pressed("restart"):
		jumps.picking = false
		jump_card.hide()
		_enter_title()
	elif event.is_action_pressed("start"):
		_retry_line(jumps.selected)
	elif event.is_action_pressed("upper_left") or event.is_action_pressed("spawn_slower"):
		_preview_jump(jumps.selected - 1)
	elif event.is_action_pressed("upper_right") or event.is_action_pressed("spawn_faster"):
		_preview_jump(jumps.selected + 1)


func _retry_line(jump_index := -1) -> void:
	_reset_run(FIRST_LINE_END_Z if jump_index < 0 else 0.0, jump_index)
	_start_countdown()
	_go()  # Standard Park launch, without waiting for the three beeps.
	cam.snap()


func _reset_run(line_end_z := 0.0, jump_index := -1, keep_marker := false) -> void:
	var was_replay := _play != null
	_set_paused(false)
	cam.make_current()
	_end_recording()
	_restore_replay_setup()
	_reviewed_practice = null
	_prepare_line(line_end_z, jump_index, keep_marker or was_replay)
	skier.assist = assist
	hud.set_assist(ASSIST_NAMES[assist])
	skier.physics_revision = Skier.PHYSICS_REVISION
	skier.legacy_brake = false
	_accumulator = 0.0
	race_time = 0.0
	penalty = 0.0
	bonus = 0.0
	next_gate = 0
	gates_passed = 0
	gates_missed = 0
	if mode == Mode.RACE:
		pace.begin(course.gates.size())
	respawn_t = -1.0
	orbit_t = -1.0
	top_speed = 0.0
	score = 0
	combo_pts = 0
	combo_n = 0
	combo_t = 0.0
	best_trick = ""
	best_trick_pts = 0
	checkpoint_z = START_Z
	_start_args = []
	_shaped_l = Vector2.ZERO
	_shaped_r = Vector2.ZERO
	_auto_R0 = Basis()
	_auto_ref_ready = false
	_auto_ref_q.clear()
	_auto_ref_wb.clear()
	_rumble_pw = 0.0
	_rumble_ps = 0.0
	_rumble_pt = 0.0
	skier.controls = false
	skier.respawn(terrain.course_point(START_Z, 0.0), START_YAW, 0.0)
	skier.update_visual()
	trails.clear_all()
	hud.clear_run_feedback()
	hud.set_mode(mode == Mode.PARK)


func _set_paused(on: bool) -> void:
	paused = on
	hud.show_pause(on)


func _enter_title() -> void:
	_set_paused(false)
	state = State.TITLE
	hud.show_title(true, mode == Mode.PARK)
	cam.mode = ChaseCam.Mode.ORBIT
	cam.frame_offset = -1.9 if _orbit_override < -100.0 else 0.0
	cam.orbit_angle = 2.2 if _orbit_override < -100.0 else _orbit_override
	cam.orbit_dist = 6.5 if _orbit_override < -100.0 else 3.2
	cam.snap()


func _switch_mode() -> void:
	_transition_to(Mode.PARK if mode == Mode.RACE else Mode.RACE)


## While the mount is loading, the first request owns the transition. A
## second Tab/F6 must not change its destination or build another world.
func _transition_to(target: Mode, replay: Replay = null) -> void:
	if _switching:
		return
	if target != mode:
		_switching = true
		_set_paused(false)
		hud.hide_finish()
		hud.hide_replay_notice()
		jump_card.hide()
		hud.show_title(true, target == Mode.PARK)
		hud.loading(true)
		await get_tree().process_frame
		await get_tree().process_frame
		mode = target
		_build_world(mode)
	if replay != null:
		_begin_playback(replay)
	else:
		_reset_run()
		_enter_title()
	hud.loading(false)
	_switching = false


func _preview_stance() -> void:
	if mode == Mode.PARK and _start_args.is_empty() and skier.riding_switch != spawn_switch:
		skier.respawn(skier.pos, START_YAW, 0.0, spawn_switch)


func _start_countdown() -> void:
	state = State.COUNTDOWN
	_preview_stance()
	hud.show_title(false, mode == Mode.PARK)
	cam.mode = ChaseCam.Mode.CHASE
	cam.frame_offset = 0.0
	cam.snap()
	count_t = 0.6
	count_n = 3


func _go() -> void:
	state = State.RACE
	skier.controls = true
	if _start_args.is_empty():
		var spd := 3.5 if mode == Mode.RACE else float(SPAWN_SPEEDS[spawn_i]) + 2.0
		# Sample the controls first: a pop held through the countdown is blocked
		# by respawn, and the replay must start from the same inputs.
		_read_controls()
		# The stance preview may face uphill. Live and replay starts both
		# need the downhill travel heading, not the direction the skis face.
		var switch := spawn_switch and mode == Mode.PARK
		var pos := skier.pos
		var yaw := START_YAW
		if jumps.active:
			pos = jumps.start(terrain)
			yaw = jumps.heading(terrain, pos)
			spd = JumpSession.SPEEDS[jumps.selected]
		_start_args = [pos, yaw, spd, switch, Replay.sample(skier)]
		skier.respawn(pos, yaw, spd, switch)
	_begin_recording()
	if jumps.active:
		_show_jump()
	elif not line_practice:
		hud.countdown("GO" if mode == Mode.RACE else "DROP IN")
	sfx.play("go", -4.0)


func _show_jump() -> void:
	hud.park_box.hide()
	hud.progress_bg.hide()
	skier.update_visual()
	jump_card.refresh(hud.hints_enabled)


# ---------------------------------------------------------------- replays --

func _begin_recording() -> void:
	_rec = Replay.new()
	_rec.header = {"physics": skier.physics_revision, "mode": mode, "assist": assist,
		"spawn_i": spawn_i, "spawn_switch": spawn_switch,
		"start": _start_args, "checkpoint_z": checkpoint_z, "next_gate": next_gate,
		"has_marker": has_marker, "marker_pos": marker_pos, "marker_yaw": marker_yaw,
		"date": Time.get_datetime_string_from_system()}
	if line_practice:
		_rec.header.first_line_end_z = _line_end_z
	elif jumps.active:
		_rec.header.jump_session = jumps.selected
	_run_tick = 0


## Detach the input buffer on its final simulation tick. The same sealed
## run is immediately available to F5/F6, even before it reaches disk.
func _end_recording(defer_write := false) -> void:
	var run := _rec
	_rec = null
	if run == null or run.length == 0 or _play != null:
		return
	last_replay = run
	if _practice and _record_path.is_empty():
		return  # Practice has its own in-memory slot and F5 copies.
	_pending_replay = run
	if defer_write:
		_flush_replay_save.call_deferred()
	else:
		_flush_replay_save()


func _flush_replay_save() -> void:
	if _pending_replay == null:
		return
	var run := _pending_replay
	_pending_replay = null
	var err := run.save(_record_path if not _record_path.is_empty() else LAST_REPLAY)
	if err != OK:
		push_error("Could not save last replay: " + error_string(err))


## The copy and watch commands must pick the same run. During a countdown
## the new run has no samples yet; do not silently fall back to an old one.
func _replay_candidate() -> Replay:
	if _play != null:
		return _play
	if state == State.COUNTDOWN:
		return null
	if _reviewed_practice != null:
		return _reviewed_practice
	return _rec if _rec != null else last_replay


## Run-affecting actions go through here so a replay repeats them on the
## same simulation tick.
func _run_event(name: String) -> void:
	if _rec != null and _play == null:
		_rec.record_event(_run_tick, name)
	match name:
		"respawn": _respawn()
		"cancel_pop": skier.cancel_pop()
		"marker": _set_marker()
		"spawn_faster": spawn_i = mini(spawn_i + 1, SPAWN_SPEEDS.size() - 1)
		"spawn_slower": spawn_i = maxi(spawn_i - 1, 0)
		"stance":
			spawn_switch = not spawn_switch
			if state == State.COUNTDOWN:
				_preview_stance()
		"assist":
			skier.assist = (skier.assist + 1) % ASSIST_NAMES.size()
			hud.set_assist(ASSIST_NAMES[skier.assist])
			if _play == null:
				assist = skier.assist
				_save_config()


## Play a recorded run from its first tick, loading its course if necessary.
func start_replay(r: Replay) -> void:
	_transition_to(int(r.header.mode) as Mode, r)


func _begin_playback(r: Replay) -> void:
	var h := r.header
	_reset_run(float(h.get("first_line_end_z", 0.0)), int(h.get("jump_session", -1)), true)
	# These are working state for recorded respawns, markers and view options,
	# never defaults for the next player-controlled run.
	_replay_setup = {"speed": spawn_i, "switch": spawn_switch, "marker": has_marker,
		"pos": marker_pos, "yaw": marker_yaw, "jumps": jump_log,
		"hints": hud.hints_enabled, "blur": hud.blur_enabled, "quality": quality}
	jump_log = []
	hud.set_jumps(jump_log)
	# Files from before the speed-check update omit the physics revision.
	skier.physics_revision = int(h.get("physics", 1))
	skier.legacy_brake = skier.physics_revision < 2
	skier.assist = int(h.assist)
	hud.set_assist(ASSIST_NAMES[skier.assist])
	spawn_i = int(h.spawn_i)
	spawn_switch = bool(h.spawn_switch)
	checkpoint_z = float(h.checkpoint_z)
	next_gate = int(h.next_gate)
	has_marker = bool(h.get("has_marker", false))
	marker_pos = h.get("marker_pos", Vector3.ZERO)
	marker_yaw = float(h.get("marker_yaw", 0.0))
	var st: Array = h.start
	_start_args = st
	Replay.apply(skier, st[4])
	skier.respawn(st[0], st[1], st[2], st[3])
	state = State.RACE
	skier.controls = true
	_play = r
	_play.rewind()
	_run_tick = 0
	hud.show_title(false, mode == Mode.PARK)
	cam.mode = ChaseCam.Mode.CHASE
	cam.frame_offset = 0.0
	cam.snap()
	if jumps.active:
		jumps.playback = true
		_show_jump()
		return
	hud.message("REPLAY   ·   C / L3  CHANGE VIEW", Color(0.6, 0.85, 1.0), 2.5)


func _restore_replay_setup() -> void:
	if _play == null:
		return
	_play = null
	spawn_i = _replay_setup.speed
	spawn_switch = _replay_setup.switch
	has_marker = _replay_setup.marker
	marker_pos = _replay_setup.pos
	marker_yaw = _replay_setup.yaw
	jump_log = _replay_setup.jumps
	hud.set_jumps(jump_log)
	skier.assist = assist
	hud.set_assist(ASSIST_NAMES[assist])
	hud.set_hints(_replay_setup.hints)
	hud.blur_enabled = _replay_setup.blur
	if quality != _replay_setup.quality:
		quality = _replay_setup.quality
		_apply_quality()
	_replay_setup.clear()


func _frame_replay_side() -> void:
	# Like the pose lab, stay broadside to the course, not the twisting skis.
	var focus := skier.render_focus
	var side := Vector3.UP.cross(terrain.course_dir(focus.z))
	var eye := focus + side * 4.8 + Vector3.UP * 0.45
	eye.y = maxf(eye.y, terrain.height(eye.x, eye.z) + 0.8)
	_side_cam.global_position = eye
	_side_cam.look_at(focus, Vector3.UP)


func save_replay_copy() -> void:
	var run := _replay_candidate()
	if run == null or run.length == 0:
		hud.replay_notice("NO RUN TO SAVE YET", false)
		return
	var prefix := "park" if int(run.header.mode) == Mode.PARK else "race"
	if run.header.has("jump_session"):
		prefix = "jump_" + JumpSession.SIZES[int(run.header.jump_session)]
	elif run.header.get("first_line_end_z", 0.0) > 0.0:
		prefix = "first_line"
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var stem := "%s/%s_%s" % [REPLAY_DIR, prefix, stamp]
	var path := stem + ".replay"
	# Save a new copy even if the player presses F5 twice in one second.
	var copy := 2
	while FileAccess.file_exists(path):
		path = "%s_%d.replay" % [stem, copy]
		copy += 1
	var err := run.save(path)
	if err != OK:
		hud.replay_notice("REPLAY SAVE FAILED", false)
		push_error("Could not save replay: " + error_string(err))
		return
	hud.replay_notice("REPLAY SAVED  ·  " + prefix.replace("_", " ").to_upper())
	print("saved replay ", ProjectSettings.globalize_path(path))


func _finish() -> void:
	state = State.FINISHED
	skier.controls = false
	skier.auto_brake = true
	skier.cancel_pop()
	if mode == Mode.RACE:
		var final_t := race_time + penalty - bonus
		# Watching somebody else's finish, or launching partway down the
		# course for a capture, must not replace the player's personal record.
		var eligible: bool = _play == null and not autopilot and _rec != null \
				and _rec.header.checkpoint_z == START_Z and pace.splits.size() == course.gates.size()
		var improved := pace.finish(final_t, eligible)
		var record := eligible and (best_time < 0.0 or final_t < best_time)
		var prev_best := best_time
		if record:
			best_time = final_t
		if record or improved:
			_save_config()
		hud.show_finish(race_time, penalty, bonus, final_t, prev_best, record, gates_passed,
				course.gates.size(), top_speed, pace, improved, _play != null)
	else:
		_bank_combo()
		if _practice:
			# End on the exact terminal input tick, not after the player has
			# spent time looking at the results. Never update full-run records.
			_reviewed_practice = _play  # Keep review actions bound to this result, not another take.
			_end_recording(true)
			_restore_replay_setup()
			if jumps.active:
				hud.show_jump_result()
				jump_card.reveal(hud.hints_enabled)
			else:
				hud.show_park_finish(score, 0, false, best_trick, best_trick_pts, skier.is_crashed)
			if not skier.is_crashed and (not jumps.active or jumps.outcome == "CLEAN"):
				sfx.play("finish", -3.0)
			orbit_t = 2.0
			return
		var record := _play == null and score > best_score
		var prev := best_score
		if record:
			best_score = score
			_save_config()
		hud.show_park_finish(score, prev, record, best_trick, best_trick_pts, false, _play != null)
	_end_recording(true)
	sfx.play("finish", -3.0)
	hud.flash(0.25)
	orbit_t = 2.0


func _respawn() -> void:
	hud.clear_hints()
	respawn_t = -1.0
	_shaped_l = Vector2.ZERO
	_shaped_r = Vector2.ZERO
	var spd := float(SPAWN_SPEEDS[spawn_i])
	if mode == Mode.PARK and has_marker:
		skier.respawn(marker_pos, marker_yaw, spd, spawn_switch)
	else:
		var z := checkpoint_z + 2.0
		var d := 0.0
		if mode == Mode.RACE:
			spd = 9.0 if state == State.RACE else 0.0
		else:
			d = _clear_lane(z)
		skier.respawn(terrain.course_point(z, d), atan2(terrain.center_slope(z), 1.0), spd, spawn_switch and mode == Mode.PARK)
	skier.controls = state == State.RACE
	trails.break_tracks()
	cam.snap()
	hud.flash(0.32)


## A centre-line Park checkpoint can sit on the kink rail or the down box, or
## just above one: an instant bail, which the automatic respawn then repeats
## forever. Shift sideways to a lane with no rail or box within the run-in.
func _clear_lane(z: float) -> float:
	for d in RESPAWN_LANES:
		var clear := true
		for r in terrain.rails:
			var off: float = r.a.x - terrain.center_x(r.a.z)
			if absf(off - d) < float(r.half_w) + RESPAWN_RAIL_GAP \
					and float(r.b.z) > z - 3.0 and float(r.a.z) < z + RESPAWN_RUN_IN:
				clear = false
				break
		if clear:
			return d
	return 0.0


func _set_marker() -> void:
	if not skier.grounded:
		return
	has_marker = true
	marker_pos = skier.pos
	var v := Vector3(skier.vel.x, 0, skier.vel.z)
	marker_yaw = atan2(v.x, v.z) if v.length() > 1.0 else atan2(terrain.center_slope(skier.pos.z), 1.0)
	hud.message("MARKER SET", Color(0.6, 0.85, 1.0), 1.0)


func _bank_combo() -> void:
	if combo_n == 0:
		return
	var total := combo_pts * combo_n
	score += total
	if combo_n > 1:
		hud.message("COMBO ×%d   +%s" % [combo_n, Hud.fmt_int(total)], Color(1.0, 0.85, 0.3), 1.6)
		if not (line_practice and state == State.FINISHED):
			sfx.play("bonus", -4.0, 0.9)
	combo_pts = 0
	combo_n = 0
	combo_t = 0.0


func _on_crash() -> void:
	respawn_t = -1.0
	if combo_n > 0:
		hud.message("BAILED — COMBO LOST", Color(1.0, 0.5, 0.45), 1.8)
	else:
		hud.message("BAILED", Color(1.0, 0.5, 0.45), 1.8)
	combo_pts = 0
	combo_n = 0
	combo_t = 0.0
	hud.combo(0, 0)
	sfx.play("crash", 0.0)
	cam.add_trauma(0.8)
	_rumble(0.55, 0.95, 0.45)
	if autopilot:
		print("CRASH z=%.1f speed=%.1f  %s" % [skier.pos.z, skier.speed * 3.6, skier.crash_reason])


var _rag_stat := Vector2.ZERO


func _on_rag_impact(at: Vector3, strength: float) -> void:
	if autopilot:
		print("   impact %.1f m/s at t=%.2f" % [strength, skier.rag_t])
	var cam_d := cam.global_position.distance_to(at)
	sfx.play("land", linear_to_db(clampf(strength / 9.0, 0.12, 0.9)) - cam_d * 0.15, randf_range(0.75, 0.95))
	cam.add_trauma(clampf((strength - 3.0) / 25.0, 0.0, 0.3))
	_rumble(clampf(strength / 22.0, 0.05, 0.4), clampf(strength / 14.0, 0.05, 0.5), 0.1)


func _on_trick(info: Dictionary) -> void:
	var impact: float = info.get("impact", 3.0)
	var res := Tricks.describe(info)
	if info.kind == "air":
		var contact := "clean_land" if mode == Mode.PARK and res.clean else "land"
		sfx.play(contact, linear_to_db(clampf(impact / 8.0, 0.15, 1.0)), randf_range(0.9, 1.1))
		cam.add_trauma(clampf(impact / 14.0, 0.0, 0.6))
		cam.land_dip(impact)
	if autopilot:
		print("TRICK '%s' %d pts air=%.2f spin=%.0f flip=%.2f tilt=%.0f impact=%.1f clean=%s" % [res.name, res.points,
			float(info.get("air", 0.0)), float(info.get("spin", 0.0)), float(info.get("flip", 0.0)),
			float(info.get("max_tilt", 0.0)), impact, res.clean])
		if info.has("land_tilt"):
			print("      land tilt=%.0f yaw=%.0f nose%s" % [info.land_tilt, info.land_yaw, "DOWN(over-rotated)" if info.pitch_sign < 0 else "UP(under-rotated)"])
	if jumps.active:
		if state == State.RACE and jumps.credit(info, res, _run_tick):
			score = jumps.points
		return
	if String(res.name) == "" or state != State.RACE:
		return
	if mode == Mode.PARK:
		# The first box counts on a landed exit, not just touching a rail.
		if line_practice and info.has("rail") and int(info.rail.get("idx", -1)) == 0:
			hud.line_landings[1] = true
		# The finish chime owns a final touchdown. Keep the snow contact,
		# but don't add a trick or combo tone on the same tick.
		var at_finish := line_practice and skier.grounded and skier.pos.z >= _line_end_z
		if not bool(info.get("clean", true)) and combo_n > 0:
			# A sketchy landing breaks the chain; the saved trick starts a new one.
			hud.message("SKETCHY — COMBO BROKEN", Color(1.0, 0.75, 0.3), 1.6)
			combo_pts = 0
			combo_n = 0
			combo_t = 0.0
			if not at_finish:
				sfx.play("miss", -9.0)
		combo_pts += int(res.points)
		combo_n += 1
		combo_t = COMBO_WINDOW
		hud.trick_popup(res.name, int(res.points), bool(res.clean))
		hud.combo(combo_pts, combo_n)
		# A recovery still earns its points. Don't ring a win over a broken chain.
		if res.clean and not at_finish:
			sfx.play("bonus", -8.0, 1.0 + combo_n * 0.06)
		if int(res.points) > best_trick_pts:
			best_trick_pts = int(res.points)
			best_trick = res.name
	elif res.clean:
		var b := int(res.spin) / 360.0 + int(res.flips) * 1.0
		if b > 0.0:
			bonus += b
			hud.message("%s   −%.1f s" % [res.name, b], Color(1.0, 0.85, 0.3), 2.0)
			sfx.play("bonus", -6.0)
		else:
			hud.trick_popup(res.name, 0, true)


## Kicker lip (course z) the takeoff at p belongs to, or NAN on open snow.
func lip_near(p: Vector3) -> float:
	var lat := p.x - terrain.center_x(p.z)
	var best := NAN
	var best_d := INF
	var lips: Array = []
	if terrain.park:
		for f in terrain.features:
			if f.kind == "kicker" and absf(lat - float(f.d)) < float(f.w) * 0.5 + float(f.fall):
				lips.append(float(f.lip))
	elif absf(lat) < 10.0:
		lips = Terrain.KICKERS
	for lip in lips:
		var dz := p.z - float(lip)
		# From the ramp (up to 10 m short of the lip) to just off its end.
		if dz > -10.0 and dz < 4.0 and absf(dz) < best_d:
			best_d = absf(dz)
			best = float(lip)
	return best


func _on_jump_report(info: Dictionary) -> void:
	# Pop timing against the lip, in seconds: negative is early (popped on
	# the ramp), positive is late (popped after the skis left the lip).
	var lip := lip_near(info.pos) if info.source == "ground" else NAN
	if line_practice and state == State.RACE and info.result in ["clean", "sketchy"]:
		if lip == terrain.features[0].lip:
			hud.line_landings[0] = true
		elif lip == terrain.features[3].lip:
			hud.line_landings[2] = true
	info["lip_dist"] = info.pos.z - lip if not is_nan(lip) else NAN
	var timing := NAN
	if float(info.pop) >= 0.0 and not is_nan(lip):
		if float(info.late) > 0.0:
			timing = float(info.late)
		else:
			timing = float(info.lip_dist) / maxf(float(info.speed), 0.5)
	info["timing"] = timing
	if jumps.active and state == State.RACE:
		jumps.touchdown(info, skier, _run_tick, race_time)
		jump_card.queue_redraw()
	# Spin release timing against the lip, in seconds: negative is early.
	var spin_t := NAN
	if not is_nan(lip) and info.has("spin_fire_z") and not is_nan(float(info.spin_fire_z)):
		spin_t = (float(info.spin_fire_z) - lip) / maxf(float(info.speed), 0.5)
	info["spin_timing"] = spin_t
	info["game_t"] = game_t
	jump_log.append(info)
	if jump_log.size() > 32:
		jump_log.pop_front()
	hud.set_jumps(jump_log)
	if _play == null and not autopilot and not jumps.active:
		hud.jump_hint(info)
	if _telemetry_print or autopilot:
		print(format_jump(info))


static func format_jump(j: Dictionary) -> String:
	var pop := "no pop"
	if float(j.pop) >= 0.0:
		pop = "pop=%.2f" % float(j.pop)
		if not is_nan(float(j.timing)):
			pop += " lip%+.3fs" % float(j.timing)
	var spin := ""
	if j.has("spin_q"):
		spin = " q=%+.2f" % float(j.spin_q)
		if not is_nan(float(j.get("spin_timing", NAN))):
			spin += " spinlip%+.3fs" % float(j.spin_timing)
	var out := "JUMP %s v=%.1f %.0fdeg %s%s wind=%+.2f/%.2f spin=%+.0fdeg/s flip=%+.0fdeg/s air=%.2f rot=%+.0f flips=%+.2f -> %s" % [
		j.source, float(j.speed), float(j.angle), pop, spin,
		float(j.get("coil", j.get("wind", 0.0))), float(j.wind_peak),
		float(j.spin_rate), float(j.flip_rate), float(j.air), float(j.spin), float(j.flip), String(j.result).to_upper()]
	if j.has("tilt"):
		out += " tilt=%.0f/%.0f yaw=%.0f/%.0f impact=%.1f" % [float(j.tilt), float(j.tol_tilt), float(j.yaw_err), float(j.tol_yaw), float(j.impact)]
	return out


func _on_fence(strength: float) -> void:
	cam.add_trauma(clampf(strength / 12.0, 0.1, 0.6))
	sfx.play("land", linear_to_db(clampf(strength / 10.0, 0.1, 0.8)), 1.4)
	_rumble(clampf(strength / 25.0, 0.08, 0.45), clampf(strength / 15.0, 0.06, 0.5), 0.12)


# ------------------------------------------------------------- feedback --

func _on_popped(charge: float) -> void:
	var c := clampf(charge, 0.0, 1.0)
	_rumble(0.16 + 0.22 * c, 0.12 + 0.30 * c, 0.09)
	sfx.play("pop", -8.0 + 4.0 * c, 0.92 + 0.22 * c)


func _on_coil_released(charge: float) -> void:
	var c := clampf(charge, 0.0, 1.0)
	if c < 0.05:
		return
	_rumble(0.08 + 0.14 * c, 0.05 + 0.16 * c, 0.07)
	sfx.play("coil", -12.0 + 5.0 * c, 0.9 + 0.3 * c)


func _on_pumped(power: float) -> void:
	var p := clampf(power, 0.0, 1.0)
	_rumble(0.15 + 0.20 * p, 0.12 + 0.25 * p, 0.09)
	sfx.play("pump", -10.0 + 4.0 * p, 0.9 + 0.2 * p)


func _on_rail_switchup(count: int) -> void:
	_rumble(0.16, 0.22, 0.1)
	sfx.play("bonus", -13.0, 1.25 + minf(0.08 * float(maxi(count - 1, 0)), 0.3))


func _on_landed(impact: float, clean: bool) -> void:
	var k := clampf(impact / 15.0, 0.0, 1.0)
	var w := 0.12 + 0.30 * k
	var s := 0.10 + 0.50 * k
	if not clean:
		w += 0.12
		s += 0.18
	_rumble(w, s, 0.12 + 0.14 * k + (0.08 if not clean else 0.0))


## Queue a short haptic pulse; a stronger or longer-remaining pulse wins.
func _rumble(weak: float, strong: float, duration: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var cur := maxf(_rumble_pw, _rumble_ps) * clampf(_rumble_pt / maxf(_rumble_pd, 0.001), 0.0, 1.0)
	if _rumble_pt > 0.0 and maxf(weak, strong) < cur:
		return
	_rumble_pw = clampf(weak, 0.0, 1.0)
	_rumble_ps = clampf(strong, 0.0, 1.0)
	_rumble_pd = maxf(duration, 0.02)
	_rumble_pt = _rumble_pd


func _stop_rumble() -> void:
	if _rumble_on and DisplayServer.get_name() != "headless":
		Input.stop_joy_vibration(_pad.device)
	_rumble_on = false


## Drive the gamepad: pulses fade out over a gentle buzz from edge grip,
## skidding and rail balance.
func _update_rumble(delta: float) -> void:
	if not _using_pad:
		_stop_rumble()
		_rumble_pt = 0.0
		return
	if DisplayServer.get_name() == "headless":
		return
	var k := 0.0
	if _rumble_pt > 0.0:
		_rumble_pt = maxf(0.0, _rumble_pt - delta)
		k = clampf(_rumble_pt / maxf(_rumble_pd, 0.001), 0.0, 1.0)
	var w := _rumble_pw * k
	var s := _rumble_ps * k
	if state == State.RACE and not skier.is_crashed:
		if skier.grounded:
			var sp := clampf(skier.speed / 8.0, 0.0, 1.0)
			var grip := clampf(absf(skier.lat_acc) / 26.0, 0.0, 1.0) * sp
			var slide := clampf(skier.skid, 0.0, 1.0) * sp
			w = maxf(w, 0.05 * grip + 0.28 * slide)
			s = maxf(s, 0.04 * grip + 0.36 * slide)
		elif skier.on_rail:
			var bal := clampf(absf(skier.rail_bal) / 0.5, 0.0, 1.0)
			w = maxf(w, 0.05 + 0.15 * bal)
			s = maxf(s, 0.04 + 0.10 * bal)
	if w > 0.01 or s > 0.01:
		Input.start_joy_vibration(_pad.device, clampf(w, 0.0, 1.0), clampf(s, 0.0, 1.0), RUMBLE_FRAME)
		_rumble_on = true
	elif _rumble_on:
		Input.stop_joy_vibration(_pad.device)
		_rumble_on = false


# ------------------------------------------------------------- per frame --

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventJoypadMotion or event is InputEventJoypadButton:
		if not _route_pad(event):
			return
	elif event.is_action_pressed("pause") or (state == State.TITLE and event.is_action_pressed("start")) \
			or ((_practice or (state == State.TITLE and mode == Mode.PARK)) and event.is_action_pressed("respawn")):
		_using_pad = false
	if _switching:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F11:
		var fs := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if fs else DisplayServer.WINDOW_MODE_FULLSCREEN)
		return
	if event.is_action_pressed("hints"):
		hud.set_hints(not hud.hints_enabled)
		jump_card.refresh(hud.hints_enabled)
		if state != State.TITLE and not paused:
			hud.message("HINTS " + ("ON" if hud.hints_enabled else "OFF"))
		_save_config()
		return
	if event.is_action_pressed("overlay"):
		hud.toggle_overlay()
		if jumps.picking or (jumps.active and state == State.FINISHED):
			hud.pad.hide()
		return
	if event.is_action_pressed("speed_blur"):
		hud.blur_enabled = not hud.blur_enabled
		hud.message("SPEED BLUR " + ("ON" if hud.blur_enabled else "OFF"))
		_save_config()
		return
	if event.is_action_pressed("quality"):
		quality = (quality + 2) % QUALITY_NAMES.size()
		_apply_quality()
		hud.message("GRAPHICS: " + QUALITY_NAMES[quality], Color(0.6, 0.85, 1.0), 1.2)
		_save_config()
		return
	if event.is_action_pressed("telemetry"):
		hud.toggle_telemetry()
		return
	if jumps.picking:
		_jump_menu(event)
		return
	if event.is_action_pressed("jump_session") and mode == Mode.PARK and not paused:
		if jumps.active:
			_reset_run()
			_enter_title()
		if state == State.TITLE:
			_preview_jump(jumps.selected)
			return
	var line_review := _practice and state == State.FINISHED and event.is_action_pressed("replay_view")
	if event.is_action_pressed("replay_view") and not line_review:
		if _play != null and _film == "" and _camview.is_empty():
			if _side_cam.current:
				cam.make_current()
			else:
				_frame_replay_side()
				_side_cam.make_current()
		return
	if event.is_action_pressed("replay_save"):
		save_replay_copy()
		return
	if event.is_action_pressed("replay_watch") or line_review:
		if _play != null:
			_reset_run()
			_enter_title()
		else:
			var run := _replay_candidate()
			if run != null and run.length > 0:
				# Watching a live run ends it; saving a copy does not.
				_end_recording()
				start_replay(run)
			else:
				hud.replay_notice("NO REPLAY YET", false)
		return
	if event.is_action_pressed("assist"):
		if _play != null:
			return
		if state == State.RACE or state == State.FINISHED:
			_run_event("assist")
		else:
			assist = (assist + 1) % ASSIST_NAMES.size()
			skier.assist = assist
			hud.set_assist(ASSIST_NAMES[assist])
			_save_config()
		hud.message("LANDING ASSIST: " + ASSIST_NAMES[assist], Color(0.6, 0.85, 1.0), 1.2)
		return
	if state == State.TITLE:
		if event.is_action_pressed("pause") and not (event is InputEventJoypadButton):
			get_tree().quit()
		elif event.is_action_pressed("mode_switch"):
			_switch_mode()
		elif mode == Mode.PARK and event.is_action_pressed("respawn"):
			_retry_line()
		elif event.is_action_pressed("start"):
			_start_countdown()
		return
	if event.is_action_pressed("pause"):
		_set_paused(not paused)
	elif event.is_action_pressed("quit") and paused:
		get_tree().quit()
	elif event.is_action_pressed("restart"):
		_reset_run()
		_enter_title()
	elif _practice and not paused:
		if event.is_action_pressed("respawn"):
			_retry_line(jumps.selected if jumps.active else -1)
		# This is a fixed start. Marker, stance and speed belong to full Park.
	elif paused or _play != null:
		return  # A pause or replay ignores gameplay input.
	elif event.is_action_pressed("respawn") and state == State.RACE:
		_run_event("respawn")
	elif event.is_action_pressed("marker") and mode == Mode.PARK:
		_run_event("marker")
	elif event.is_action_pressed("spawn_faster"):
		_run_event("spawn_faster")
		hud.message("SPAWN SPEED %d km/h" % int(float(SPAWN_SPEEDS[spawn_i]) * 3.6), Color(0.6, 0.85, 1.0), 1.0)
	elif event.is_action_pressed("spawn_slower"):
		_run_event("spawn_slower")
		hud.message("SPAWN SPEED %d km/h" % int(float(SPAWN_SPEEDS[spawn_i]) * 3.6), Color(0.6, 0.85, 1.0), 1.0)
	elif event.is_action_pressed("stance"):
		_run_event("stance")
		hud.message("SPAWN " + ("SWITCH" if spawn_switch else "REGULAR"), Color(0.6, 0.85, 1.0), 1.0)
	elif event.is_action_pressed("start") and state == State.FINISHED and orbit_t < 1.5:
		_reset_run()
		_start_countdown()


func _tick(delta: float) -> void:
	game_t += delta
	if _play != null and (state == State.RACE or state == State.FINISHED):
		for e in _play.events_at(_run_tick):
			_run_event(e)
		# A complete recording ends at the finish line, but its results stay
		# visible until the viewer chooses to leave, and the skier coasts to a
		# stop below them as in the live run.
		if _run_tick >= _play.length and state != State.FINISHED:
			_reset_run()
			_enter_title()
			hud.replay_notice("END OF REPLAY")
			return
	match state:
		State.COUNTDOWN:
			count_t -= delta
			if count_t <= 0.0:
				if count_n > 0:
					hud.countdown(str(count_n))
					sfx.play("beep", -6.0)
					count_n -= 1
					count_t = 0.75
				else:
					_go()
		State.FINISHED:
			_update_finish_camera(delta)

	if state == State.RACE:
		race_time += delta
	if state == State.RACE or state == State.FINISHED:
		if _play != null:
			if _run_tick < _play.length:
				_play.play(_run_tick, skier)
			else:
				# Nothing was recorded after the finish: coast hands-off
				# rather than holding the last tuck, edge or grab forever.
				Replay.release(skier)
		else:
			_read_controls(delta)
			if _rec != null:
				_rec.record(_run_tick, skier)
		var previous := skier.pos
		skier.step(delta)
		_race_logic(delta, previous)
		_run_tick += 1
	else:
		skier.idle(delta)
	if mode == Mode.PARK and combo_t > 0.0 and skier.grounded:
		combo_t -= delta
		if combo_t <= 0.0:
			_bank_combo()
			hud.combo(0, 0)


func _update_finish_camera(delta: float) -> void:
	if orbit_t > 0.0:
		orbit_t -= delta
		if orbit_t <= 0.0:
			cam.mode = ChaseCam.Mode.ORBIT
			cam.orbit_angle = atan2(cam.global_position.x - skier.pos.x, cam.global_position.z - skier.pos.z)
			cam.orbit_dist = 7.0


func _process(delta: float) -> void:
	if paused or _switching:
		_stop_rumble()
		return
	# Bound catch-up after loading or a stall, retaining fractional ticks.
	delta = minf(delta, 0.1)
	_accumulator += delta
	while _accumulator + 1e-10 >= SUBSTEP:
		_accumulator -= SUBSTEP
		_tick(SUBSTEP)
	skier.update_visual(clampf(_accumulator / SUBSTEP, 0.0, 1.0), delta)
	_update_trails()
	if _film != "":
		_film_camera()
	if not _camview.is_empty():
		cam.mode = ChaseCam.Mode.FIXED
		var a: Vector3 = _camview[0]
		var b: Vector3 = _camview[1]
		cam.fixed_from = terrain.course_point(a.z, a.x) + Vector3.UP * a.y
		cam.fixed_to = terrain.course_point(b.z, b.x) + Vector3.UP * b.y
		hud.show_title(false, true)
	cam.update_cam(delta)
	if _side_cam.current:
		_frame_replay_side()

	var end_z := Terrain.PARK_END if mode == Mode.PARK else Terrain.COURSE_LEN
	if line_practice:
		end_z = _line_end_z
	hud.update_race(race_time, penalty, bonus, skier.speed * 3.6,
			clampf(skier.pos.z / end_z, 0.0, 1.0), delta)
	if mode == Mode.RACE and hud.race_box.visible:
		hud.race_panel.follow(pace, course.gates, next_gate, gates_missed, skier,
				hud.hints_enabled and _play == null, delta)
	hud.update_park(score, combo_t / COMBO_WINDOW, float(SPAWN_SPEEDS[spawn_i]) * 3.6, has_marker, spawn_switch)
	hud.update_overlay(skier)
	var live := (state == State.COUNTDOWN or state == State.RACE) and not autopilot and _play == null
	hud.update_hints(skier, race_time, live, delta, jumps.active)
	sfx.update(skier)
	_update_rumble(delta)
	_automation()


func _film_camera() -> void:
	cam.mode = ChaseCam.Mode.FIXED
	hud.visible = false
	var f := skier.render_focus
	var fwd := terrain.course_dir(skier.pos.z)
	var side := Vector3.UP.cross(fwd).normalized()
	var off := Vector3.ZERO
	match _film:
		"side": off = side * 6.5 + Vector3.UP * 0.5
		"front": off = fwd * 7.0 + Vector3.UP * 0.8
		"back": off = -fwd * 7.0 + Vector3.UP * 1.4
		"quarter": off = (fwd + side).normalized() * 6.5 + Vector3.UP * 1.0
	cam.fixed_from = f + off
	cam.fixed_to = f


## Shape one raw stick vector: radial dead zone, soft curve near centre, full
## deflection at the rim. Keeping it radial makes diagonals feel the same as
## single axes.
static func shape_stick(raw: Vector2, dead: float, curve := STICK_CURVE) -> Vector2:
	var mag := raw.length()
	# Vector2 sensor samples round to float32, including on the boundary.
	if mag <= dead or is_equal_approx(mag, dead):
		return Vector2.ZERO
	var scaled := clampf((mag - dead) / (1.0 - dead), 0.0, 1.0)
	return raw / mag * pow(scaled, curve)


## Frame-rate-independent exponential smoothing for one stick vector.
static func smooth_stick(current: Vector2, target: Vector2, dt: float, rate := STICK_SMOOTH) -> Vector2:
	return current.lerp(target, 1.0 - exp(-rate * dt))


func _read_controls(dt := SUBSTEP) -> void:
	if autopilot:
		_autopilot()
		return
	# get_axis applies a dead zone per axis, then shape_stick would apply
	# another one. Read both axes together and use only the radial zone.
	var raw_l := Input.get_vector("lower_left", "lower_right", "lower_back", "lower_fwd", 0.0)
	var raw_r := Input.get_vector("upper_left", "upper_right", "upper_back", "upper_fwd", 0.0)
	skier.in_pop = Input.get_action_strength("pop")
	skier.in_tuck = Input.get_action_strength("tuck")
	skier.in_brake = Input.get_action_strength("brake")
	skier.in_grab_l = Input.is_action_pressed("grab_l")
	skier.in_grab_r = Input.is_action_pressed("grab_r")
	if raw_l or raw_r or skier.in_pop or skier.in_tuck or skier.in_brake or skier.in_grab_l or skier.in_grab_r:
		_using_pad = false
	# A keyboard direction overrides that stick, not the whole controller.
	if raw_l == Vector2.ZERO:
		raw_l = _pad.legs
	if raw_r == Vector2.ZERO:
		raw_r = _pad.upper
	_pad_charging = skier.in_pop == 0.0 and (_pad.pop or _pad.lt > 0.0)
	skier.in_pop = maxf(skier.in_pop, 1.0 if _pad.pop else _pad.lt)
	skier.in_tuck = maxf(skier.in_tuck, _pad.rt)
	if _pad.brake:
		skier.in_brake = 1.0
	skier.in_grab_l = skier.in_grab_l or _pad.grab_l
	skier.in_grab_r = skier.in_grab_r or _pad.grab_r
	var target_r := shape_stick(raw_r, STICK_DEAD_UPPER)
	_shaped_l = smooth_stick(_shaped_l, shape_stick(raw_l, STICK_DEAD_LEG), dt)
	_shaped_r = smooth_stick(_shaped_r, target_r, dt)
	if skier.grounded or skier.on_rail:
		# Ramp into a wind-up but never hold it past the player's release.
		# Otherwise a simultaneous pop fires ~70 ms before the coil. Leave
		# flip lean, in-air spotting and the skier's charge/leak rules alone.
		_shaped_r.x = clampf(_shaped_r.x, minf(0.0, target_r.x), maxf(0.0, target_r.x))
	skier.in_lx = _shaped_l.x
	skier.in_ly = _shaped_l.y
	skier.in_rx = _shaped_r.x
	skier.in_ry = _shaped_r.y


func _race_logic(delta: float, previous: Vector3) -> void:
	if state == State.RACE:
		top_speed = maxf(top_speed, skier.speed * 3.6)
	if jumps.active:
		if state == State.RACE and jumps.complete(skier, race_time, _play != null):
			_finish()
		return
	if line_practice:
		# Let the crash play out briefly. Retry remains available throughout.
		var bailed := skier.is_crashed and skier.rag_t >= 1.3
		if state == State.RACE and (bailed or (skier.grounded and skier.pos.z >= _line_end_z)):
			_finish()
		return
	if state == State.RACE and not skier.is_crashed:
		var z := skier.pos.z
		if mode == Mode.RACE:
			while next_gate < course.gates.size():
				var g: Dictionary = course.gates[next_gate]
				# Test the actual line between the poles, including its slant.
				var along: Vector3 = g.forward
				var offset: Vector3 = skier.pos - g.center
				var past := offset.dot(along)
				if past < 0.0:
					break
				var travel := skier.pos - previous
				var advance := travel.dot(along)
				if advance > 0.0:
					offset -= travel * clampf(past / advance, 0.0, 1.0)
				var clear := absf(offset.dot(Vector3.UP.cross(along))) <= RacePace.HALF_WINDOW
				if clear:
					gates_passed += 1
					sfx.play("gate", -2.0, randf_range(0.9, 1.15))
				else:
					gates_missed += 1
					penalty += MISS_PENALTY
					hud.message("MISSED GATE   +%.1f s" % MISS_PENALTY, Color(1.0, 0.45, 0.4), 1.5)
					sfx.play("miss", -6.0)
				pace.cross(next_gate, clear, race_time + penalty - bonus)
				checkpoint_z = g.z
				next_gate += 1
			if z >= Terrain.COURSE_LEN:
				_finish()
		else:
			if skier.grounded and z > checkpoint_z + 80.0:
				checkpoint_z = z - 30.0
			if z >= Terrain.PARK_END and skier.grounded:
				_finish()
	if respawn_t > 0.0:
		respawn_t -= delta
		if respawn_t <= 0.0:
			_respawn()
	if skier.is_crashed and autopilot:
		var dbg := skier.rag_debug()
		if dbg.x > _rag_stat.x:
			print("   new worst bone err %.3f link %s" % [dbg.x, skier.rag_worst_link])
		_rag_stat = Vector2(maxf(_rag_stat.x, dbg.x), maxf(_rag_stat.y, dbg.y))
	if skier.is_crashed and skier.rag_finished() and respawn_t < 0.0:
		respawn_t = 0.45
		if autopilot:
			print("   settled after %.2fs asleep=%s worst_bone_err=%.3fm worst_knee_hyper=%.3fm skis_free=%s pos=%s" % [skier.rag_t, skier.rag_asleep, _rag_stat.x, _rag_stat.y, skier.ski_free, skier.pos])
			_rag_stat = Vector2.ZERO
	if state == State.FINISHED and skier.speed < 0.3 and skier.auto_brake:
		skier.vel = Vector3.ZERO


func _update_trails() -> void:
	if skier.grounded and skier.speed > 0.8:
		var contacts := skier.ski_contacts()
		var vdir := skier.vel.normalized()
		var side := skier.ground_n.cross(vdir).normalized()
		var width := lerpf(0.08, 0.9, skier.skid)
		for i in 2:
			var p: Vector3 = contacts[i]
			p.y = terrain.height(p.x, p.z)
			trails.add_point(i, p, skier.ground_n, side, width, skier.skid)
	else:
		trails.break_tracks()


# ------------------------------------------------------------- autopilot --

func _autopilot() -> void:
	skier.in_lx = 0.0
	skier.in_ly = 0.0
	skier.in_rx = 0.0
	skier.in_ry = 0.0
	skier.in_tuck = 0.0
	skier.in_brake = 0.0
	skier.in_pop = 0.0
	skier.in_grab_l = false
	skier.in_grab_r = false
	if skier.airborne:
		_autopilot_air()
		return
	if skier.on_rail:
		# balance: lean against the drift
		skier.in_lx = clampf(-skier.rail_bal * 4.0 - skier.rail_bal_v * 1.2, -1.0, 1.0)
		return
	var tz := skier.pos.z + 26.0
	var td := auto_lane
	if mode == Mode.RACE:
		td = 0.0
		if next_gate < course.gates.size():
			var g: Dictionary = course.gates[next_gate]
			if float(g.z) - skier.pos.z < 70.0:
				tz = g.z
				td = g.d * 0.85
	var tx := terrain.center_x(tz) + td
	var desired := atan2(tx - skier.pos.x, tz - skier.pos.z)
	var vf := Vector3(skier.vel.x, 0, skier.vel.z)
	var cur := atan2(vf.x, vf.z) if vf.length() > 1.0 else skier.yaw
	if skier.riding_switch:
		pass
	var err := wrapf(desired - cur, -PI, PI)
	skier.in_lx = clampf(-err * 3.5, -1.0, 1.0)
	if auto_trick.has("butter"):
		# Nose (1) or tail (-1) press, spinning on it.
		skier.in_ly = float(auto_trick.butter)
		skier.in_rx = float(auto_trick.get("spin", "0"))
		return
	if auto_trick.has("weave"):
		# Linked turns for animation review: alternate edges every period.
		skier.in_lx = 0.85 * signf(sin(game_t * TAU / float(auto_trick.weave)))
		if absf(skier.pos.x - terrain.center_x(skier.pos.z)) > 14.0:
			skier.in_lx = clampf(-err * 3.5, -1.0, 1.0)
		return
	if mode == Mode.RACE:
		skier.in_tuck = 1.0 if absf(err) < 0.1 else 0.0
		return
	# park: hold a target speed, then perform the requested trick at the next lip
	var nf := _next_feature()
	var lip: float = nf.get("lip", 1e9)
	var dist := lip - skier.pos.z
	var target := auto_speed
	if nf.has("h") and auto_speed <= 0.0:
		var v_lip := {"S": 9.5, "M": 11.5, "L": 12.5, "XL": 13.5}.get(nf.size, 11.0) as float
		target = sqrt(v_lip * v_lip + 2.0 * 9.81 * float(nf.h)) + 0.6
	if dist > 14.0 or dist < -2.0:
		if skier.speed > target + 0.3:
			skier.in_brake = 0.6
		elif skier.speed < target - 1.0:
			skier.in_tuck = 1.0
	else:
		# Wind up the spin on the approach, then let go just before the lip so
		# the coil fires as the skis leave the snow. Partial spins and
		# cork/rodeo/misty hold a partial coil and release on the pop frame so
		# the takeoff rate matches the planned flight.
		var plan := _auto_plan()
		var spin_in := float(plan.get("spin_in", auto_trick.get("spin", "0")))
		var popv := float(auto_trick.get("pop", "1"))
		if String(plan.kind) != "straight":
			if absf(spin_in) > 0.0 and String(plan.kind) != "flip":
				if _spin_dist_set:
					if dist > auto_spin_dist:
						skier.in_rx = spin_in
				else:
					# Hold the coil at the partial charge the trick needs and
					# let go on the pop-release frame so it fires with almost
					# no leak. The one-frame leak at release and the small
					# ground carve yaw are included in the stick target.
					if dist > auto_pop_dist:
						var charge := (absf((plan.w_cmd as Vector3).y)
							+ signf(spin_in) * AUTO_GY * 0.7) / Skier.SPIN_OPEN
						charge = clampf(charge + Skier.SPIN_LEAK * SUBSTEP, 0.0, 1.0)
						skier.in_rx = signf(spin_in) * charge
			skier.in_ry = float(plan.flip_cmd)
			if float(plan.tuck) > 0.0 and dist < 3.5:
				skier.in_tuck = float(plan.tuck)
			if absf(float(plan.roll_cmd)) > 0.001 and dist <= auto_pop_dist:
				skier.in_lx = float(plan.roll_cmd)
		else:
			if spin_in != 0.0 and dist > auto_spin_dist:
				skier.in_rx = spin_in
			skier.in_ry = float(auto_trick.get("flip", "0"))
		if popv > 0.0 and dist < 7.0 and dist > auto_pop_dist:
			skier.in_pop = popv
	# rails that need an ollie onto them
	for r in terrain.rails:
		var a: Vector3 = r.a
		if r.kind == "rail" and absf(a.x - terrain.center_x(a.z) - auto_lane) < 2.0:
			var dz := a.z - skier.pos.z
			if dz > 0.6 and dz < 5.0:
				skier.in_pop = 0.8
				skier.in_brake = 0.0


## Trick plan for the autopilot: maps the CLI trick request onto takeoff
## commands (partial coil charge, flip lean and roll) whose flight loop is
## close to the takeoff angular momentum. Backflip/frontflip and spins use
## free loops trimmed to the landing attitude; cork/rodeo/misty use tuned
## tuck/spot/stick schedules so only the real inertia and stick authority are
## needed. Cork peaks past 55 deg tilt; rodeo/misty finish upright forward.
func _auto_plan() -> Dictionary:
	var spin_raw := float(auto_trick.get("spin", "0"))
	var spinto := absf(float(auto_trick.get("spinto", "0")))
	var flip_raw := float(auto_trick.get("flip", "0"))
	var flips := absf(float(auto_trick.get("flips", "0")))
	var roll_raw := float(auto_trick.get("roll", "0"))
	if auto_trick.has("cork") and not auto_trick.has("roll"):
		roll_raw = float(auto_trick.get("cork", "0"))
		if absf(roll_raw) > 0.0:
			if not auto_trick.has("spin"):
				spin_raw = 1.0
			if not auto_trick.has("spinto"):
				spinto = 360.0
	var yaw_dir := -signf(spin_raw) if absf(spin_raw) > 0.001 else 0.0
	var flip_dir := signf(flip_raw) if absf(flip_raw) > 0.001 else 0.0
	var roll_dir := signf(roll_raw) if absf(roll_raw) > 0.001 else 0.0
	var kind := "straight"
	var w_cmd := Vector3.ZERO
	var segs: Array = []
	var switch_target := false
	if flips > 0.0 and spinto > 0.001:
		kind = "flipspin"
		if flip_dir < 0.0:
			w_cmd = Vector3(AUTO_RODEO_W.x, yaw_dir * absf(AUTO_RODEO_W.y), AUTO_RODEO_W.z)
			segs = AUTO_RODEO_SEGS
		else:
			w_cmd = Vector3(AUTO_MISTY_W.x, yaw_dir * absf(AUTO_MISTY_W.y), AUTO_MISTY_W.z)
			segs = AUTO_MISTY_SEGS
	elif flips > 0.0:
		kind = "flip"
		w_cmd = Vector3(flip_dir * TAU * flips / AUTO_T_NOM, 0.0, 0.0)
	elif roll_dir != 0.0 and spinto >= 359.0:
		kind = "cork"
		w_cmd = Vector3(AUTO_CORK_W.x, yaw_dir * absf(AUTO_CORK_W.y), roll_dir * AUTO_CORK_W.z)
		segs = AUTO_CORK_SEGS
	elif spinto > 0.001:
		kind = "spin"
		var theta := PI if absf(spinto - 180.0) < 1.0 else TAU * (spinto / 360.0)
		switch_target = absf(spinto - 180.0) < 1.0
		w_cmd = Vector3(0.0, yaw_dir * theta / AUTO_T_NOM, 0.0)
	if kind == "straight":
		return {"kind": kind, "w_cmd": Vector3.ZERO, "segs": [], "switch": false,
			"charge": 0.0, "flip_cmd": 0.0, "roll_cmd": 0.0, "tuck": 0.0,
			"spin_in": spin_raw, "flip_in": flip_raw}
	var charge := clampf(absf(w_cmd.y) / Skier.SPIN_OPEN, 0.0, 1.0)
	var flip_cmd := clampf(w_cmd.x / Skier.FLIP_OPEN, -1.0, 1.0)
	var roll_cmd := 0.0
	if absf(w_cmd.z) > 0.0001:
		var cork_k := clampf(2.0 * charge, 0.0, 1.0)
		if cork_k > 0.01:
			roll_cmd = clampf(w_cmd.z / (Skier.ROLL_OPEN * cork_k), -1.0, 1.0)
	if absf(w_cmd.y) > 0.001 and absf(spin_raw) < 0.001:
		spin_raw = 1.0
	return {"kind": kind, "w_cmd": w_cmd, "segs": segs, "switch": switch_target,
		"charge": charge, "flip_cmd": flip_cmd, "roll_cmd": roll_cmd, "tuck": 0.0,
		"spin_in": spin_raw, "flip_in": flip_raw}


func _auto_predict_land() -> Array:
	var p := skier.pos
	var v := skier.vel
	var t := 0.0
	while t < 4.0:
		v = skier._flight_velocity(v, 0.02)
		p += v * 0.02
		t += 0.02
		if p.y <= terrain.height(p.x, p.z):
			return [t, p, v]
	return [t, p, v]


func _auto_inertia(tuck: float, spot: float) -> Vector3:
	var I: Vector3 = Skier.I_OPEN.lerp(Skier.I_TUCK, clampf(tuck, 0.0, 1.0))
	I.y *= 1.0 + 1.1 * spot
	I.x *= 1.0 + 0.45 * spot
	return I


func _auto_mul(v: Vector3, d: Vector3) -> Vector3:
	return Vector3(v.x * d.x, v.y * d.y, v.z * d.z)


func _auto_div(v: Vector3, d: Vector3) -> Vector3:
	return Vector3(v.x / d.x, v.y / d.y, v.z / d.z)


func _auto_sched_at(plan: Dictionary, t: float) -> Vector4:
	var segs: Array = plan.get("segs", [])
	if segs.is_empty():
		return Vector4(0.0, 0.0, 0.0, 0.0)
	var n := segs.size()
	var idx := clampi(int(floor(clampf(t, 0.0, AUTO_T_NOM - 0.0001) / AUTO_T_NOM * float(n))), 0, n - 1)
	var s: Array = segs[idx]
	return Vector4(float(s[0]), float(s[1]), float(s[2]), float(s[3]))


## Build the flight reference from the takeoff attitude, planned rates and the
## neutral slope-matching rotation. Flip/spin references are free loops with a
## small smooth endpoint correction to the landing attitude; cork/rodeo/misty
## use the tuned tuck/spot/stick schedule and its feed-forward torque.
func _auto_ref_init(plan: Dictionary) -> void:
	_auto_ref_q.clear()
	_auto_ref_wb.clear()
	var I0: Vector3 = skier._inertia(0.0)
	var L_nb := _auto_R0.transposed() * skier._neutral_L
	var w_nb := _auto_div(L_nb, I0)
	var w_total: Vector3 = plan.w_cmd + w_nb
	var Lw := _auto_R0 * _auto_mul(I0, w_total)
	# landing attitude target
	var pred := _auto_predict_land()
	var p_land: Vector3 = pred[1]
	var v_land: Vector3 = pred[2]
	var n_land := terrain.normal(p_land.x, p_land.z)
	var vt := v_land - n_land * v_land.dot(n_land)
	var fwd := vt.normalized() if vt.length() > 0.5 else Vector3.FORWARD
	var B_target := Basis(n_land.cross(fwd).normalized(), n_land, fwd)
	if bool(plan.get("switch", false)):
		B_target = Basis(n_land, PI) * B_target
	var n := int(ceil(AUTO_T_NOM / SUBSTEP)) + 2
	var last_q := Quaternion.IDENTITY
	var segs: Array = plan.get("segs", [])
	if not segs.is_empty():
		var B := _auto_R0
		var Lw_ref := Lw
		var tuck_s := 0.0
		var spot := 0.0
		var wx := 0.0
		var wy := 0.0
		for i in n:
			var t := float(i) * SUBSTEP
			var sched := _auto_sched_at(plan, t)
			var Icur := _auto_inertia(tuck_s, spot)
			var wb := _auto_div(B.transposed() * Lw_ref, Icur)
			var q := B.get_rotation_quaternion()
			if i > 0 and q.dot(last_q) < 0.0:
				q = -q
			last_q = q
			_auto_ref_q.append(q)
			_auto_ref_wb.append(wb)
			tuck_s = move_toward(tuck_s, sched.x, SUBSTEP * 6.0)
			var spot_t := 0.0
			if absf(wy) > 0.5:
				spot_t = clampf(sched.y * signf(wy), 0.0, 1.0)
			if absf(wx) > 0.5:
				spot_t = maxf(spot_t, clampf(-sched.z * signf(wx), 0.0, 1.0))
			spot = move_toward(spot, spot_t, SUBSTEP * 6.0)
			Icur = _auto_inertia(tuck_s, spot)
			var tau_ff := Vector3(sched.z * Skier.AIR_TORQUE.x, -sched.y * Skier.AIR_TORQUE.y,
				sched.w * Skier.ROLL_TORQUE)
			Lw_ref += B * tau_ff * SUBSTEP
			wb = _auto_div(B.transposed() * Lw_ref, Icur)
			wx = wb.x
			wy = wb.y
			var w := B * wb
			var wl := w.length()
			if wl > 0.00001:
				B = (Basis(w / wl, wl * SUBSTEP) * B).orthonormalized()
		_auto_ref_ready = true
		return
	# free loop reference, then distribute the endpoint correction to B_target
	var qfree: Array[Quaternion] = []
	var wbfree: Array[Vector3] = []
	var B := _auto_R0
	for i in n:
		var wb := _auto_div(B.transposed() * Lw, I0)
		var q := B.get_rotation_quaternion()
		if i > 0 and q.dot(last_q) < 0.0:
			q = -q
		last_q = q
		qfree.append(q)
		wbfree.append(wb)
		var w := B * wb
		var wl := w.length()
		if wl > 0.00001:
			B = (Basis(w / wl, wl * SUBSTEP) * B).orthonormalized()
	var Bf := Basis(qfree[qfree.size() - 1]).orthonormalized()
	var Cend := B_target * Bf.transposed()
	var qc := Cend.get_rotation_quaternion()
	if qc.w < 0.0:
		qc = -qc
	var cang := 2.0 * acos(clampf(qc.w, -1.0, 1.0))
	var caxis := Vector3.ZERO
	var csv := sqrt(maxf(1.0 - qc.w * qc.w, 0.0))
	if csv > 1e-5:
		caxis = qc.get_axis().normalized()
	var omega_c := caxis * (cang / AUTO_T_NOM)
	last_q = Quaternion.IDENTITY
	for i in n:
		var t := float(i) * SUBSTEP
		var s := clampf(t / AUTO_T_NOM, 0.0, 1.0)
		var Bfree := Basis(qfree[i]).orthonormalized()
		var C := Basis.IDENTITY
		if cang > 1e-5 and caxis.length_squared() > 0.5:
			C = Basis(caxis, cang * s)
		var B_ref := (C * Bfree).orthonormalized()
		var wb_ref: Vector3 = wbfree[i] + Bfree.transposed() * (C.transposed() * omega_c)
		var q := B_ref.get_rotation_quaternion()
		if i > 0 and q.dot(last_q) < 0.0:
			q = -q
		last_q = q
		_auto_ref_q.append(q)
		_auto_ref_wb.append(wb_ref)
	_auto_ref_ready = true


## Reference-tracking air controller for recognised tricks: feed-forward the
## planned tuck/spot/stick schedule and trim the residual attitude and rate
## error with the real stick torques (clamped to their authority).
func _autopilot_tracked_air(plan: Dictionary) -> void:
	if not _auto_ref_ready:
		_auto_ref_init(plan)
	var t_eff := clampf(skier.air_t, 0.0, AUTO_T_NOM)
	var ft := clampf(t_eff / SUBSTEP, 0.0, float(_auto_ref_q.size() - 1))
	var i0 := int(floor(ft))
	var i1 := mini(i0 + 1, _auto_ref_q.size() - 1)
	var frac := ft - float(i0)
	var q_ref: Quaternion = _auto_ref_q[i0].slerp(_auto_ref_q[i1], frac)
	var B_ref := Basis(q_ref).orthonormalized()
	var wb_ref: Vector3 = _auto_ref_wb[i0].lerp(_auto_ref_wb[i1], frac)
	var sched := _auto_sched_at(plan, t_eff)
	var qe := (skier.body_basis.transposed() * B_ref).get_rotation_quaternion()
	if qe.w < 0.0:
		qe = -qe
	var e_ang := 2.0 * acos(clampf(qe.w, -1.0, 1.0))
	var e_b := Vector3.ZERO
	var esv := sqrt(maxf(1.0 - qe.w * qe.w, 0.0))
	if esv > 1e-5:
		e_b = qe.get_axis() * e_ang
	var w_des := wb_ref + e_b * AUTO_TRACK_KP
	var I_cur := skier._flight_inertia()
	var L_act := skier.body_basis.transposed() * skier.ang_mom
	var L_des := _auto_mul(I_cur, w_des)
	var tau_fb := (L_des - L_act) * AUTO_TRACK_KL
	# Cork's tuck-only loop keeps spot at zero; let the tuned tuck schedule
	# and takeoff charge carry it, so the sticks stay untouched (spot stays off).
	if String(plan.kind) == "cork":
		tau_fb = Vector3.ZERO
	var tau_ff := Vector3(sched.z * Skier.AIR_TORQUE.x, -sched.y * Skier.AIR_TORQUE.y,
		sched.w * Skier.ROLL_TORQUE)
	var tau := tau_ff + tau_fb
	skier.in_ry = clampf(tau.x / Skier.AIR_TORQUE.x, -1.0, 1.0)
	skier.in_rx = clampf(-tau.y / Skier.AIR_TORQUE.y, -1.0, 1.0)
	skier.in_ly = clampf(tau.z / Skier.ROLL_TORQUE, -1.0, 1.0)
	skier.in_tuck = sched.x
	skier.in_pop = 0.0


func _autopilot_air() -> void:
	var plan := _auto_plan()
	var t_rem := maxf(skier.time_to_land(), 0.05)
	var g := String(auto_trick.get("grab", ""))
	var grab_active := g != "" and skier.air_t > 0.2 and t_rem > float(auto_trick.get("grabrelease", "0.45"))
	if String(plan.kind) == "straight":
		# A "skilled rider": tuck to speed rotation up, spot (open up) to slow it,
		# aiming to finish the requested rotation exactly at touchdown.
		var rates := skier.air_rates()
		var want_spin := deg_to_rad(float(auto_trick.get("spinto", "0")))
		var want_flip := TAU * absf(float(auto_trick.get("flips", "0")))
		var tuck := 0.0
		if want_flip > 0.0:
			var rem := want_flip - absf(skier.air_flip)
			var need := rem / t_rem
			var fdir := signf(rates.x) if absf(rates.x) > 0.1 else -1.0
			if absf(rates.x) < need * 0.97 and rem > 0.3:
				tuck = 1.0
				skier.in_ry = fdir
			elif absf(rates.x) > need * 1.03 or rem < 0.3:
				skier.in_ry = -fdir
				tuck = 1.0 if absf(rates.x) < need else 0.0
			else:
				tuck = 1.0 if absf(rates.x) < need else 0.0
			if rem < 0.35:
				tuck = 0.0
		if want_spin > 0.0:
			var rem_s := want_spin - absf(skier.air_yaw)
			var need_s := rem_s / t_rem
			var dir := signf(rates.y) if absf(rates.y) > 0.1 else 1.0
			if absf(rates.y) < need_s * 0.97 and rem_s > 0.3:
				tuck = maxf(tuck, 1.0)
				skier.in_rx = -dir
			elif absf(rates.y) > need_s * 1.03 or rem_s < 0.3:
				skier.in_rx = dir
		skier.in_tuck = tuck
	else:
		_autopilot_tracked_air(plan)
	if auto_trick.has("shifty") and skier.air_t > 0.15 and t_rem > 0.35:
		var sdir := float(auto_trick.shifty)
		skier.in_lx = sdir
		skier.in_rx = -sdir
	if grab_active:
		# The first letters pick the hand: r, l, or lr for both.
		var both := g.begins_with("lr") or g.begins_with("rl")
		skier.in_grab_r = both or g.begins_with("r")
		skier.in_grab_l = both or g.begins_with("l")
		# e.g. rtip, rtail, rmute, rjapan, rblunt, r (safety), lr (truck driver).
		# Left-stick up/down/forward select the grab; no roll torque while grabbing.
		skier.in_ly = 0.0
		var side := 1.0 if g.begins_with("r") else -1.0
		if g.contains("tip") or g.contains("japan"):
			skier.in_ly = 1.0
		if g.contains("tail") or g.contains("blunt"):
			skier.in_ly = -1.0
		if g.contains("mute") or g.contains("japan") or g.contains("blunt"):
			skier.in_lx = -side


func _next_feature() -> Dictionary:
	var best := {}
	for f in terrain.features:
		if f.kind == "kicker" and absf(float(f.d) - auto_lane) < 3.0 and float(f.lip) > skier.pos.z - 2.0:
			if best.is_empty() or float(f.lip) < float(best.lip):
				best = f
	return best


# ------------------------------------------------------------ automation --

func _automation() -> void:
	if fps_log and game_t - _fps_t >= 1.0:
		_fps_t = game_t
		print("t=%.0f z=%.0f fps=%d prims=%d draws=%d" % [game_t, skier.pos.z, Engine.get_frames_per_second(),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
	if shots.size() > 0 and game_t >= float(shots[0]) and not _taking_shot:
		shots.pop_front()
		_take_shot()
	if quit_at > 0.0 and game_t >= quit_at and not _taking_shot:
		_end_recording()
		_flush_replay_save()
		get_tree().quit()


func _take_shot() -> void:
	_taking_shot = true
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "%s_%02d.png" % [shot_prefix, shot_idx]
	img.save_png(path)
	print("saved ", path, "  z=%.0f speed=%.0f" % [skier.pos.z, skier.speed * 3.6])
	shot_idx += 1
	_taking_shot = false


## Rendering cost presets (F3). HIGH matches project.godot.
func _apply_quality() -> void:
	var vp := get_viewport()
	vp.msaa_3d = Viewport.MSAA_2X if quality == 2 else Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if quality == 2 else Viewport.SCREEN_SPACE_AA_FXAA
	env.ssao_enabled = quality > 0
	env.glow_enabled = quality > 0
	valley_mist.visible = quality > 0
	RenderingServer.directional_shadow_atlas_set_size(4096 if quality == 2 else 2048, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(
			[RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW, RenderingServer.SHADOW_QUALITY_SOFT_LOW,
			RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM][quality])
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if quality == 0 \
			else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = [200.0, 300.0, 360.0][quality]


# ----------------------------------------------------------------- save --

func _load_best() -> void:
	var cf := ConfigFile.new()
	if cf.load(SAVE_PATH) == OK:
		best_time = cf.get_value("race", "best", -1.0)
		pace.load_best(cf.get_value("race", RacePace.SAVE_KEY, PackedFloat64Array()))
		best_score = cf.get_value("park", "best", 0)
		quality = clampi(cf.get_value("settings", "quality", quality), 0, QUALITY_NAMES.size() - 1)
		hud.blur_enabled = cf.get_value("settings", "speed_blur", hud.blur_enabled)
		hud.set_hints(cf.get_value("settings", "hints", hud.hints_enabled))
		if _assist_override < 0:
			assist = clampi(cf.get_value("settings", "assist", assist), 0, ASSIST_NAMES.size() - 1)
			skier.assist = assist
			hud.set_assist(ASSIST_NAMES[assist])


## Capture live values now, write after input/simulation (including on a
## finish tick). Replay settings and scores never enter this snapshot.
func _save_config() -> void:
	if autopilot or _play != null:
		return
	var changes := ConfigFile.new()
	changes.set_value("race", "best", best_time)
	if not pace.best.is_empty():
		changes.set_value("race", RacePace.SAVE_KEY, pace.best)
	changes.set_value("park", "best", best_score)
	changes.set_value("settings", "quality", quality)
	changes.set_value("settings", "speed_blur", hud.blur_enabled)
	changes.set_value("settings", "hints", hud.hints_enabled)
	changes.set_value("settings", "assist", assist)
	_write_config.call_deferred(changes)


func _write_config(changes: ConfigFile) -> void:
	# Merge rather than overwriting unrelated settings or old splits.
	var cf := ConfigFile.new()
	cf.load(SAVE_PATH)
	for section in changes.get_sections():
		for key in changes.get_section_keys(section):
			cf.set_value(section, key, changes.get_value(section, key))
	var err := cf.save(SAVE_PATH)
	if err != OK:
		push_error("Could not save Summit Line profile: " + error_string(err))
