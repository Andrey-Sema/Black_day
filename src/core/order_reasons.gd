class_name OrderReasons
extends RefCounted
## Why an order cannot be carried out, in words the player understands (English; ru.po). Only
## facts he can see on the field count as a reason. "" means that nobody can explain the
## refusal: that is a defect of the core, and OrderCensus looks for exactly those.

const NOBODY := "Nobody here can take orders."
const FLEEING := "This squad is fleeing and hears no orders."
const BEYOND := "That place is outside the battlefield."
const SHUT := "Every gate is shut. Open one to let the squad out."
const GUARD := "The castle guard acts on its own."
const MANNING := "Soldiers on the wall choose their own targets. Bring them down to attack."
const KEEPS_PLACES := "On the wall a squad keeps its places."
const TARGET_GONE := "The target is gone."
const TARGET_UP := "The enemy is on the wall. Send the squad up to that section."
const NOT_RIDERS := "Riders cannot do this work. Send men on foot."
const NOT_SAPPERS := "Only sappers can do this work."
const FALLEN := "This part of the wall has fallen: nobody can stand there."
const TAKEN := "The enemy holds this part of the wall."
const WHOLE := "There is nothing to repair here."
const SMITHY := "The gates are mended only while the smithy works."
const BROKEN_GATE := "A broken gate is rebuilt only after the battle."
const GATE_GONE := "The gate is broken down."
const NO_TAR := "There is no tar to light here."
const NO_LADDER := "Only a ladder or a siege tower can be pushed off the wall."
const NO_MINE := "Only a mine can be stopped by digging."
const NO_WOOD := "This engine does not burn."
const CREW := "The crew still carries the ladder. Attack the crew."
const MINE := "The mine is under the ground. Send sappers to dig against it."
const GUN_AIM := "The gun cannot reach this engine from its place."
const NO_ROOM := "There is no free place on this part of the wall."
const ALREADY := "The squad is already there."
const TOO_BIG := "They are too big for the wall walk."
const UNKNOWN := "The squad cannot carry out this order."


static func of(world: SimWorld, order: SimCommand) -> String:
	if order is SiegeCommand:
		return _of_work(world, order as SiegeCommand)
	if order is BatteryFocusCommand:
		return GUN_AIM
	if not order is SquadCommand:
		return ""
	var fit: Array[SimSquad] = []
	var guards := 0
	for id in (order as SquadCommand).squad_ids:
		var squad := world.get_squad(id)
		if squad == null or not squad.is_alive() or squad.team != 0:
			continue
		if squad.autonomous_guard:
			guards += 1
		elif not squad.routed:
			fit.append(squad)
	if guards > 0:
		return GUARD
	if fit.is_empty():
		return FLEEING if _any_alive(world, order as SquadCommand) else NOBODY
	var said := _of_posts(world, order, fit)
	if not said.is_empty():
		return said
	var to := _place(order)
	if not to.is_finite():
		return ""
	if not world.bounds.has_point(to):
		return BEYOND
	if world.siege == null or world.siege.fortress == null:
		return ""
	var wall := world.siege.fortress
	if _outside(wall, to) and not way_out(wall):
		for squad in fit:
			if squad.wall_section < 0 and _outside(wall, squad.anchor):
				return ""
		return SHUT
	return ""


## Work on the walls and against the engines: who can do it, and whether there is any.
static func _of_work(world: SimWorld, order: SiegeCommand) -> String:
	if world.siege == null:
		return ""
	if order.operation in SiegeCommand.GATE_ACTIONS:
		var gate := world.siege.fortress.segment(order.target)
		return GATE_GONE if gate != null and gate.gate and gate.hp <= 0 else ""
	if order.operation not in SiegeCommand.SQUAD_ACTIONS:
		return ""
	var fit: Array[SimSquad] = []
	for id in order.squad_ids:
		var squad := world.get_squad(id)
		if squad != null and squad.is_alive() and squad.team == 0 and not squad.autonomous_guard:
			if not squad.routed:
				fit.append(squad)
	if fit.is_empty():
		return NOBODY
	var said := ""
	match order.operation:
		SiegeCommand.Action.MOUNT:
			said = _of_wall(world, order.target)
		SiegeCommand.Action.REPAIR:
			said = _of_repair(world, order.target)
		SiegeCommand.Action.IGNITE_TRAP:
			var trap: SiegeTrap = world.siege.traps.get(order.target)
			if trap == null or trap.spent or trap.profile.mode != &"tar":
				said = NO_TAR
		_:
			said = _of_engine(world, order)
	return said if not said.is_empty() else _of_hands(world, order, fit)


static func _of_hands(world: SimWorld, order: SiegeCommand, fit: Array[SimSquad]) -> String:
	const A := SiegeCommand.Action
	if order.operation in [A.REPAIR, A.COUNTERMINE]:
		if not fit.any(func(squad: SimSquad) -> bool: return squad.def.has_tag(&"sapper")):
			return NOT_SAPPERS
	if order.operation in [A.MOUNT, A.PUSH]:
		if fit.all(func(squad: SimSquad) -> bool: return squad.def.has_tag(&"cavalry")):
			return NOT_RIDERS
		if fit.all(func(squad: SimSquad) -> bool: return squad.def.radius > 15.0):
			return TOO_BIG
	if order.operation == A.MOUNT:
		var there := func(squad: SimSquad) -> bool: return squad.occupies_wall(order.target)
		if fit.all(there):
			return ALREADY
		# From the ground a squad always climbs somewhere near; along the wall it needs a free way.
		return (
			NO_ROOM
			if fit.all(func(squad: SimSquad) -> bool: return squad.wall_section >= 0)
			else ""
		)
	if order.operation not in [A.ATTACK_ENGINE, A.IGNITE_ENGINE, A.IGNITE_TRAP]:
		return ""
	return "" if way_out(world.siege.fortress) else SHUT


static func _of_wall(world: SimWorld, target: int) -> String:
	var section := world.siege.fortress.segment(target)
	if section == null or section.hp <= 0:
		return FALLEN
	return TAKEN if section.captured else ""


static func _of_repair(world: SimWorld, target: int) -> String:
	var siege := world.siege
	var section := siege.fortress.segment(target)
	if section == null:
		return WHOLE
	if section.captured:
		return TAKEN
	if not siege.needs_repair(section):
		return WHOLE
	if section.gate:
		if section.hp <= 0:
			return BROKEN_GATE
		if CampaignSmithy.siege_gate_blocked(world, siege):
			return SMITHY
	return ""


static func _of_engine(world: SimWorld, order: SiegeCommand) -> String:
	const A := SiegeCommand.Action
	var machine := world.siege.get_machine(order.target)
	if machine == null or not machine.active():
		return TARGET_GONE
	var section := world.siege.fortress.segment(machine.target_section)
	match order.operation:
		A.PUSH, A.COUNTERMINE:
			var wanted := &"access" if order.operation == A.PUSH else &"dig"
			if machine.profile.mode != wanted:
				return NO_LADDER if order.operation == A.PUSH else NO_MINE
			if section == null or section.hp <= 0:
				return FALLEN
			return TAKEN if section.captured else ""
		A.IGNITE_ENGINE:
			if not machine.profile.wood:
				return NO_WOOD
			return CREW if machine.carried() else ""
	return MINE if machine.profile.mode == &"dig" else ""


static func _of_posts(world: SimWorld, order: SimCommand, fit: Array[SimSquad]) -> String:
	if order is AttackCommand:
		var target := world.get_squad((order as AttackCommand).target_id)
		if target == null or not target.is_alive():
			return TARGET_GONE
		if target.wall_section >= 0:
			return TARGET_UP
	elif not order is SetFormationCommand:
		return ""
	if not fit.all(func(squad: SimSquad) -> bool: return squad.wall_section >= 0):
		return ""
	return MANNING if order is AttackCommand else KEEPS_PLACES


## Whether some gate stands open or some module has fallen, on any side of the castle.
static func way_out(wall: SiegeFortress) -> bool:
	for section in wall.segments:
		if section.passable():
			return true
	if wall.ring != null:
		for piece in wall.ring.pieces:
			if piece.passable():
				return true
	return false


static func _any_alive(world: SimWorld, order: SquadCommand) -> bool:
	for id in order.squad_ids:
		var squad := world.get_squad(id)
		if squad != null and squad.is_alive():
			return true
	return false


static func _place(order: SimCommand) -> Vector2:
	if order is MoveCommand:
		return (order as MoveCommand).point
	if order is FormLineCommand:
		var line := order as FormLineCommand
		return (line.start + line.end) * 0.5
	return Vector2.INF


static func _outside(wall: SiegeFortress, at: Vector2) -> bool:
	return at.x >= wall.x or (wall.ring != null and wall.ring.outside(at))
