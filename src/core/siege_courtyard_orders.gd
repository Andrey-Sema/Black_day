extends RefCounted
## Raven ground orders only. Hero and wall commands retain their own path.
const C = SiegeSession.Command
const LINE := FormationPlan.Arrangement.LINE
const COLUMN := FormationPlan.Arrangement.COLUMN
const MAX_BATCH: int = 16
# Internal command envelope, not a capability version or a display notice.
const COURTYARD_PAIR := 40
const CONTROLS := [C.OPEN, C.CLOSE, C.HOLD_FIRE]


static func candidate(
	world: SimWorld, cmd: SimCommand, pending: PackedInt64Array, encoded: PackedInt64Array
) -> PackedInt64Array:
	var move := _move(world, cmd)
	if pending.is_empty():
		return move
	if pending[0] in CONTROLS and _single_line(move):
		var earlier := (
			world._pending.back() as SimCommand if not world._pending.is_empty() else null
		)
		var first := _tag_gate(earlier, pending)
		return PackedInt64Array([COURTYARD_PAIR, first.size()]) + first + move
	if not encoded.is_empty() and encoded[0] in CONTROLS:
		var first := _formation(pending)
		if _single_line(first):
			var second := _tag_gate(cmd, encoded)
			return PackedInt64Array([COURTYARD_PAIR, first.size()]) + first + second
	if move.is_empty():
		return move
	var batch := _prefix(pending)
	if batch.is_empty():
		return batch
	batch.append_array(PackedInt64Array([move.size(), 0]))
	batch.append_array(move)
	return batch


static func _move(world: SimWorld, cmd: SimCommand) -> PackedInt64Array:
	if (
		not cmd is MoveCommand
		or cmd.get_kind() != "move"
		or cmd.tick != world.tick + 1
		or not cmd.validate(world).is_empty()
	):
		return PackedInt64Array()
	var move := cmd as MoveCommand
	if move.arrangement not in [LINE, COLUMN]:
		return PackedInt64Array()
	var bits := _bits(move.point.x, move.point.y)
	var order := PackedInt64Array(
		[C.NEXT_LINE if move.queued else C.LINE_MOVE, move.squad_ids.size(), bits[0], bits[1]]
	)
	for id in move.squad_ids:
		order.append(id)
		order.append(move.arrangement)
	return order


static func _tag_gate(cmd: SimCommand, packet: PackedInt64Array) -> PackedInt64Array:
	if not cmd is SiegeCommand or packet[0] not in [C.OPEN, C.CLOSE]:
		return packet
	# Keep optional player-selection chatter in this new paired route only.
	var tagged := packet.duplicate()
	for id in (cmd as SiegeCommand).squad_ids:
		tagged.append_array(PackedInt64Array([id, 0]))
	return tagged


static func _single_line(packet: PackedInt64Array) -> bool:
	return (
		packet.size() == 6
		and packet[0] in [C.LINE_MOVE, C.NEXT_LINE]
		and packet[1] == 1
		and packet[5] == LINE
	)


static func _prefix(pending: PackedInt64Array) -> PackedInt64Array:
	if pending[0] == C.SQUAD_BATCH:
		if pending[1] >= MAX_BATCH:
			return PackedInt64Array()
		var batch := pending.duplicate()
		batch[1] += 1
		return batch
	var first := _formation(pending)
	if first.is_empty():
		return first
	return PackedInt64Array([C.SQUAD_BATCH, 2, first.size(), 0]) + first


static func _formation(pending: PackedInt64Array) -> PackedInt64Array:
	if pending[0] == C.MOVE:
		var bits := _bits(float(pending[2]), float(pending[3]))
		return PackedInt64Array([C.LINE_MOVE, 1, bits[0], bits[1], pending[1], LINE])
	if pending[0] in [C.LINE_MOVE, C.NEXT_LINE]:
		return pending
	return PackedInt64Array()


static func _bits(x: float, y: float) -> PackedInt32Array:
	# Existing formation ABI transports the binary32 Vector2 components, not rounded pixels.
	return PackedFloat32Array([x, y]).to_byte_array().to_int32_array()
