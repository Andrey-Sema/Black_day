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
static func _defense(w: SimWorld, cmd: SimCommand) -> PackedInt64Array:
	if cmd is HeroCommand:
		return PackedInt64Array([C.HERO_RALLY, (cmd as HeroCommand).squad_id])
	if cmd is SortieCommand:
		return _sortie(cmd as SortieCommand)
	if cmd is FormLineCommand:
		return _draw_front(cmd as FormLineCommand)
	if cmd is SiegeCommand:
		var action := cmd as SiegeCommand
		if action.operation in SiegeCommand.GATE_ACTIONS:
			var gates := [C.OPEN, C.CLOSE, C.RAISE, C.LOWER]
			return PackedInt64Array([gates[action.operation], action.target])
		if action.operation == SiegeCommand.Action.AIM_TOWER and not action.point.is_finite():
			var settings := w.siege.catalog
			if (
				settings.number("tower_aim_step") == 15
				and settings.number("tower_aim_limit") == 60
				and settings.number("tower_aim_seconds") * SimWorld.TICK_RATE == 30
			):
				var turn := -1 if action.profile == SiegeCommand.AIM_LEFT else 1
				return PackedInt64Array([C.TURN_BATTERY, action.target, action.spot, turn])
		if action.squad_ids.size() == 1:
			if action.operation == SiegeCommand.Action.MOUNT:
				return PackedInt64Array([C.MOUNT, action.squad_ids[0], action.target, 0])
			if action.operation == SiegeCommand.Action.ATTACK_ENGINE:
				return PackedInt64Array([C.DEFENDER_ENGINE, action.squad_ids[0], action.target, 0])
			if action.operation == SiegeCommand.Action.IGNITE_TRAP:
				return PackedInt64Array([C.LIGHT_TAR, action.squad_ids[0], action.target, 0])
	if cmd is SetFireModeCommand:
		var fire := cmd as SetFireModeCommand
		if fire.squad_ids.size() == 1:
			return PackedInt64Array([FIRES[fire.fire_mode], fire.squad_ids[0]])
		var batch := PackedInt64Array([C.FIRE_GROUP, FIRES[fire.fire_mode]])
		for id in fire.squad_ids:
			batch.append_array(PackedInt64Array([id, 0]))
		return batch
	if cmd is SetFormationCommand or cmd is SetStanceCommand:
		var selected := cmd as SquadCommand
		var p := PackedInt64Array()
		if cmd is SetStanceCommand:
			p.append_array(PackedInt64Array([C.SET_STANCE, (cmd as SetStanceCommand).stance]))
		else:
			p.append_array(PackedInt64Array([C.SET_RANKS, (cmd as SetFormationCommand).formation]))
		for id in selected.squad_ids:
			p.append_array(PackedInt64Array([id, 0]))
		return p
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


static func _draw_front(draw: FormLineCommand) -> PackedInt64Array:
	if not draw.resize:
		return PackedInt64Array()
	var bits := PackedFloat32Array([draw.start.x, draw.start.y, draw.end.x, draw.end.y])
	var xy := bits.to_byte_array().to_int32_array()
	var rows := PackedInt64Array(
		[C.DRAW_FRONT, draw.squad_ids.size(), int(draw.queued), 0, xy[0], xy[1], xy[2], xy[3]]
	)
	for id in draw.squad_ids:
		rows.append_array(PackedInt64Array([id, 0]))
	return rows


static func _sortie(order: SortieCommand) -> PackedInt64Array:
	var back := RetreatCommand.create(
		order.tick, order.squad_ids, order.rally, FormationPlan.Arrangement.LINE, order.queued
	)
	var out := AttackMoveCommand.create(
		order.tick, order.squad_ids, order.point, order.arrangement, true
	)
	var first := _formation_travel(back)
	var second := _formation_travel(out)
	return (
		PackedInt64Array([C.SORTIE_PLAN, 2, first.size(), 0])
		+ first
		+ PackedInt64Array([second.size(), 0])
		+ second
	)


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
		return _defense(world, cmd)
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
	var part := encode(world, owner, cmd)
	if part.is_empty():
		return false
	var first := packet
	if not packet.is_empty() and world.assault_player == null:
		first = _as_batched_squad(packet)
		part = _as_batched_squad(part)
		if first.is_empty() or part.is_empty():
			return false
	var candidate := first + part
	if not first.is_empty() and first[0] >= C.LINE_MOVE and part[0] >= C.LINE_MOVE:
		if first[0] == C.SQUAD_BATCH:
			candidate = first.duplicate()
			candidate[1] += 1
		else:
			candidate = PackedInt64Array([C.SQUAD_BATCH, 2, first.size(), 0]) + first
		candidate.append_array(PackedInt64Array([part.size(), 0]))
		candidate.append_array(part)
	if not owner._native.call(&"accepts", owner._generation, world.tick + 1, candidate):
		return false
	if not world.queue_command(cmd):
		return false
	packet.clear()
	packet.append_array(candidate)
	return true


## Old compact inputs stay compact when sent alone. Inside a squad batch,
## use the native formation ABI so the dry-run and real issue share one planner.
static func _as_batched_squad(p: PackedInt64Array) -> PackedInt64Array:
	if p[0] in [C.MOVE, C.ATTACK_MOVE, C.RETREAT]:
		var op := {C.MOVE: C.LINE_MOVE, C.ATTACK_MOVE: C.LINE_ATTACK, C.RETREAT: C.LINE_RETREAT}
		var bits := PackedFloat32Array([p[2], p[3]]).to_byte_array().to_int32_array()
		return PackedInt64Array(
			[op[p[0]], 1, bits[0], bits[1], p[1], FormationPlan.Arrangement.LINE]
		)
	if p[0] == C.ATTACK:
		return PackedInt64Array([C.SELECT_TARGET, p[2], p[1], 0])
	if (
		p[0]
		in [
			C.LINE_MOVE,
			C.LINE_ATTACK,
			C.LINE_RETREAT,
			C.NEXT_LINE,
			C.NEXT_ASSAULT,
			C.NEXT_RETREAT,
			C.SELECT_TARGET,
			C.NEXT_TARGET,
			C.SQUAD_BATCH,
			C.DRAW_FRONT
		]
	):
		return p
	return PackedInt64Array()
