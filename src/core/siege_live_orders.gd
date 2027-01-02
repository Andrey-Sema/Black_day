extends RefCounted
## Replay remains in normal game commands. Accepted packets for the owner are
## derived from the same command objects, never a separately replayed input.
const C = SiegeSession.Command
const A = AssaultPlayerCommand.Action
# Internal envelope; the public Replay stores the original commands, not this opcode.
const DEFENSE_PAIR := C.LIGHT_TAR + 1
const MOUNT_COMPANY := DEFENSE_PAIR + 1
const SAPPER_REPAIR := MOUNT_COMPANY + 1
const RAID_HIRE := SAPPER_REPAIR + 1
const FOCUS_BATTERY := RAID_HIRE + 1
const COMPACT_POST := FOCUS_BATTERY + 1
const TRIAL := COMPACT_POST + 1
const ORDER_LIST := TRIAL + 1
# Unlike the old raw diagnostic packet, retain the player's exact quoted price.
const QUOTED_RAID_HIRE := ORDER_LIST + 1
const RAID_REFUSALS := [
	"",
	"This squad is unavailable.",
	"No more squads tonight: slots already reserved.",
	"Raid hire price changed. Wait for the next tick and confirm the new quote.",
	"Not enough gold after the pending raid hires.",
	"No room for more soldiers in the C++ battle.",
	"Unpriced raid hires cannot be combined with other orders.",
	"Invalid raid hire order.",
	"No free ground for another squad."
]
const PAIR_CONTROLS := [C.OPEN, C.CLOSE, C.HOLD_FIRE]
const FIRES := [C.FREE_FIRE, C.VOLLEY, C.HOLD_FIRE]

## The owner's DEFENDER_ENGINE modes 1–3, in order (SiegeOrders._engine_task).
const ENGINE_WORK: Array[SiegeCommand.Action] = [
	SiegeCommand.Action.PUSH, SiegeCommand.Action.IGNITE_ENGINE, SiegeCommand.Action.COUNTERMINE
]

## Why queue() last said no: a note for the reports, nothing reads it to decide.
static var refusal := ""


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


## Encode one user command without flattening the group, dropping a
## fractional destination or reinterpreting Shift.
static func _defense(w: SimWorld, cmd: SimCommand) -> PackedInt64Array:
	if cmd is BatteryFocusCommand:
		var focus := cmd as BatteryFocusCommand
		return PackedInt64Array([FOCUS_BATTERY, focus.site, focus.engine_id, 0])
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
		if action.operation == SiegeCommand.Action.MOUNT and action.squad_ids.size() == 2:
			return PackedInt64Array(
				[MOUNT_COMPANY, action.target, action.squad_ids[0], 0, action.squad_ids[1], 0]
			)
		if action.squad_ids.size() == 1:
			if action.operation == SiegeCommand.Action.MOUNT:
				return PackedInt64Array([C.MOUNT, action.squad_ids[0], action.target, 0])
			if action.operation == SiegeCommand.Action.ATTACK_ENGINE:
				return PackedInt64Array([C.DEFENDER_ENGINE, action.squad_ids[0], action.target, 0])
			var work := ENGINE_WORK.find(action.operation)
			if work >= 0:
				return PackedInt64Array(
					[C.DEFENDER_ENGINE, action.squad_ids[0], action.target, work + 1]
				)
			if action.operation == SiegeCommand.Action.IGNITE_TRAP:
				return PackedInt64Array([C.LIGHT_TAR, action.squad_ids[0], action.target, 0])
			if action.operation == SiegeCommand.Action.REPAIR:
				return PackedInt64Array([SAPPER_REPAIR, action.squad_ids[0], action.target, 0])
			if action.operation == SiegeCommand.Action.COMPACT_RANGED_POST:
				return PackedInt64Array([COMPACT_POST, action.squad_ids[0]])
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
	if cmd is TestCommand:
		var test := cmd as TestCommand
		return PackedInt64Array([TRIAL, test.order, test.amount, test.side])
	if world.assault_player == null:
		if cmd is RaidHireCommand:
			return _raid_packet(owner, cmd as RaidHireCommand)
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
	var ways := _ways(world, owner, cmd)
	if ways.is_empty():
		return _refused(cmd, world, "the C++ battle has no such order for this selection")
	if cmd is RaidHireCommand:
		var problem := raid_pending_refusal(world, owner, cmd as RaidHireCommand)
		if not problem.is_empty():
			return _refused(cmd, world, problem)
	var candidate := _admitted(world, owner, cmd, packet, ways)
	if candidate.is_empty():
		return _refused(cmd, world, "C++ refused it: %s" % SiegeRefusal.native())
	if not world.queue_command(cmd):
		return _refused(cmd, world, "the world refused it")
	refusal = ""
	packet.clear()
	packet.append_array(candidate)
	return true


## Whether the owner would take [param cmd] now; nothing is given.
static func takes(world: SimWorld, owner: SiegeSession, cmd: SimCommand) -> bool:
	if (
		cmd is RaidHireCommand
		and not raid_pending_refusal(world, owner, cmd as RaidHireCommand).is_empty()
	):
		return false
	var ways := _ways(world, owner, cmd)
	return not _admitted(world, owner, cmd, PackedInt64Array(), ways).is_empty()


static func raid_refusal(reason: int) -> String:
	return (
		RAID_REFUSALS[reason]
		if reason >= 0 and reason < RAID_REFUSALS.size()
		else "Invalid raid hire order."
	)


static func _raid_packet(owner: SiegeSession, cmd: RaidHireCommand) -> PackedInt64Array:
	var offer: int = owner._quotes.get(cmd.profile, -1)
	return (
		PackedInt64Array([QUOTED_RAID_HIRE, offer, cmd.price, 0])
		if offer >= 0
		else PackedInt64Array()
	)


## This projection of the requested leaves contains no predicted resources.
## The owner reserves its own remaining room, kits, purse and actor arena in
## the same ordered plan that validates the actual command batch.
## Available to the panel as a read-only reason, between runner jobs only.
static func raid_pending_refusal(
	world: SimWorld, owner: SiegeSession, cmd: RaidHireCommand
) -> String:
	if world == null or owner == null or cmd == null or owner._native == null:
		return "This squad is unavailable."
	var leaf := _raid_packet(owner, cmd)
	if leaf.is_empty():
		return "This squad is unavailable."
	var pending := PackedInt64Array([ORDER_LIST, 0])
	for previous: SimCommand in world._pending:
		if not previous is RaidHireCommand:
			continue
		var part := _raid_packet(owner, previous as RaidHireCommand)
		if part.is_empty() or previous.tick != cmd.tick:
			return "Invalid raid hire order."
		pending[1] += 1
		pending.append_array(PackedInt64Array([part.size(), 0]))
		pending.append_array(part)
	if pending[1] == 0:
		pending = leaf
	else:
		pending[1] += 1
		pending.append_array(PackedInt64Array([leaf.size(), 0]))
		pending.append_array(leaf)
	var status: int = owner._native.call(&"raid_quote_status", owner._generation, cmd.tick, pending)
	return raid_refusal(status)


## The packets that carry [param cmd], the usual one first. A lone squad's march has a second:
## the group's, which finds the nearest free ground when the exact place is taken.
static func _ways(world: SimWorld, owner: SiegeSession, cmd: SimCommand) -> Array[PackedInt64Array]:
	var ways: Array[PackedInt64Array] = []
	var part := encode(world, owner, cmd)
	if part.is_empty():
		part = _shared_task(world, owner, cmd)
	if part.is_empty():
		return ways
	ways.append(part)
	if cmd is MoveCommand and part[0] in [C.MOVE, C.ATTACK_MOVE, C.RETREAT]:
		ways.append(_formation_travel(cmd as MoveCommand))
	elif part[0] == C.ATTACK:
		ways.append(PackedInt64Array([C.SELECT_TARGET, part[2], part[1], 0]))
	return ways


## [param packet] with the first of [param ways] the owner takes, or an empty packet.
static func _admitted(
	world: SimWorld,
	owner: SiegeSession,
	cmd: SimCommand,
	packet: PackedInt64Array,
	ways: Array[PackedInt64Array]
) -> PackedInt64Array:
	for part in ways:
		var candidate := PackedInt64Array()
		if packet.is_empty() or ORDER_LIST not in [packet[0], part[0]]:
			candidate = _join(world, packet, part, cmd)
		if _accepted(world, owner, candidate):
			return candidate
		candidate = _list(world, packet, part)
		if _accepted(world, owner, candidate):
			return candidate
	return PackedInt64Array()


## Always false. The rule the order breaks says more than where the owner stopped.
static func _refused(cmd: SimCommand, world: SimWorld, why: String) -> bool:
	var problem := cmd.validate(world) if cmd != null else "no command"
	refusal = problem if not problem.is_empty() else why
	return false


static func _accepted(world: SimWorld, owner: SiegeSession, packet: PackedInt64Array) -> bool:
	if packet.is_empty():
		return false
	return owner._native.call(&"accepts", owner._generation, world.tick + 1, packet)


## One siege task for a whole selection: the owner's packets name one squad each, so the group
## goes as a list of them. Squads that cannot take the task stay out of it, as in SiegeOrders.
static func _shared_task(world: SimWorld, owner: SiegeSession, cmd: SimCommand) -> PackedInt64Array:
	var action := cmd as SiegeCommand
	var out := PackedInt64Array()
	if (
		action == null
		or world.assault_player != null
		or action.operation not in SiegeCommand.SQUAD_ACTIONS
		or action.squad_ids.size() < 2
		or cmd.tick != world.tick + 1
		or not cmd.validate(world).is_empty()
	):
		return out
	for id in action.squad_ids:
		var one := SiegeCommand.create(cmd.tick, action.operation, action.target, [id])
		var part := _defense(world, one)
		if not _accepted(world, owner, part):
			continue
		if out.is_empty():
			out = PackedInt64Array([ORDER_LIST, 0])
		out[1] += 1
		out.append_array(PackedInt64Array([part.size(), 0]))
		out.append_array(part)
	return out


## Orders of any kinds given in one pause, for the owner to carry out one by one.
static func _list(
	world: SimWorld, first: PackedInt64Array, second: PackedInt64Array
) -> PackedInt64Array:
	if world.assault_player != null or first.is_empty() or TRIAL in [first[0], second[0]]:
		return PackedInt64Array()
	var out := first.duplicate()
	if first[0] != ORDER_LIST:
		out = PackedInt64Array([ORDER_LIST, 1, first.size(), 0]) + first
	if second[0] == ORDER_LIST:
		out[1] += second[1]
		return out + second.slice(2)
	out[1] += 1
	return out + PackedInt64Array([second.size(), 0]) + second


static func _join(
	world: SimWorld, first: PackedInt64Array, second: PackedInt64Array, current: SimCommand
) -> PackedInt64Array:
	if first.is_empty():
		return second
	if first[0] == TRIAL or second[0] == TRIAL:
		return first + second if first[0] == second[0] else PackedInt64Array()
	var a := first
	var b := second
	if world.assault_player == null:
		if a[0] in PAIR_CONTROLS and _pair_move(b):
			a = _pair_gate(
				world._pending.back() as SimCommand if not world._pending.is_empty() else null, a
			)
			return PackedInt64Array([DEFENSE_PAIR, a.size()]) + a + b
		if _pair_move(a) and b[0] in PAIR_CONTROLS:
			b = _pair_gate(current, b)
			return PackedInt64Array([DEFENSE_PAIR, a.size()]) + a + b
		a = _as_batched_squad(a)
		b = _as_batched_squad(b)
		if a.is_empty() or b.is_empty():
			return PackedInt64Array()
	if a[0] < C.LINE_MOVE or b[0] < C.LINE_MOVE:
		return a + b
	var candidate: PackedInt64Array
	if a[0] == C.SQUAD_BATCH:
		candidate = a.duplicate()
		candidate[1] += 1
	else:
		candidate = PackedInt64Array([C.SQUAD_BATCH, 2, a.size(), 0]) + a
	candidate.append_array(PackedInt64Array([b.size(), 0]))
	candidate.append_array(b)
	return candidate


static func _pair_move(packet: PackedInt64Array) -> bool:
	return packet[0] == C.MOVE or (packet[0] in [C.LINE_MOVE, C.NEXT_LINE] and packet[1] == 1)


## The HUD attaches its selection to siege orders, even to a gate.
## In a new mixed pair, retain its ordered chatter without changing the
## historical stand-alone gate packet or old signed replays.
static func _pair_gate(cmd: SimCommand, packet: PackedInt64Array) -> PackedInt64Array:
	if not cmd is SiegeCommand or not packet[0] in [C.OPEN, C.CLOSE]:
		return packet
	var tagged := packet.duplicate()
	for id in (cmd as SiegeCommand).squad_ids:
		tagged.append_array(PackedInt64Array([id, 0]))
	return tagged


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
