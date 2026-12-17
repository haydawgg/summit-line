extends SceneTree
## Run with godot --headless --path ski_game --script res://tests/snow_wake.gd

const Wake := preload("res://scripts/snow_wake.gd")
const DT := preload("res://scripts/main.gd").SUBSTEP
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _check_packet_layout(w: Wake) -> void:
	var card := QuadMesh.new().get_mesh_arrays()
	var packet := w.multimesh.mesh.surface_get_arrays(0)
	var card_positions: PackedVector3Array = card[Mesh.ARRAY_VERTEX]
	var card_uv: PackedVector2Array = card[Mesh.ARRAY_TEX_UV]
	var card_indices: PackedInt32Array = card[Mesh.ARRAY_INDEX]
	var positions: PackedVector3Array = packet[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = packet[Mesh.ARRAY_TEX_UV]
	var slots: PackedVector2Array = packet[Mesh.ARRAY_TEX_UV2]
	var indices: PackedInt32Array = packet[Mesh.ARRAY_INDEX]
	_check(positions.size() == card_positions.size() * Wake.PACKET
			and indices.size() == card_indices.size() * Wake.PACKET, "Packet lost spray geometry")
	for slot in Wake.PACKET:
		var offset := slot * card_positions.size()
		for i in card_positions.size():
			_check(positions[offset + i] == card_positions[i] and uvs[offset + i] == card_uv[i]
					and slots[offset + i].x == float(slot), "Packet changed a card vertex, UV or slot")
		for i in card_indices.size():
			_check(indices[slot * card_indices.size() + i] == offset + card_indices[i],
					"Packet changed card draw order")


func _run() -> void:
	var force := Wake.signed_power(20.0, 1.0, 0.0, 0.0)
	_check(force < 0.0 and force == -Wake.signed_power(20.0, -1.0, 0.0, 0.0),
			"Carve spray did not mirror to the outside edge")
	_check(Wake.signed_power(16.0, 0.0, 1.0, -6.0) < 0.0
			and Wake.signed_power(16.0, 0.0, 1.0, 6.0) > 0.0, "Skid ignored lateral slip")
	_check(Wake.signed_power(1.8, 1.0, 1.0, 0.0) == 0.0
			and Wake.signed_power(22.0, 0.0, 0.0, 0.0) == 0.0, "Idle or glide kicked up spray")
	var w := Wake.new()
	root.add_child(w)
	_check_packet_layout(w)
	for tick in 480:
		w.sample(tick * DT, Vector3.ZERO, Basis.IDENTITY, Vector3.BACK * 20.0, 1.0, 0.0)
		if tick == 239:
			_check(w._next == 60 % Wake.CAPACITY, "Unexpected emission rate")
	_check(w.multimesh.visible_instance_count == Wake.CAPACITY, "Pool is not bounded")
	w.draw_at(2.0 + Wake.LIFETIME)
	_check(not w.visible and w.multimesh.visible_instance_count == 0, "Spray failed to dissipate")
	w.free()

	var s := Skier.new()
	root.add_child(s)
	s.terrain = Terrain.new(true)
	s.controls = true
	var start := s.terrain.course_point(25.0)
	for switch in [false, true]:
		s.respawn(start, 0.0, 16.0, switch)
		_check(not s._wake.visible, "Spray persisted across respawn")
		s.in_brake = 1.0
		for i in 72:
			s.step(DT)
		_check(s._wake.visible and s._wake.top_level, "No world-space speed-check spray")
		var last := s._wake._last
		s._do_pop(1.0)
		for i in 24:
			s.step(DT)
		_check(s.airborne and last == s._wake._last, "New spray emitted in the air")
	s.free()
	print("Snow wake ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
