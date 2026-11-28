class_name TowerTargeting
extends RefCounted
## Which target a defensive tower shoots: the greatest threat in reach, not just the nearest
## body. Towers used to fire at the closest engine whenever one was in reach and otherwise at
## the closest attacker, so a ladder party on the wall or a saboteur at its foot waited while
## the tower plinked at a cart still rolling up, and mortars dropped shells on lone stragglers.
## Score = threat x crowd / (1 + distance / reach); the highest score wins, ties go to the
## earlier unit or engine in creation order (deterministic).

## Soldiers closer than this to the wall (px along the field) are at its foot.
const WALL_FOOT: float = 90.0
## Threat of an ordinary attacker; bonuses below are added to it.
const BASE_THREAT: float = 1.0
const WALL_FOOT_THREAT: float = 1.5
const CLIMBING_THREAT: float = 2.0  ## on a ladder or the wall walk (z > 0)
const VITAL_THREAT: float = 2.0  ## saboteurs, tunnelers, healers, mages, necromancers
const LEADER_THREAT: float = 1.0  ## heroes and bosses
const ROUTED_SHARE: float = 0.25  ## a fleeing attacker is hardly worth a shot
## Engines: one already working on the wall is the most urgent target there is.
const ENGINE_WORKING_THREAT: float = 4.0
const ENGINE_APPROACH_THREAT: float = 1.5
const MARKED_THREAT: float = 1.0  ## spotted by a watchtower
## Splash towers count the attackers around a candidate; each adds this share, up to a cap.
const CROWD_SHARE: float = 0.5
const CROWD_CAP: int = 8
const VITAL_TAGS: Array[StringName] = [
	&"saboteur", &"burrower", &"sapper", &"healer", &"mage", &"necromancer"
]


class Choice:
	var machine: SiegeMachine
	var unit: SimUnit


## Best target of a tower at [param point] with [param reach] and firing [param mode], or a
## Choice with neither set. [param query] is a scratch buffer for crowd searches.
static func pick(
	world: SimWorld,
	siege: SiegeBattle,
	point: Vector2,
	reach: float,
	mode: StringName,
	splash: float,
	query: Array[SimUnit]
) -> Choice:
	var choice := Choice.new()
	var best := 0.0
	for engine in siege.machines:
		if engine.profile.mode == &"camp" or not engine.active() or engine.carried():
			continue
		var cap := reach + 85.0 if engine.marked_until > world.tick else reach
		var distance := engine.pos.distance_to(point)
		if distance > cap:
			continue
		var score := engine_threat(engine, mode, world.tick) / (1.0 + distance / reach)
		if score > best:
			best = score
			choice.machine = engine
	var crowds := splash > 0.0 or mode in [&"splash", &"tar", &"frost", &"fire", &"skewer"]
	var most_crowd := 1.0 + CROWD_SHARE * CROWD_CAP if crowds else 1.0
	var reach_sq := reach * reach
	for unit in world.units:
		if unit.team == 0 or not unit.is_alive():
			continue
		var distance_sq := unit.pos.distance_squared_to(point)
		if distance_sq > reach_sq:
			continue
		var score := unit_threat(world, siege, unit) / (1.0 + sqrt(distance_sq) / reach)
		if score * most_crowd <= best:
			continue  # even the largest crowd could not lift it above the best so far
		if crowds:
			score *= 1.0 + CROWD_SHARE * crowd(world, unit, maxf(splash, 40.0), query)
		if score > best:
			best = score
			choice.unit = unit
			choice.machine = null
	return choice


static func engine_threat(engine: SiegeMachine, mode: StringName, tick: int) -> float:
	var working := engine.state == SiegeMachine.State.WORK
	working = working or engine.state == SiegeMachine.State.ACCESS
	var threat := ENGINE_WORKING_THREAT if working else ENGINE_APPROACH_THREAT
	if engine.marked_until > tick:
		threat += MARKED_THREAT
	if mode == &"rapid":
		# Arrows deal only the cover share to an engine (SiegeMachine.damage): against a
		# roofed ram a bow tower does better shooting people.
		threat *= engine.profile.cover * engine.profile.cover
	return threat


static func unit_threat(world: SimWorld, siege: SiegeBattle, unit: SimUnit) -> float:
	var threat := BASE_THREAT
	if unit.z > 0.0:
		threat += CLIMBING_THREAT
	elif absf(unit.pos.x - siege.fortress.x) <= WALL_FOOT:
		threat += WALL_FOOT_THREAT
	for tag in VITAL_TAGS:
		if unit.def.has_tag(tag):
			threat += VITAL_THREAT
			break
	if unit.def.has_tag(&"hero") or unit.def.has_tag(&"boss"):
		threat += LEADER_THREAT
	var squad := world.get_squad(unit.squad_id)
	if squad != null and squad.routed:
		threat *= ROUTED_SHARE
	return threat


## Other attackers within [param radius] of [param unit], at most CROWD_CAP.
static func crowd(world: SimWorld, unit: SimUnit, radius: float, query: Array[SimUnit]) -> int:
	query.clear()
	world.grid.query_radius(unit.pos, radius, query)
	var count := 0
	var radius_sq := radius * radius
	for other in query:
		if other == unit or other.team == 0 or not other.is_alive() or other.z != unit.z:
			continue
		if other.pos.distance_squared_to(unit.pos) <= radius_sq:
			count += 1
			if count >= CROWD_CAP:
				break
	return count
