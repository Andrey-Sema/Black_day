class_name BattleMorale
extends RefCounted

const PERIOD: int = SimWorld.TICK_RATE
const SUPPORT_RANGE: float = 180.0
const WOUND_PERCENT: int = 28
const BASE: int = 52

var escaped: Dictionary[int, int] = {}


func update(world: SimWorld) -> void:
	for squad in world.squads:
		if squad.routed or squad.def.has_tag(&"undead"):
			continue
		if (world.tick + squad.id) % PERIOD == 0:
			assess(world, squad)


func assess(world: SimWorld, squad: SimSquad) -> void:
	if squad.routed or squad.def.has_tag(&"undead"):
		return
	var losses := (squad.initial_members - squad.members.size()) * 82 / squad.initial_members
	var pressure := 0
	var support := squad.veteran_grade * 5
	if squad.rally_until > world.tick:
		support += 28
	var wounds := 0
	for unit in squad.members:
		if unit.hp * 100 <= unit.def.max_hp * WOUND_PERCENT:
			unit.withdrawing = true
		if unit.withdrawing:
			wounds += 1
	for other in world.squads:
		var offset := other.anchor - squad.anchor
		if other.routed or offset.length_squared() > SUPPORT_RANGE * SUPPORT_RANGE:
			continue
		if other.team == squad.team:
			support += _support(other.def)
		else:
			pressure += _pressure(squad, other, offset)
	squad.resolve = (
		BASE
		+ squad.def.morale
		- losses
		- wounds * 11
		- mini(60, pressure)
		- squad.shock
		+ mini(35, support)
	)
	squad.shock = maxi(0, squad.shock - 7)
	if squad.resolve <= 25:
		_route(world, squad)
	elif squad.def.has_tag(&"healer"):
		_heal(world, squad)


static func _support(def: UnitDef) -> int:
	if def.has_tag(&"hero"):
		return 20
	if def.has_tag(&"banner"):
		return 15
	return 10 if def.has_tag(&"drum") else 0


static func _pressure(squad: SimSquad, other: SimSquad, offset: Vector2) -> int:
	var flank := offset.length_squared() < 125.0 * 125.0
	flank = flank and squad.facing.dot(offset.normalized()) < 0.25
	return (15 if flank else 0) + (24 if other.def.has_tag(&"fear") else 0)


static func _heal(world: SimWorld, healer: SimSquad) -> void:
	for squad in world.squads:
		if squad.team != healer.team or squad.routed or squad.wall_section != healer.wall_section:
			continue
		if squad.anchor.distance_squared_to(healer.anchor) > 100.0 * 100.0:
			continue
		for unit in squad.members:
			if unit.is_alive() and unit.hp < unit.def.max_hp:
				unit.hp = mini(unit.def.max_hp, unit.hp + 7)
				if unit.hp * 2 >= unit.def.max_hp:
					unit.withdrawing = false
				return


static func _route(world: SimWorld, squad: SimSquad) -> void:
	squad.routed = true
	squad.finish_order()
	squad.order_queue.clear()
	if world.siege != null:
		world.siege.tasks.erase(squad.id)
		if squad.wall_section >= 0:
			world.siege.dismount(world, squad, squad.team)
	world.report(
		"Morale: team %d %s breaks (resolve %d)" % [squad.team, squad.def.id, squad.resolve]
	)


func move_fugitive(world: SimWorld, unit: SimUnit, squad: SimSquad) -> void:
	unit.target_id = -1
	if squad.routed:
		unit.state = SimUnit.State.ROUTING
		var edge := world.bounds.position.x if unit.team == 0 else world.bounds.end.x
		var exit := Vector2(edge, unit.pos.y)
		if absf(unit.pos.x - edge) <= 10.0:
			unit.state = SimUnit.State.FLED
			escaped[squad.id] = escaped.get(squad.id, 0) + 1
		else:
			Movement.move_towards(world, unit, exit, 0.0, 1.2)
	else:
		unit.state = SimUnit.State.WITHDRAWING
		var rear := squad.anchor - squad.facing * (squad.back_extent() + 52.0)
		Movement.move_towards(world, unit, world.clamp_to_field(rear), 8.0, 0.9)
