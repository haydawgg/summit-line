extends MultiMeshInstance3D
## Ground spray in world space. One sample ejects a packet of powder and
## ice grains. No per-particle nodes, collision queries or physics RNG.

const PACKET := 12
const CAPACITY := 40
const INTERVAL := 1.0 / 60.0
const LIFETIME := 0.60

static var _packet_mesh: ArrayMesh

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
	if not _packet_mesh:
		_packet_mesh = _make_packet_mesh()
	material_override = _material
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = _packet_mesh
	multimesh.instance_count = CAPACITY
	clear()


# A packet's cards share one birth time, ski basis and velocity. Bake their
# local IDs into UV2 so that one MultiMesh entry can stamp all twelve at once.
static func _make_packet_mesh() -> ArrayMesh:
	var card := QuadMesh.new().get_mesh_arrays()
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var slots := PackedVector2Array()
	var indices := PackedInt32Array()
	for slot in PACKET:
		var first := vertices.size()
		vertices.append_array(card[Mesh.ARRAY_VERTEX])
		uvs.append_array(card[Mesh.ARRAY_TEX_UV])
		for _vertex in card[Mesh.ARRAY_VERTEX]:
			slots.append(Vector2(slot, 0))
		for index: int in card[Mesh.ARRAY_INDEX]:
			indices.append(first + index)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = slots
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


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
	multimesh.set_instance_transform(_next, stamp)
	multimesh.set_instance_custom_data(_next, data)
	_next = (_next + 1) % CAPACITY
	multimesh.visible_instance_count = mini(multimesh.visible_instance_count + 1, CAPACITY)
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
