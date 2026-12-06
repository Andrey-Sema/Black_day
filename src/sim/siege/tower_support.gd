class_name TowerSupport
extends RefCounted
## Jobs of the towers that do not shoot (data/siege.json modes watch, heal and repair).
## Until 0.14.0 each of them helped one thing at a time (one soldier, one wall section, one
## engine marked), cost as much as a cannon and changed nothing in the probes. Now:
## - a watchtower spots for the towers around it (watch_aura px): they hit harder
##   (watch_damage) and reach further (watch_reach); it still marks engines from afar;
## - an infirmary tower heals every wounded defender in reach, and a soldier healed to half
##   health stops falling back;
## - a sapper tower repairs every damaged wall section and tower in reach and collapses
##   enemy mines dug in reach (countermine_factor x its strength per pulse).

const MODES: Array[StringName] = [&"watch", &"heal", &"repair"]
## Engines marked by a watchtower stay marked this long (ticks).
const MARK_TICKS: int = SimWorld.TICK_RATE * 3
## Marked engines are seen this much further by every tower (px).
const MARK_REACH: float = 85.0


## Share of extra damage and reach (watch_damage, watch_reach) for [param tower]: a standing
## watchtower on a held section within watch_aura of it, or Vector2.ZERO.
static func spotting(siege: SiegeBattle, tower: SiegeTower) -> Vector2:
	var aura := siege.catalog.number("watch_aura")
	var wall := siege.fortress
	var origin := tower.point(wall) if siege.west_support_v2 else Vector2.ZERO
	for other: SiegeTower in siege.towers.values():
		if other == tower or other.hp <= 0 or other.profile.mode != &"watch":
			continue
		if not siege.west_support_v2 and other.section >= wall.segments.size():
			continue
		var section := wall.segment(other.section)
		if section == null or section.captured:
			continue
		var close := (
			other.point(wall).distance_squared_to(origin) <= aura * aura
			if siege.west_support_v2
			else absi(other.site - tower.site) <= aura
		)
		if close:
			return Vector2(
				siege.catalog.number("watch_damage"), siege.catalog.number("watch_reach")
			)
	return Vector2.ZERO


## One pulse of support [param tower] at [param point]. True when it did something (the
## tower then waits its period).
static func work(
	world: SimWorld, siege: SiegeBattle, tower: SiegeTower, reach: float, strength: int
) -> bool:
	var point := tower.point(siege.fortress)
	match tower.profile.mode:
		&"watch":
			var engine := _near_engine(siege, point, reach * 2.0, world.tick)
			if engine != null:
				engine.marked_until = world.tick + MARK_TICKS
				return true
			return false
		&"heal":
			return _heal(world, point, reach, strength)
	return _repair(world, siege, point, reach, strength)


static func _heal(world: SimWorld, point: Vector2, reach: float, strength: int) -> bool:
	var healed := false
	var reach_sq := reach * reach
	for unit in world.units:
		if unit.team != 0 or not unit.is_alive() or unit.hp >= unit.max_hp:
			continue
		if unit.pos.distance_squared_to(point) > reach_sq:
			continue
		unit.hp = mini(unit.max_hp, unit.hp + strength)
		if unit.hp * 2 >= unit.max_hp:
			unit.withdrawing = false
		healed = true
	return healed


static func _repair(
	world: SimWorld, siege: SiegeBattle, point: Vector2, reach: float, strength: int
) -> bool:
	var wall := siege.fortress
	var worked := _repair_sections(world, siege, wall.segments, point, reach, strength)
	if siege.west_support_v2:
		worked = _repair_sections(world, siege, wall.ring.pieces, point, reach, strength) or worked
	for tower: SiegeTower in siege.towers.values():
		if siege.west_support_v2:
			var section := wall.segment(tower.section)
			if section == null or section.captured:
				continue
		var cap := tower.max_hp(siege.catalog)
		if tower.hp <= 0 or tower.hp >= cap or tower.heat_until > world.tick:
			continue
		if tower.struck_until > world.tick:
			continue
		if tower.point(siege.fortress).distance_to(point) <= reach:
			tower.hp = mini(cap, tower.hp + strength)
			worked = true
	var countermine := roundi(strength * siege.catalog.number("countermine_factor"))
	for engine in siege.machines:
		if engine.profile.mode != &"dig" or engine.state != SiegeMachine.State.WORK:
			continue
		if engine.active() and engine.pos.distance_to(point) <= reach:
			engine.damage(countermine)
			worked = true
			if not engine.active():
				siege.message("Sappers collapsed the enemy mine")
	return worked


static func _repair_sections(
	world: SimWorld,
	siege: SiegeBattle,
	sections: Array[SiegeSegment],
	point: Vector2,
	reach: float,
	strength: int
) -> bool:
	var worked := false
	for section in sections:
		if section.hp <= 0 or section.hp >= section.max_hp:
			continue
		if siege.fortress.center(section).distance_to(point) > reach:
			continue
		var before := section.hp
		siege.repair_wall(world, section, strength)
		worked = worked or section.hp > before
	return worked


## The active engine nearest [param point] within [param reach] (marked ones a little
## further), or null.
static func _near_engine(
	siege: SiegeBattle, point: Vector2, reach: float, tick: int
) -> SiegeMachine:
	var best: SiegeMachine
	var best_distance := INF
	for engine in siege.machines:
		if engine.profile.mode == &"camp" or not engine.active():
			continue
		var cap := reach + MARK_REACH if engine.marked_until > tick else reach
		var distance := engine.pos.distance_squared_to(point)
		if distance <= cap * cap and distance < best_distance:
			best = engine
			best_distance = distance
	return best
