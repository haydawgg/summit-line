extends MultiMeshInstance3D
## Ground spray in world space. One sample ejects a packet of powder and
## ice grains. No per-particle nodes, collision queries or physics RNG.

const PACKET := 12
const CAPACITY := 40
const INTERVAL := 1.0 / 60.0
const LIFETIME := 0.60

var _material := ShaderMaterial.new()
var _last := -1.0
var _next := 0


func _init() -> void:
	top_level = true
	layers = 2
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_material.shader = preload("res://shaders/snow_wake.gdshader")
	var noise := FastNoiseLite.new()
	noise.frequency = 0.09
	noise.seed = 672
	var texture := NoiseTexture2D.new()
	texture.width = 128
	texture.height = 128
	texture.seamless = true
	texture.noise = noise
	_material.set_shader_parameter("grain", texture)
	_material.set_shader_parameter("lifetime", LIFETIME)
	_material.set_shader_parameter("packet", float(PACKET))
	var quad := QuadMesh.new()
	quad.material = _material
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = quad
	multimesh.instance_count = CAPACITY * PACKET
	clear()


func clear() -> void:
	_last = -1.0
	_next = 0
	multimesh.visible_instance_count = 0
	visible = false


## A right turn throws snow left. A flat speed check has almost no
## turning force, so use the direction of lateral slip instead.
static func signed_power(speed: float, turn: float, scrape: float, slip: float) -> float:
	var power := minf(1.0, absf(turn) * 0.78 + scrape) * smoothstep(2.0, 11.0, speed)
	var side := signf(slip) if absf(slip) > 0.4 else (-1.0 if turn > 0.0 else 1.0)
	return power * side


## Called on the fixed simulation clock. The slope basis follows the skis
## rather than the camera. Reverse both horizontal axes when skiing switch.
func sample(t: float, origin: Vector3, skis: Basis, velocity: Vector3, turn: float, scrape: float) -> void:
	if t - _last < INTERVAL - 1e-8:
		return
	if velocity.dot(skis.z) < 0.0:
		skis = Basis(-skis.x, skis.y, -skis.z)
	var motion := skis.transposed() * velocity
	var power := signed_power(velocity.length(), turn, scrape, motion.x)
	if absf(power) < 0.06:
		return
	# Reset even if the gap between two render frames spans expiry.
	if t - _last >= LIFETIME:
		clear()
	var stamp := Transform3D(skis, origin)
	var data := Color(t, power, motion.x, motion.z)
	for i in PACKET:
		multimesh.set_instance_transform(_next + i, stamp)
		multimesh.set_instance_custom_data(_next + i, data)
	_next = (_next + PACKET) % multimesh.instance_count
	multimesh.visible_instance_count = mini(multimesh.visible_instance_count + PACKET, multimesh.instance_count)
	# Cover the last 0.6 s of travel plus the shader's ballistic offsets.
	custom_aabb = AABB(origin - Vector3.ONE * 42.0, Vector3.ONE * 84.0)
	_last = t
	visible = true


func draw_at(t: float) -> void:
	if not visible:
		return
	if t - _last >= LIFETIME:
		clear()
	else:
		_material.set_shader_parameter("clock", t)
