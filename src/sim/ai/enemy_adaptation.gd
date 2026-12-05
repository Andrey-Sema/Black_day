class_name EnemyAdaptation
extends RefCounted
## Limited answers of the attackers to the keep's way of fighting (0.19.0, a playtest: one
## layout of walls, traps and towers won every hard assault). Each wave looks at the keep:
## - many shooters: long-range crossbows and pavises join the wave's reinforcements;
## - many riders: pikes;
## - field walls: rams come to break them (breakers(), one per stratagems.breaker_walls pieces);
## - traps: sappers walk ahead of the wave to clear them (sappers(), one squad per
##   stratagems.sapper_traps armed traps);
## - towers: the counter-battery (EnemyBattery) brings more catapults.
## How strongly per difficulty: stratagems.adapt_counters extra picks of each counter in the
## reinforcement mix (0 = none) and stratagems.breaker_engines rams at most. Mild on the
## normal setting, hard on the highest, so the answer is felt but not a hard counter.

## Rams against field walls stand this far from the keep's wall when hired (px).
const BREAKER_DISTANCE: float = 300.0
## Sappers set out this far ahead of the wave's line (px, as AssaultDirector._squad takes it).
const SAPPER_LEAD: float = 114.0


## Kinds to add to the wave's reinforcement mix against what the defenders field
## ([param threat]: x ranged soldiers, y riders).
static func counters(
	world: SimWorld, director: AssaultDirector, threat: Vector2i
) -> Array[StringName]:
	var rules := world.db.rules.stratagems
	var picks: Array[StringName] = []
	if director.raid:
		return picks
	var weight := rules.adapt_counters[clampi(
		director.difficulty, 0, rules.adapt_counters.size() - 1
	)]
	for i in weight:
		if threat.x >= rules.adapt_ranged:
			picks.append(&"crossbowman")
			picks.append(&"pavise")
		if threat.y >= rules.adapt_riders:
			picks.append(&"pikeman")
	return picks


## The wave's answer to the defenders' works: rams for field walls, sappers for traps.
static func answer_works(world: SimWorld, director: AssaultDirector, limit: int) -> void:
	breakers(world, director, limit)
	sappers(world, director, limit)


## Sapper squads the wave brings ahead of it against the defenders' armed traps, on the lanes
## with the most traps; returns how many came. They clear the traps on their way
## (AssaultDirector._clear_trap, SiegeHazards: a sapper is not hurt by a trap).
static func sappers(world: SimWorld, director: AssaultDirector, limit: int) -> int:
	var rules := world.db.rules.stratagems
	if director.raid:
		return 0
	var level := clampi(director.difficulty, 0, rules.sapper_squads.size() - 1)
	var counts := _trap_counts(world)
	var armed := 0
	for count in counts:
		armed += count
	var wanted := mini(rules.sapper_squads[level], armed / rules.sapper_traps)
	var lanes := _busiest(world, counts)
	var came := 0
	for i in wanted:
		if director._squad(world, &"sapper", lanes[i % lanes.size()], limit, SAPPER_LEAD) != null:
			came += 1
	if came > 0:
		AssaultDirector.announce(world, "Enemy sappers come for your traps (%d)", [came])
	return came


## Rams the wave brings against the defenders' field walls; returns how many were fielded.
static func breakers(world: SimWorld, director: AssaultDirector, limit: int) -> int:
	var rules := world.db.rules.stratagems
	if director.raid:
		return 0
	var level := clampi(director.difficulty, 0, rules.breaker_engines.size() - 1)
	var walls := world.siege.works.walls.size()
	var count := mini(rules.breaker_engines[level], walls / rules.breaker_walls)
	if count <= 0:
		return 0
	var lanes := _wall_lanes(world)
	var before := world.siege.machines.size()
	for i in count:
		director.field_engine(
			world, &"ram", lanes[i % lanes.size()], limit, BREAKER_DISTANCE + 40.0 * i
		)
	var fielded := world.siege.machines.size() - before
	if fielded > 0:
		AssaultDirector.announce(world, "Enemy rams roll against your field walls (%d)", [fielded])
	return fielded


## Sections of the keep's wall with the most field wall pieces in front of them, most first.
static func _wall_lanes(world: SimWorld) -> Array[int]:
	var wall := world.siege.fortress
	var counts: Array[int] = []
	counts.resize(wall.segments.size())
	for piece in world.siege.works.walls:
		counts[wall.section_at(piece.center.y).index] += 1
	return _busiest(world, counts)


## Known armed traps before each section of the keep. Concealed mines cannot trigger hires.
static func _trap_counts(world: SimWorld) -> Array[int]:
	var siege := world.siege
	var counts: Array[int] = []
	counts.resize(siege.fortress.segments.size())
	for trap: SiegeTrap in siege.traps.values():
		if trap.scouted_from_front(siege.fortress):
			counts[siege.fortress.section_at(trap.position.y).index] += 1
	for trap in siege.works.traps:
		if trap.scouted_from_front(siege.fortress):
			counts[siege.fortress.section_at(trap.position.y).index] += 1
	return counts


## Standing sections with a count above nought, the highest first (the gate when none).
static func _busiest(world: SimWorld, counts: Array[int]) -> Array[int]:
	var wall := world.siege.fortress
	var lanes: Array[int] = []
	for index in counts.size():
		if counts[index] > 0 and wall.segments[index].hp > 0:
			lanes.append(index)
	if lanes.is_empty():
		lanes.append(wall.gate_index)
	lanes.sort_custom(
		func(a: int, b: int) -> bool:
			return counts[a] > counts[b] or (counts[a] == counts[b] and a < b)
	)
	return lanes


static func nearby_trap(siege: SiegeBattle, at: Vector2, reach: float) -> SiegeTrap:
	var best := reach * reach
	var result: SiegeTrap
	for trap: SiegeTrap in siege.traps.values():
		var distance := at.distance_squared_to(trap.position)
		if distance < best and trap.scouted_from_front(siege.fortress):
			best = distance
			result = trap
	for trap in siege.works.traps:
		var distance := at.distance_squared_to(trap.position)
		if distance < best and trap.scouted_from_front(siege.fortress):
			best = distance
			result = trap
	return result
