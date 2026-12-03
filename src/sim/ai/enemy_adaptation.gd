class_name EnemyAdaptation
extends RefCounted
## Limited answers of the attackers to the keep's way of fighting (0.19.0, a playtest: one
## layout of walls, traps and towers won every hard assault). Each wave looks at the keep:
## - many shooters: long-range crossbows and pavises join the wave's reinforcements;
## - many riders: pikes;
## - field walls: rams come to break them (breakers(), one per stratagems.breaker_walls pieces);
## - towers: the counter-battery (EnemyBattery) brings more catapults.
## How strongly per difficulty: stratagems.adapt_counters extra picks of each counter in the
## reinforcement mix (0 = none) and stratagems.breaker_engines rams at most. Mild on the
## normal setting, hard on the highest, so the answer is felt but not a hard counter.

## Rams against field walls stand this far from the keep's wall when hired (px).
const BREAKER_DISTANCE: float = 300.0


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
