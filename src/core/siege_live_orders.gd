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


static func encode(world: SimWorld, owner: SiegeSession, cmd: SimCommand) -> PackedInt64Array:
	var p := PackedInt64Array()
	if cmd == null or cmd.tick != world.tick + 1 or not cmd.validate(world).is_empty():
		return p
	if cmd is AssaultPlayerCommand:
		return _support(cmd as AssaultPlayerCommand, owner)
	if cmd is MoveCommand and cmd.get_kind() in ["move", "attack_move"]:
		var move := cmd as MoveCommand
		if (
			move.queued
			or (
				move.arrangement
				not in [FormationPlan.Arrangement.LINE, FormationPlan.Arrangement.COLUMN]
			)
		):
			return p
		var assault := move is AttackMoveCommand
		if assault and move.squad_ids.size() == 1 and move.point == world.siege.keep.point:
			return PackedInt64Array([C.ATTACK_MOVE, move.squad_ids[0], move.point.x, move.point.y])
		var coords := (
			PackedFloat32Array([move.point.x, move.point.y]).to_byte_array().to_int32_array()
		)
		p.append_array(
			PackedInt64Array(
				[
					C.LINE_ATTACK if assault else C.LINE_MOVE,
					move.squad_ids.size(),
					coords[0],
					coords[1]
				]
			)
		)
		for id in move.squad_ids:
			p.append_array(PackedInt64Array([id, move.arrangement]))
	elif cmd is AttackCommand or cmd is SetFormationCommand:
		var selected := cmd as SquadCommand
		if cmd is AttackCommand and (cmd as AttackCommand).queued:
			return p
		var focus := cmd is AttackCommand
		var argument := (
			(cmd as AttackCommand).target_id
			if focus
			else int((cmd as SetFormationCommand).formation)
		)
		p.append_array(PackedInt64Array([C.SELECT_TARGET if focus else C.SET_RANKS, argument]))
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
	var part := encode(world, owner, cmd)
	if part.is_empty():
		return false
	var candidate := packet + part
	if not owner._native.call(&"accepts", owner._generation, world.tick + 1, candidate):
		return false
	if not world.queue_command(cmd):
		return false
	packet.append_array(part)
	return true
