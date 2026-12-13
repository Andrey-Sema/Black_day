class_name EnemyBattery
extends RefCounted
## Counter-battery (0.16.0): a wave brings catapults and ballistas against the defenders'
## shooting towers, one for every full stratagems.battery_towers of them (a keep with one or
## two towers draws none), at most
## stratagems.battery_engines (per difficulty), from wave stratagems.battery_first_wave on.
## They are paid from the wave's gold like any engine and stand in front of the sections with
## the most towers; once there EngineAim picks their targets.

const KINDS: Array[StringName] = [&"catapult", &"ballista"]
## Engines march in to their own reach; this only sets where they enter the field.
const DISTANCE: float = 420.0


## Engines the coming wave of [param director] wants against the towers standing now.
static func wanted(world: SimWorld, director: AssaultDirector) -> int:
	if director.raid:
		return 0
	var rules := world.db.rules.stratagems
	var level := clampi(director.difficulty, 0, rules.battery_engines.size() - 1)
	if director.waves + 1 < rules.battery_first_wave[level]:
		return 0
	var shooting := 0
	for tower in EngineAim.towers(world.siege, false):
		if tower.profile.damage > 0 and not _west_tower(world.siege.fortress, tower):
			shooting += 1
	return mini(rules.battery_engines[level], shooting / rules.battery_towers)


## Buys this wave's battery out of [param limit]; returns how many engines it fielded.
static func deploy(world: SimWorld, director: AssaultDirector, limit: int) -> int:
	var lanes := _lanes(world)
	var before := world.siege.machines.size()
	for i in wanted(world, director):
		var lane := lanes[i % lanes.size()]
		var kind := KINDS[i % KINDS.size()]
		if not world.siege.catapult_quota.allows(kind):
			kind = &"ballista"  # the act's catapults are all out: a ballista takes the place
		director.field_engine(world, kind, lane, limit, DISTANCE + 35.0 * i)
	var fielded := world.siege.machines.size() - before
	if fielded > 0:
		AssaultDirector.announce(world, "Enemy engines take aim at your towers (%d)", [fielded])
	return fielded


## Wall sections ordered by the shooting towers in front of or on them, most first.
static func _west_tower(wall: SiegeFortress, tower: SiegeTower) -> bool:
	return (
		wall.west_section(tower.section)
		or (wall.ring != null and tower.on_field() and tower.ground.x < wall.ring.rear_x)
	)


static func _lanes(world: SimWorld) -> Array[int]:
	var wall := world.siege.fortress
	var counts: Array[int] = []
	counts.resize(wall.segments.size())
	for tower in EngineAim.towers(world.siege, false):
		if tower.profile.damage <= 0 or _west_tower(wall, tower):
			continue
		var lane := wall.section_at(tower.ground.y).index if tower.on_field() else tower.section
		counts[lane] += 1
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
