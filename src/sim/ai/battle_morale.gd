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
		if (world.tick + squad.id) % period != 0:
			continue
		squad.led = Leadership.led(world, squad)
		if squad.def.has_tag(&"undead"):
			continue
		if squad.routed:
			recover(world, squad, period)
		else:
			assess(world, squad)


func assess(world: SimWorld, squad: SimSquad) -> void:
	if squad.routed or squad.def.has_tag(&"undead"):
		return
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
		if (
			squad.king_rally_until <= world.tick
			and unit.hp * 100 <= unit.def.max_hp * rules.wound_percent
		):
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
	if squad.king_rally_until > world.tick:
		bonus += world.db.rules.events.king_resolve
	if squad.formation == FormationDef.Kind.LOOSE:
		bonus -= world.db.rules.troops.loose_resolve_penalty
	squad.resolve = (
		rules.base
		+ squad.def.morale
		- losses
		- wounds * rules.wound_penalty
		- mini(rules.pressure_cap, pressure)
		- squad.shock
		+ mini(rules.support_cap, support)
		+ bonus
	)
	squad.shock = maxi(0, squad.shock - rules.shock_decay)
	if squad.resolve <= rules.rout_resolve:
		_route(world, squad)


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


static func _route(world: SimWorld, squad: SimSquad) -> void:
	squad.routed = true
	squad.routed_at = world.tick
	squad.broken = squad.resolve <= world.db.rules.troops.broken_resolve
	squad.rally_calm = 0
	squad.post_section = squad.wall_section
	squad.post_point = squad.anchor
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


## A routed squad out of danger gathers calm; with enough of it the squad rallies
## (the "troops" section of rules.json). [param elapsed] ticks passed since the last call.
static func recover(world: SimWorld, squad: SimSquad, elapsed: int) -> void:
	var troops := world.db.rules.troops
	if not may_rally(world, squad) or _side_lost_in_flight(world, squad.team):
		return
	var centre := gathering_point(squad)
	if _danger_near(world, squad, centre, troops.rally_distance):
		squad.rally_calm = 0
		return
	var supported := _rally_support_near(world, squad, centre)
	squad.rally_calm += elapsed * (troops.rally_support_pace if supported else 1)
	if squad.rally_calm >= troops.rally_ticks:
		rally(world, squad)


## Whether [param squad] is routed and may still rally (its side rallies, rallies left, and it
## did not break for good).
static func may_rally(world: SimWorld, squad: SimSquad) -> bool:
	var troops := world.db.rules.troops
	var side_rallies := squad.team == 0 or world.siege == null or troops.rally_attackers != 0
	return (
		squad.routed
		and squad.is_alive()
		and side_rallies
		and squad.rallies < troops.rally_limit
		and not squad.broken
		and not squad.def.has_tag(&"undead")
	)


## Whether every fighting squad of [param team] flees and that rout ends the battle once it
## lasts SimWorld.ROUT_VICTORY_TICKS (any side in the field, the attackers of a fortress).
## Calm does not gather then: rally_seconds is shorter than that wait, so a fleeing army
## used to turn round just before its defeat and the battle never ended. A hero's Rally
## still calls fugitives back.
static func _side_lost_in_flight(world: SimWorld, team: int) -> bool:
	return world.routed_for(team, 0) and (world.siege == null or team == 1)


## Where the soldiers of a squad are (their average position): a routed squad's anchor stays
## where it broke while the men run.
static func gathering_point(squad: SimSquad) -> Vector2:
	if squad.members.is_empty():
		return squad.anchor
	var total := Vector2.ZERO
	for unit in squad.members:
		total += unit.pos
	return total / float(squad.members.size())


## The routed [param squad] forms up where its soldiers are, steadied for a while, and heads
## back: up to the wall section it held, or to the spot where it broke.
static func rally(world: SimWorld, squad: SimSquad) -> void:
	var troops := world.db.rules.troops
	squad.routed = false
	squad.rallies += 1
	squad.rally_calm = 0
	squad.shock = 0
	squad.rally_until = maxi(squad.rally_until, world.tick + troops.rally_grace_ticks)
	squad.anchor = world.clamp_to_field(gathering_point(squad))
	squad.prev_anchor = squad.anchor
	squad.facing = Vector2.RIGHT if squad.team == 0 else Vector2.LEFT
	squad.turn_to = Vector2.ZERO
	# Defenders hold where they gather; attackers take up the assault again.
	squad.has_hold_point = squad.team == 0
	squad.mode = SimSquad.Mode.HOLD if squad.team == 0 else SimSquad.Mode.ADVANCE
	squad.refresh_formation()
	for unit in squad.members:
		if unit.state == SimUnit.State.ROUTING:
			unit.state = SimUnit.State.IDLE
	if world.siege != null and squad.team == 0:
		_return_to_post(world, squad)
		world.siege.message("A routed squad rallies")
	elif world.siege != null:
		world.siege.message("Enemy troops rally and turn back")
	world.report("Morale: team %d %s rallies" % [squad.team, squad.def.id])


static func _return_to_post(world: SimWorld, squad: SimSquad) -> void:
	var wall := world.siege.fortress
	var section := squad.post_section
	if section >= 0 and section < wall.segments.size() and wall.segments[section].hp > 0:
		if not squad.def.has_tag(&"cavalry"):
			world.siege.tasks[squad.id] = SiegeTask.new(SiegeCommand.Action.MOUNT, section)
			return
	if squad.post_point.distance_to(squad.anchor) > squad.def.radius:
		squad.issue(SquadOrder.new(SimSquad.Order.MOVE, squad.post_point, squad.facing), false)


## An unbroken enemy squad within [param reach] of [param point].
static func _danger_near(world: SimWorld, squad: SimSquad, point: Vector2, reach: float) -> bool:
	for other in world.squads:
		if other.team == squad.team or other.routed or not other.is_alive():
			continue
		if other.anchor.distance_squared_to(point) <= reach * reach:
			return true
	return false


## A friendly hero, banner or drum within morale support range of [param point].
static func _rally_support_near(world: SimWorld, squad: SimSquad, point: Vector2) -> bool:
	var reach := world.db.rules.morale.support_range
	for other in world.squads:
		if other.team != squad.team or other.routed or other == squad:
			continue
		if _support(world.db.rules.morale, other.def) <= 0:
			continue
		if other.anchor.distance_squared_to(point) <= reach * reach:
			return true
	return false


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
