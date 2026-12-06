class_name SiegeQuarry
extends RefCounted
## Quarry workers in battle (0.16.0, the "quarry" keep building): every worker of its crew
## (Settlement.quarry_workers, at most settlement.quarry_crew_cap) puts out one fire every
## settlement.quarry_fire_ticks and otherwise mends the most damaged wall section or tower
## (settlement.quarry_wall_per_minute) or keep building (quarry_building_per_minute). Repairs
## come every PERIOD (3 s), so a worker's minute of work is spread evenly.

const PERIOD: int = SimWorld.TICK_RATE * 3


static func update(world: SimWorld, siege: SiegeBattle) -> void:
	var workers := siege.quarry_workers
	if workers <= 0 or world.tick % PERIOD != 0:
		return
	var rules := world.db.rules.settlement
	if world.tick % rules.quarry_fire_ticks < PERIOD:
		workers -= _douse(world, siege, workers)
	for i in workers:
		_mend(world, siege, rules)


## Puts out up to [param workers] fires; returns how many workers that took.
static func _douse(world: SimWorld, siege: SiegeBattle, workers: int) -> int:
	var used := 0
	for tower: SiegeTower in siege.towers.values():
		if used < workers and tower.hp > 0 and tower.heat_until > world.tick:
			tower.heat_until = world.tick
			used += 1
	var wall := siege.fortress
	for gate in wall.gates:
		if used >= workers:
			break
		if (
			not siege.west_support_v2
			and gate.index != wall.gate_index
			and not wall.west_section(gate.index)
		):
			continue
		if gate.heat_until > world.tick and (not siege.west_support_v2 or gate.hp > 0):
			gate.heat_until = world.tick
			used += 1
	if used < workers and siege.powder_hp > 0 and siege.powder_heat > world.tick:
		siege.powder_heat = world.tick
		used += 1
	if used > 0:
		siege.message("Quarry workers put out %d fires", [used])
	return used


## One worker's PERIOD of work on the most damaged structure, walls and towers first.
static func _mend(world: SimWorld, siege: SiegeBattle, rules: SettlementRules) -> void:
	var wall_share := maxi(
		1, roundi(rules.quarry_wall_per_minute * PERIOD / (60.0 * SimWorld.TICK_RATE))
	)
	var worst_tower: SiegeTower
	var tower_gap := 0
	for tower: SiegeTower in siege.towers.values():
		var gap := tower.max_hp(siege.catalog) - tower.hp
		if tower.hp > 0 and gap > tower_gap and tower.struck_until <= world.tick:
			if not siege.fortress.segment(tower.section).captured:
				worst_tower = tower
				tower_gap = gap
	var worst_wall: SiegeSegment
	var wall_gap := 0
	var wall := siege.fortress
	var pieces := wall.segments
	if wall.west_field:
		pieces = pieces.duplicate()
		pieces.append_array(wall.ring.rear_sections())
	for section in pieces:
		if section.gate and CampaignSmithy.siege_gate_blocked(world, siege):
			continue
		var gap := section.max_hp - section.hp
		if section.hp > 0 and gap > wall_gap and not section.captured:
			worst_wall = section
			wall_gap = gap
	if worst_tower != null and tower_gap >= wall_gap:
		worst_tower.hp = mini(worst_tower.max_hp(siege.catalog), worst_tower.hp + wall_share)
		return
	if worst_wall != null:
		siege.repair_wall(world, worst_wall, wall_share)
		return
	var building_share := maxi(
		1, roundi(rules.quarry_building_per_minute * PERIOD / (60.0 * SimWorld.TICK_RATE))
	)
	for building in siege.works.buildings:
		if building.hp > 0 and building.hp < building.max_hp:
			building.hp = mini(building.max_hp, building.hp + building_share)
			return
