extends RefCounted
## Input only. The trial director must spend both purses itself, without
## stepping the reference SimWorld, advancing its dice or touching its camp.
const TROOPS: Array[StringName] = [
	&"sapper", &"spearman", &"swordsman", &"rondashier", &"crossbowman", &"militia", &"archer"
]
const ENGINES: Array[StringName] = [&"ram", &"ladder", &"catapult", &"tent", &"camp_works"]


static func kinds() -> Array[StringName]:
	var list: Array[StringName] = TROOPS.duplicate()
	for branch in EnemyCamp.BRANCHES:
		for troop: StringName in EnemyCamp.TENT_SQUADS[branch]:
			if not list.has(troop):
				list.append(troop)
	return list


static func inputs(world: SimWorld) -> PackedFloat64Array:
	var d := world.commander
	var r := world.db.rules
	var c := r.camp
	var level := d.difficulty
	var keep_mask := 0
	for i in EnemyCamp.BUILDINGS.size():
		if EnemyCamp.BUILDINGS[i] in d.camp_keep:
			keep_mask |= 1 << i
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world.rng_seed, "ruse", d.waves, level])
	var settings := PackedFloat64Array(
		[
			world.rng_seed,
			world.siege.fortress.gate_index,
			keep_mask,
			c.free_buildings,
			c.max_buildings,
			c.market_gold_percent,
			c.camp_budget_percent[level],
			c.tent_cap[level],
			c.stake_cap[level],
			c.tent_cost,
			c.stake_cost,
			c.tent_upgrade_cost,
			c.tent_levels,
			c.tent_hp,
			c.tent_level_hp_percent,
			c.building_hp,
			c.distance,
			c.warehouse_reload_percent,
			d.rules.approach_distance,
			d.rules.wave_interval_ticks,
			r.combat.enemy_speed_percent,
			world.siege.catapult_quota.cap + 1,
			r.stratagems.ruse_chance_percent[level],
			r.stratagems.second_front_percent[level],
			r.stratagems.battery_first_wave[level],
			d.captain_kinds.size(),
			int(d.intel != null),
			d.vigor_level,
			rng.state & 0xffffffff,
			(rng.state >> 32) & 0xffffffff
		]
	)
	for i in 3:
		var kind := ENGINES[i]
		settings.append(DataConvert.to_int(d.rules.engine_cost.get(String(kind), -1)))
		settings.append(world.siege.catalog.machines[kind].hp)
	for kind in TROOPS:
		settings.append(world.db.get_unit(kind).cost_gold)
	var list := kinds()
	settings.append(list.size())
	for branch in EnemyCamp.BRANCHES:
		for kind: StringName in EnemyCamp.TENT_SQUADS[branch]:
			settings.append(list.find(kind))
	return settings
