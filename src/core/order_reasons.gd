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
const UNKNOWN := "The squad cannot carry out this order."


static func of(world: SimWorld, order: SimCommand) -> String:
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
