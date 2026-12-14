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


## Cold, side-adjusted templates only. No purchases, random draws or changes
## to the campaign source. Entries point into the owner's normal roster.
static func roster(world: SimWorld, samples: SimWorld, tables: Array) -> PackedFloat64Array:
	var defs: PackedFloat64Array = tables[0]
	var indexes: Dictionary = tables[2]
	var d := world.commander
	var c := world.db.rules.camp
	var level := clampi(d.vigor_level, 0, c.vigor_damage_percent.size() - 1)
	var inc := world.siege.incidents
	if (
		inc == null
		or inc.hard
		or inc.friendly_only
		or inc.gate_broken
		or inc.fallen
		or inc.lost_squads
		or inc.king_at
		or inc.king_arrived
		or inc.barn_gold
		or inc.barn_taken
		or inc.find_ready_at
		or not inc.buildings.is_empty()
		or not inc.sabotaged.is_empty()
	):
		return PackedFloat64Array()
	var rules := inc.rules
	var out := PackedFloat64Array(
		[
			d.rules.attacker_health_percent,
			d.rules.march_speed,
			d.rules.formation_pace,
			SideStats.enemy_soldier_pace(world),
			d.rules.wait_distance,
			c.vigor_damage_percent[level],
			c.vigor_guard_percent[level],
			c.tent_damage_percent,
			c.tent_guard_percent,
			c.tent_level_percent,
			c.smithy_armor,
			c.guild_magic_percent,
			c.barracks_rallies,
			world.siege.catalog.number("access_spacing"),
			rules.traitor_period_ticks,
			inc.traitor_frequency_percent,
			rules.traitor_chance,
			rules.traitor_chance_cap,
			inc.traitor_bonus,
			rules.traitor_death_bonus,
			rules.saboteur_period_ticks,
			rules.saboteur_chance,
			rules.saboteur_damage_min,
			rules.saboteur_damage_max,
			rules.saboteur_silence_ticks,
			roundi(world.siege.catalog.number("bearer_armor")),
			world.siege.catalog.number("bearer_health_percent")
		]
	)
	for kind in kinds():
		if kind not in SiegeSession.ADMITTED:
			out.append_array(PackedFloat64Array([-1, 0, 0, 0]))
			continue
		var s := samples.spawn_squad(kind, 1, samples.bounds.get_center(), Vector2.LEFT, 1)
		if s == null:
			return PackedFloat64Array()
		var stats := SiegeSession._definition(s, world.db)
		if stats.is_empty():
			return PackedFloat64Array()
		var label := "%s:1" % kind
		if indexes.has(label):
			return PackedFloat64Array()
		indexes[label] = indexes.size()
		defs.append_array(stats)
		out.append_array(
			PackedFloat64Array(
				[
					indexes[label],
					s.def.morale,
					EnemyCamp.BRANCHES.find(s.def.branch),
					SideStats.entry_march(world, s, d.rules.march_speed)
				]
			)
		)
	tables[0] = defs
	for kind in ENGINES:
		var m := SiegeMachine.new(
			1,
			world.siege.catalog.machines[kind],
			0,
			Vector2(world.siege.fortress.x + 100, world.bounds.get_center().y)
		)
		SiegeSession.Towers.append_machine(m, out)
	return out
