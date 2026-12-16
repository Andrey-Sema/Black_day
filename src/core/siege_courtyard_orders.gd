extends RefCounted
## Additional Raven ground orders only. Hero, gate and wall commands retain their own path.
const C = SiegeSession.Command
const LINE := FormationPlan.Arrangement.LINE
const MAX_BATCH: int = 16


static func candidate(
	world: SimWorld, cmd: SimCommand, pending: PackedInt64Array
) -> PackedInt64Array:
	if (
		not cmd is MoveCommand
		or cmd.get_kind() != "move"
		or cmd.tick != world.tick + 1
		or not cmd.validate(world).is_empty()
	):
		return PackedInt64Array()
	var move := cmd as MoveCommand
	if move.arrangement != LINE:
		return PackedInt64Array()
	var bits := _bits(move.point.x, move.point.y)
	var order := PackedInt64Array(
		[C.NEXT_LINE if move.queued else C.LINE_MOVE, move.squad_ids.size(), bits[0], bits[1]]
	)
	for id in move.squad_ids:
		order.append(id)
		order.append(LINE)
	if pending.is_empty():
		return order
	var batch := _prefix(pending)
	if batch.is_empty():
		return batch
	batch.append_array(PackedInt64Array([order.size(), 0]))
	batch.append_array(order)
	return batch


static func _prefix(pending: PackedInt64Array) -> PackedInt64Array:
	if pending[0] == C.SQUAD_BATCH:
		if pending[1] >= MAX_BATCH:
			return PackedInt64Array()
		var batch := pending.duplicate()
		batch[1] += 1
		return batch
	var first := pending
	if first[0] == C.MOVE:
		var bits := _bits(float(first[2]), float(first[3]))
		first = PackedInt64Array([C.LINE_MOVE, 1, bits[0], bits[1], first[1], LINE])
	elif first[0] not in [C.LINE_MOVE, C.NEXT_LINE]:
		return PackedInt64Array()
	return PackedInt64Array([C.SQUAD_BATCH, 2, first.size(), 0]) + first


static func _bits(x: float, y: float) -> PackedInt32Array:
	# Existing formation ABI transports the binary32 Vector2 components, not rounded pixels.
	return PackedFloat32Array([x, y]).to_byte_array().to_int32_array()
