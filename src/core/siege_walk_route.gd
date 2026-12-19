extends RefCounted
## Optional native sidecar and checked state for a reserved rampart walk.


static func _bits(value: float) -> int:
	var packet := PackedByteArray()
	packet.resize(8)
	packet.encode_double(0, value)
	return packet.decode_s64(0)


static func record(w: SimWorld, out: PackedInt64Array) -> void:
	var walks: Array[SimSquad] = []
	for squad in w.squads:
		if squad.is_alive() and not squad.wall_walk_path.is_empty():
			walks.append(squad)
	if walks.is_empty():
		return
	out.append_array(PackedInt64Array([0x57414c4b, walks.size()]))
	for s in walks:
		out.append_array(
			PackedInt64Array(
				[
					s.id,
					s.wall_walk_target,
					_bits(s.wall_walk_end.x),
					_bits(s.wall_walk_end.y),
					s.wall_walk_path.size()
				]
			)
		)
		for id in s.wall_walk_path:
			out.append(id)


static func apply(w: SimWorld, rows: PackedFloat64Array) -> bool:
	if rows.size() % 4 != 0:
		return false
	for at in range(0, rows.size(), 4):
		var squad := w.get_squad(int(rows[at]))
		var target := int(rows[at + 1])
		var point := Vector2(rows[at + 2], rows[at + 3])
		if squad == null or not squad.wall_walk_path.has(target) or not point.is_finite():
			return false
		squad.wall_walk_target = target
		squad.wall_walk_end = point
	return true
