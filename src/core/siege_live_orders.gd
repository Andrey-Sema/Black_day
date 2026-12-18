extends RefCounted
## Replay remains in normal game commands. Accepted packets for the owner are
## derived from the same command objects, never a separately replayed input.
const C = SiegeSession.Command
const A = AssaultPlayerCommand.Action
const FIRES := [C.FREE_FIRE, C.VOLLEY, C.HOLD_FIRE]


static func _support(cmd: AssaultPlayerCommand, owner: SiegeSession) -> PackedInt64Array:
	match cmd.action:
		A.ADVANCE:
			return PackedInt64Array([C.ADVANCE_ENGINE, cmd.engine_id, cmd.section, 0])
		A.HOLD:
			return PackedInt64Array([C.HOLD_ENGINE, cmd.engine_id])
		A.HIRE:
			return PackedInt64Array([C.HIRE, owner._quotes.get(cmd.kind, -1)])
		A.BUY_ENGINE:
			return PackedInt64Array([C.BUY_ENGINE, SiegeSession.ENGINES.find(cmd.kind)])
		A.BUILD_CAMP:
			if cmd.point.round() == cmd.point:
				return PackedInt64Array(
					[
						C.BUILD_CAMP,
						StoryFieldCamp.BUILDINGS.find(cmd.kind),
						cmd.point.x,
						cmd.point.y
					]
				)
	return PackedInt64Array()


## Defense ABI accepts a single unambiguous order per tick. Do not flatten
## a group order, discard a fractional destination or reinterpret a queue.
static func _defense(cmd: SimCommand) -> PackedInt64Array:
	if cmd is HeroCommand:
		return PackedInt64Array([C.HERO_RALLY, (cmd as HeroCommand).squad_id])
	if cmd is SiegeCommand:
		var action := cmd as SiegeCommand
		if action.operation in SiegeCommand.GATE_ACTIONS:
			var gates := [C.OPEN, C.CLOSE, C.RAISE, C.LOWER]
			return PackedInt64Array([gates[action.operation], action.target])
		if action.operation == SiegeCommand.Action.MOUNT and action.squad_ids.size() == 1:
			return PackedInt64Array([C.MOUNT, action.squad_ids[0], action.target, 0])
	if cmd is SetFireModeCommand:
		var fire := cmd as SetFireModeCommand
		if fire.squad_ids.size() == 1:
			return PackedInt64Array([FIRES[fire.fire_mode], fire.squad_ids[0]])
	if cmd is AttackCommand:
		var attack := cmd as AttackCommand
		if not attack.queued and attack.squad_ids.size() == 1:
			return PackedInt64Array([C.ATTACK, attack.squad_ids[0], attack.target_id, 0])
		var p := PackedInt64Array(
			[C.NEXT_TARGET if attack.queued else C.SELECT_TARGET, attack.target_id]
		)
		for id in attack.squad_ids:
			p.append_array(PackedInt64Array([id, 0]))
		return p
	if cmd is MoveCommand and cmd.get_kind() in ["move", "attack_move", "retreat"]:
		var move := cmd as MoveCommand
		if (
			not move.queued
			and move.arrangement == FormationPlan.Arrangement.LINE
			and move.squad_ids.size() == 1
			and move.point == move.point.round()
		):
			var op := C.MOVE
			if move is AttackMoveCommand:
				op = C.ATTACK_MOVE
			elif move is RetreatCommand:
				op = C.RETREAT
			return PackedInt64Array([op, move.squad_ids[0], move.point.x, move.point.y])
		return _formation_travel(move)
	return PackedInt64Array()


static func _formation_travel(move: MoveCommand) -> PackedInt64Array:
	var op := C.NEXT_LINE if move.queued else C.LINE_MOVE
	if move is RetreatCommand:
		op = C.NEXT_RETREAT if move.queued else C.LINE_RETREAT
	elif move is AttackMoveCommand:
		op = C.NEXT_ASSAULT if move.queued else C.LINE_ATTACK
	var coords := PackedFloat32Array([move.point.x, move.point.y]).to_byte_array().to_int32_array()
	var p := PackedInt64Array([op, move.squad_ids.size(), coords[0], coords[1]])
	for id in move.squad_ids:
		p.append_array(PackedInt64Array([id, move.arrangement]))
	return p


static func encode(world: SimWorld, owner: SiegeSession, cmd: SimCommand) -> PackedInt64Array:
	var p := PackedInt64Array()
	if cmd == null or cmd.tick != world.tick + 1 or not cmd.validate(world).is_empty():
		return p
	if world.assault_player == null:
		return _defense(cmd)
	if cmd is AssaultPlayerCommand:
		return _support(cmd as AssaultPlayerCommand, owner)
	if cmd is MoveCommand and cmd.get_kind() in ["move", "attack_move", "retreat"]:
		var move := cmd as MoveCommand
		var op := C.NEXT_LINE if move.queued else C.LINE_MOVE
		if move is RetreatCommand:
			op = C.NEXT_RETREAT if move.queued else C.LINE_RETREAT
		elif move is AttackMoveCommand:
			op = C.NEXT_ASSAULT if move.queued else C.LINE_ATTACK
		if (
			op == C.LINE_ATTACK
			and move.squad_ids.size() == 1
			and move.point == world.siege.keep.point
			and (
				move.arrangement
				in [FormationPlan.Arrangement.LINE, FormationPlan.Arrangement.COLUMN]
			)
		):
			return PackedInt64Array([C.ATTACK_MOVE, move.squad_ids[0], move.point.x, move.point.y])
		return _formation_travel(move)
	if cmd is AttackCommand or cmd is SetFormationCommand or cmd is SetStanceCommand:
		var selected := cmd as SquadCommand
		if cmd is AttackCommand:
			var attack := cmd as AttackCommand
			p.append_array(
				PackedInt64Array(
					[C.NEXT_TARGET if attack.queued else C.SELECT_TARGET, attack.target_id]
				)
			)
		elif cmd is SetStanceCommand:
			p.append_array(PackedInt64Array([C.SET_STANCE, (cmd as SetStanceCommand).stance]))
		else:
			p.append_array(PackedInt64Array([C.SET_RANKS, (cmd as SetFormationCommand).formation]))
		for id in selected.squad_ids:
			p.append_array(PackedInt64Array([id, 0]))
	elif cmd is SetFireModeCommand:
		var fire := cmd as SetFireModeCommand
		for id in fire.squad_ids:
			p.append_array(PackedInt64Array([FIRES[fire.fire_mode], id]))
	return p


static func queue(
	world: SimWorld, owner: SiegeSession, cmd: SimCommand, packet: PackedInt64Array
) -> bool:
	if world.assault_player == null and not packet.is_empty():
		return false
	var part := encode(world, owner, cmd)
	if part.is_empty():
		return false
	var candidate := packet + part
	if not packet.is_empty() and packet[0] >= C.LINE_MOVE and part[0] >= C.LINE_MOVE:
		if packet[0] == C.SQUAD_BATCH:
			candidate = packet.duplicate()
			candidate[1] += 1
		else:
			candidate = PackedInt64Array([C.SQUAD_BATCH, 2, packet.size(), 0]) + packet
		candidate.append_array(PackedInt64Array([part.size(), 0]))
		candidate.append_array(part)
	if not owner._native.call(&"accepts", owner._generation, world.tick + 1, candidate):
		return false
	if not world.queue_command(cmd):
		return false
	packet.clear()
	packet.append_array(candidate)
	return true
