class_name BattleMorale
extends RefCounted
## Squad resolve. Every number comes from the "morale" section of data/rules.json.

## Distance at which a withdrawing soldier counts as having left the field (px).
const EXIT_MARGIN: float = 10.0
## Withdrawing wounded fall back this far behind the squad's last rank (px).
const REAR_GAP: float = 52.0

var escaped: Dictionary[int, int] = {}


func update(world: SimWorld) -> void:
	var period := world.db.rules.morale.check_ticks
	for squad in world.squads:
		if squad.def.has_tag(&"undead") or (world.tick + squad.id) % period != 0:
			continue
		if squad.routed:
			_try_rally(world, squad)
		else:
			assess(world, squad)


func assess(world: SimWorld, squad: SimSquad) -> void:
	if squad.routed or squad.def.has_tag(&"undead"):
		return
	var rules := world.db.rules.morale
	squad.resolve = _resolve(world, squad)
	squad.shock = maxi(0, squad.shock - rules.shock_decay)
	if squad.resolve <= rules.rout_resolve:
		_route(world, squad)
	elif squad.def.has_tag(&"healer"):
		_heal(world, squad)


## Resolve of [param squad] where it stands now; marks badly wounded soldiers as withdrawing.
static func _resolve(world: SimWorld, squad: SimSquad) -> int:
	var rules := world.db.rules.morale
	var losses := (
		(squad.initial_members - squad.members.size()) * rules.loss_weight / squad.initial_members
	)
	var pressure := 0
	var support := squad.veteran_grade * rules.veteran_support
	if squad.rally_until > world.tick:
		support += rules.rally_support
	var wounds := 0
	for unit in squad.members:
		if unit.hp * 100 <= unit.def.max_hp * rules.wound_percent:
			unit.withdrawing = true
		if unit.withdrawing:
			wounds += 1
	for other in world.squads:
		var offset := other.anchor - squad.anchor
		if other.routed or offset.length_squared() > rules.support_range * rules.support_range:
			continue
		if other.team == squad.team:
			support += _support(rules, other.def)
		else:
			pressure += _pressure(world, squad, other, offset)
	var bonus := Leadership.resolve_bonus(world, squad)
	return (
		rules.base
		+ squad.def.morale
		- losses
		- wounds * rules.wound_penalty
		- mini(rules.pressure_cap, pressure)
		- squad.shock
		+ mini(rules.support_cap, support)
		+ bonus
	)


## A fleeing squad that did not break for good gathers again once it has run for a while and
## its resolve, where it now stands, is back at rally_resolve; it then turns and fights.
static func _try_rally(world: SimWorld, squad: SimSquad) -> void:
	var rules := world.db.rules.morale
	if squad.broken or squad.members.is_empty():
		return
	squad.anchor = _centre(squad)
	squad.prev_anchor = squad.anchor
	squad.shock = maxi(0, squad.shock - rules.shock_decay)
	if world.tick - squad.routed_at < rules.rally_ticks:
		return
	squad.resolve = _resolve(world, squad)
	if squad.resolve < rules.rally_resolve:
		return
	squad.routed = false
	squad.rallies += 1
	squad.facing = Vector2.LEFT if squad.team == 1 else Vector2.RIGHT
	squad.turn_to = Vector2.ZERO
	squad.has_hold_point = squad.team == 0
	squad.mode = SimSquad.Mode.HOLD if squad.team == 0 else SimSquad.Mode.ADVANCE
	for unit in squad.members:
		if unit.state == SimUnit.State.ROUTING:
			unit.state = SimUnit.State.IDLE
	squad.refresh_formation()
	world.report("Morale: team %d %s rallies" % [squad.team, squad.def.id])
	if world.siege != null and squad.team == 1:
		world.siege.message("Enemy troops rally and turn back")


static func _centre(squad: SimSquad) -> Vector2:
	var total := Vector2.ZERO
	for unit in squad.members:
		total += unit.pos
	return total / float(squad.members.size())


static func _support(rules: RulesCatalog.Morale, def: UnitDef) -> int:
	if def.has_tag(&"hero"):
		return rules.hero_support
	if def.has_tag(&"banner"):
		return rules.banner_support
	return rules.drum_support if def.has_tag(&"drum") else 0


static func _pressure(world: SimWorld, squad: SimSquad, other: SimSquad, offset: Vector2) -> int:
	var rules := world.db.rules.morale
	var flank := offset.length_squared() < rules.flank_range * rules.flank_range
	flank = flank and squad.facing.dot(offset.normalized()) < 0.25
	var fear := 0
	if other.def.has_tag(&"fear"):
		fear = FactionDoctrine.fear_pressure(world, other)
	return (rules.flank_pressure if flank else 0) + fear


static func _heal(world: SimWorld, healer: SimSquad) -> void:
	var rules := world.db.rules.morale
	for squad in world.squads:
		if squad.team != healer.team or squad.routed or squad.wall_section != healer.wall_section:
			continue
		if squad.anchor.distance_squared_to(healer.anchor) > rules.medic_range * rules.medic_range:
			continue
		for unit in squad.members:
			if unit.is_alive() and unit.hp < unit.def.max_hp:
				unit.hp = mini(unit.def.max_hp, unit.hp + rules.medic_heal)
				if unit.hp * 2 >= unit.def.max_hp:
					unit.withdrawing = false
				return


static func _route(world: SimWorld, squad: SimSquad) -> void:
	var rules := world.db.rules.morale
	squad.routed = true
	squad.routed_at = world.tick
	squad.broken = squad.resolve <= rules.broken_resolve or squad.rallies >= rules.max_rallies
	# Fugitives turn their backs on the enemy and run, instead of backing away facing it.
	squad.facing = Vector2.RIGHT if squad.team == 1 else Vector2.LEFT
	squad.turn_to = Vector2.ZERO
	squad.refresh_formation()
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
		if absf(unit.pos.x - edge) <= EXIT_MARGIN:
			unit.state = SimUnit.State.FLED
			escaped[squad.id] = escaped.get(squad.id, 0) + 1
		else:
			Movement.move_towards(world, unit, exit, 0.0, 1.2)
	else:
		unit.state = SimUnit.State.WITHDRAWING
		var rear := squad.anchor - squad.facing * (squad.back_extent() + REAR_GAP)
		Movement.move_towards(world, unit, world.clamp_to_field(rear), 8.0, 0.9)
