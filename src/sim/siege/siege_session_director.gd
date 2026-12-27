# gdlint: disable=max-file-lines
extends RefCounted
const Baron = preload("res://src/sim/siege/siege_session_baron.gd")
const Town = preload("res://src/sim/siege/siege_session_town.gd")
const Hard = preload("res://src/sim/siege/siege_session_hard.gd")
## Input only. The trial director must spend both purses itself, without
## stepping the reference SimWorld, advancing its dice or touching its camp.
const HARD_VETERANS := [
	&"war_captain", &"drill_captain", &"bone_guard", &"wight", &"frost_mage", &"life_mage"
]
const HARD_EMPIRE := [
	&"shield_captain", &"curse_mage", &"bone_guard", &"frost_mage", &"drill_captain", &"wight"
]
const TROOPS: Array[StringName] = [
	&"sapper", &"spearman", &"swordsman", &"rondashier", &"crossbowman", &"militia", &"archer"
]
const ENGINES: Array[StringName] = [
	&"ram", &"ladder", &"catapult", &"tent", &"camp_works", &"ballista"
]
const OFFICER_KINDS: Array[StringName] = [&"drill_captain", &"war_captain", &"shield_captain"]
const OFFICER_TAGS: Array[StringName] = [&"drill", &"warcry", &"bulwark"]
const OFFICER_FIELDS := 17


static func kinds(raid := false, db: GameDB = null) -> Array[StringName]:
	var list: Array[StringName] = TROOPS.duplicate()
	for branch in EnemyCamp.BRANCHES:
		for troop: StringName in EnemyCamp.tent_kinds(branch, db):
			if not list.has(troop):
				list.append(troop)
	if raid:
		list.append(&"saboteur")
	return list


static func _veteran(world: SimWorld) -> bool:
	if Hard.fits(world):
		return true
	return (
		world.front == null
		and (
			world.commander.difficulty
			in [AssaultDirector.Difficulty.VETERAN, AssaultDirector.Difficulty.OATHBOUND]
		)
		and not world.commander.raid
		and world.opening == null
	)


## A kind an enemy camp tent sends (mages and monsters from day two's higher tents):
## the owner hires it by its imported definition, as on the faction fronts.
static func _tent_kind(kind: StringName, db: GameDB) -> bool:
	for branch: StringName in EnemyCamp.BRANCHES:
		if kind in EnemyCamp.tent_kinds(branch, db):
			return true
	return false


## A recruit morning with an unarmed barn has a complete set of officer templates.
static func typed_barn_officer(world: SimWorld) -> bool:
	return (
		world.commander != null
		and world.front == null
		and world.opening == null
		and not world.commander.raid
		and world.commander.difficulty == 0
		and world.siege != null
		and world.siege.incidents != null
		and world.siege.incidents.barn_gold > 0
		and not world.siege.incidents.barn_bandits
	)


## The owner rolls the actual role. These are authored definitions and prices only.
static func append_single_officer(
	world: SimWorld, troop_kinds: Array[StringName], indexes: Dictionary, out: PackedFloat64Array
) -> bool:
	if (
		EnemyCaptains.faction_captains(world) != OFFICER_KINDS
		or str(EnemyCaptains.faction_row(world)["retinue"]) != "swordsman"
	):
		return false
	var fields := PackedFloat64Array()
	var defs := PackedInt64Array()
	for i in OFFICER_KINDS.size():
		var kind := OFFICER_KINDS[i]
		var unit := world.db.get_unit(kind)
		var slot := troop_kinds.find(kind)
		var definition := DataConvert.to_int(indexes.get("%s:1" % kind, -1), -1)
		if (
			unit == null
			or not unit.has_tag(&"captain")
			or not unit.has_tag(OFFICER_TAGS[i])
			or unit.is_ranged()
			or unit.squad_size != 1
			or slot < 0
			or definition < 0
			or definition in defs
		):
			return false
		fields.append_array(PackedFloat64Array([slot, unit.cost_gold]))
		defs.append(definition)
	var war := world.db.get_unit(&"war_captain")
	if not war.has_tag(&"fear") or war.charge_bonus >= world.db.rules.tactics.recharge_min_bonus:
		return false
	var cap := world.db.rules.captains
	fields.append_array(
		PackedFloat64Array(
			[
				cap.escort_gap,
				cap.command_range,
				cap.support,
				cap.focus_pull,
				cap.cry_shock,
				cap.cry_cooldown_ticks,
				war.charge_bonus,
				cap.bulwark_rallies,
				defs[0],
				defs[1],
				defs[2]
			]
		)
	)
	out.append_array(fields)
	return true


static func _troops(world: SimWorld) -> Array[StringName]:
	var list := kinds(world.commander.raid, world.db)
	if world.commander.raid and world.commander.difficulty and world.front == null:
		list.append(&"scout_rider")  # a veteran raid's second front (NightRaid._second_front)
	if Hard.dread_night(world) and not list.has(&"wight"):
		list.append(&"wight")  # the oath of dread
	if world.commander.raid and world.front == null:
		for kind: StringName in [&"pavise", &"pikeman"]:  # NightRaid._escort's answers
			if not list.has(kind):
				list.append(kind)
	if _veteran(world):
		if Town.first(world):
			list.append(&"pavise")
		# AssaultDirector._smoke_attack's saboteur, before the medic and the officers.
		list.append(&"saboteur")
		list.append(&"medic")
		if Hard.fits(world):
			list.append_array(OFFICER_KINDS)
		elif world.commander.escalation in [6, 8]:
			list.append(&"shield_captain")
		elif world.commander.hard:
			list.append(&"drill_captain")
			list.append(&"war_captain")
		elif world.commander.escalation == 9:
			list.append(&"war_captain")
	if world.front != null and world.front.faction_id == "horde":
		list.append_array(SiegeSession.Defense.Orchard.Horde.TROOPS)
		if world.commander.escalation in [28, 29, 31]:
			list.append(&"shield_captain")
		return list
	if world.front != null and world.front.faction_id == "undead":
		SiegeSession.Defense.Orchard.append_hollow(world, list)
		return list
	if Baron.leader(world.front):
		list.append_array(Baron.KINDS)
		list.append_array(OFFICER_KINDS)
		return list
	if world.front != null and world.front.faction_id in ["barons", "beasts"]:
		list.append_array(SiegeSession.Defense.Quay.evacuation_kinds(world.front))
		return list
	if world.front != null:
		for kind: StringName in [&"imperial_guard", &"musketeer", &"reiter"]:
			if not list.has(kind):
				list.append(kind)
		# EnemyAdaptation's pavise against a courtyard's shooters (Town.append_answer).
		if Town.first(world):
			list.append(&"pavise")
	if world.front != null and world.front.objective == "commander":
		list.append(&"imperial_marshal")
	if world.front != null and world.commander.hard:
		list.append_array([&"drill_captain", &"shield_captain"])
		return list
	# AssaultDirector._send_wave fronts the second day's wave with pavises
	# against yesterday's shooters (pikemen are already a tent kind).
	if not world.commander.raid and world.commander.intel != null and not list.has(&"pavise"):
		list.append(&"pavise")
	if typed_barn_officer(world):
		list.append_array(OFFICER_KINDS)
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
			maxi(0, c.max_buildings - DoctrineDrill.camp_cut(world, "camp_buildings")),
			c.market_gold_percent,
			c.camp_budget_percent[level],
			# Bribed carpenters limit new purchases, not the tents already standing.
			maxi(0, c.tent_cap[level] - DoctrineDrill.camp_cut(world, "camp_tents")),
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
			d.wave_gap_ticks,
			r.combat.enemy_speed_percent,
			world.siege.catapult_quota.cap + 1,
			r.stratagems.ruse_chance_percent[level],
			r.stratagems.second_front_percent[level],
			r.stratagems.battery_first_wave[level],
			d.captain_kinds.size(),
			# NightRaid scouts the current lane, not the last daylight report.
			int(d.intel != null and not d.raid),
			maxi(d.vigor_level, 0),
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
	var list := _troops(world)
	settings.append(list.size())
	for branch in EnemyCamp.BRANCHES:
		for kind: StringName in EnemyCamp.tent_kinds(branch, world.db):
			settings.append(list.find(kind))
	# AssaultRuses.RESERVE on every difficulty (veteran packets repeat these).
	settings.append(r.stratagems.ruse_reserve_percent)
	settings.append(r.stratagems.ruse_reserve_ticks)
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
	# The ordinary Recruit reserve and the barn are independent objectives.
	# The opening has already passed the day's untouched-reserve checks.
	var reserve_barn := (
		inc != null
		and world.front == null
		and world.opening != null
		and world.opening.kind == "reserve"
		and d.camp_day == 1
		and d.difficulty == 0
		and (d.oaths & AssaultDirector.Oath.DREAD) == 0
	)
	if (
		inc == null
		or inc.hard != d.hard
		or inc.friendly_only
		or inc.fallen
		or inc.lost_squads
		or inc.king_at
		or inc.king_arrived
		or (
			inc.barn_gold
			and (
				inc.barn_spot != SiegeIncidents.barn_point(world)
				or d.raid
				or (world.opening != null and not reserve_barn)
			)
		)
		or inc.barn_taken
		or world.supplies.found_gold
		or inc.find_ready_at
		or (inc.buildings.size() > 2 and not Town.fits(world))
		or not inc.sabotaged.is_empty()
	):
		return PackedFloat64Array()
	var rules := inc.rules
	var damage := 0
	var guard := 0
	if d.vigor_level >= 0:
		# Same fixed integer rounding as CampWorks.harden. The native owner
		# consumes these additive bonuses whenever the director hires.
		damage = c.vigor_damage_percent[level] + d.escalation * c.escalation_damage[level] / 10
		guard = c.vigor_guard_percent[level] + d.escalation * c.escalation_guard[level] / 10
	var out := PackedFloat64Array(
		[
			d.rules.attacker_health_percent,
			d.rules.march_speed,
			d.rules.formation_pace,
			SideStats.enemy_soldier_pace(world),
			d.rules.wait_distance,
			damage,
			guard,
			c.tent_damage_percent,
			c.tent_guard_percent,
			c.tent_level_percent,
			c.smithy_armor,
			c.guild_magic_percent,
			c.barracks_rallies,
			world.siege.catalog.number("access_spacing"),
			Doctrine.amount(world.supplies.doctrine, "enemy_damage"),
			Doctrine.amount(world.supplies.doctrine, "enemy_health"),
			Doctrine.amount(world.supplies.doctrine, "enemy_aim"),
			Doctrine.amount(world.supplies.doctrine, "enemy_morale"),
			d.rules.extra_squad_spacing,
			rules.traitor_hard_period_ticks if d.hard else rules.traitor_period_ticks,
			inc.traitor_frequency_percent,
			rules.traitor_hard_chance if d.hard else rules.traitor_chance,
			rules.traitor_chance_cap,
			inc.traitor_bonus,
			rules.traitor_death_bonus,
			rules.saboteur_period_ticks,
			inc.sabotage_chance(),
			rules.saboteur_damage_min,
			rules.saboteur_damage_max,
			rules.saboteur_silence_ticks,
			rules.king_loss_threshold,
			rules.king_period_ticks,
			rules.king_chance,
			rules.king_loss_bonus,
			rules.king_chance_cap,
			rules.king_grace_ticks,
			rules.king_resolve,
			rules.king_march_speed,
			int(inc.gate_broken),
			roundi(world.siege.catalog.number("bearer_armor")),
			world.siege.catalog.number("bearer_health_percent"),
			world.siege.wall_guard,
			rules.find_chance,
			rules.find_gold_min,
			rules.find_gold_max,
			world.supplies.costs.gold_limit - world.supplies.starting_gold,
			SiegeIncidents.FIND_COOLDOWN
		]
	)
	var troop_kinds := _troops(world)
	for kind in troop_kinds:
		if (
			kind not in SiegeSession.ADMITTED
			and not _tent_kind(kind, world.db)
			and not (
				(typed_barn_officer(world) or Hard.fits(world) or Baron.leader(world.front))
				and kind in OFFICER_KINDS
			)
			and not (
				inc.barn_gold
				and not _veteran(world)
				and kind in [&"life_mage", &"wight", &"drill_captain"]
			)
			and not (_veteran(world) and (d.hard or Hard.fits(world)) and kind in HARD_VETERANS)
			and not (world.front != null and d.hard and kind in HARD_EMPIRE)
			and not (_veteran(world) and d.escalation == 7 and kind == &"frost_mage")
			and not (_veteran(world) and Town.first(world) and kind == &"bone_guard")
			and not (d.raid and kind == &"saboteur")
			and not (_veteran(world) and kind in [&"medic", &"saboteur"])
			and not (_veteran(world) and d.escalation == 8 and kind == &"shield_captain")
			and not (
				_veteran(world) and d.escalation == 9 and kind in [&"bone_guard", &"war_captain"]
			)
			and not (
				_veteran(world)
				and d.escalation == 6
				and kind in [&"life_mage", &"orc_raider", &"shield_captain"]
			)
			and not (
				_veteran(world)
				and d.escalation in [10, 11]
				and kind in [&"life_mage", &"bone_guard"]
			)
			and not (world.front != null and kind in [&"imperial_guard", &"life_mage"])
			and not (
				world.front != null
				and world.front.faction_id == "undead"
				and kind in [&"necromancer", &"war_captain"]
			)
			and not SiegeSession.Defense.Orchard.Horde.allowed(world.front, kind)
			and not SiegeSession.Defense.Quay.allowed(world.front, kind)
			and not Baron.allowed(world.front, kind)
			and not (
				world.front != null
				and world.front.objective == "commander"
				and kind == &"imperial_marshal"
			)
		):
			out.append_array(PackedFloat64Array([-1, 0, 0, 0, 0]))
			continue
		var s := samples.spawn_squad(kind, 1, samples.bounds.get_center(), Vector2.LEFT, 1)
		if s == null:
			return PackedFloat64Array()
		var stats := SiegeSession._definition(
			s, world.db, kind == &"war_captain", kind in [&"imperial_marshal", &"baron_general"]
		)
		if stats.is_empty():
			return PackedFloat64Array()
		if world.front != null and world.front.faction_id == "empire":
			stats[12] *= world.db.rules.traits.empire_drill_spread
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
					SideStats.entry_march(world, s, d.rules.march_speed),
					int(s.def.tier >= rules.find_tier)
				]
			)
		)
	# A courtyard front's counter pavise outside its roster gets its own template here,
	# before the reinforcement tails (Town.append_answer sends the row).
	var counter := PackedFloat64Array()
	if world.front != null and Town.first(world) and not troop_kinds.has(&"pavise"):
		counter = Town.counter_template(world, samples, defs, indexes)
		if counter.is_empty():
			return PackedFloat64Array()
	if not SiegeSession.Roster.append_reinforcements(world, samples, defs, out):
		return PackedFloat64Array()
	tables[0] = defs
	var tactic := world.db.rules.stratagems
	var bolt := &"ballista"
	out.append_array(
		PackedFloat64Array(
			[
				DataConvert.to_int(d.rules.engine_cost.get(String(bolt), -1)),
				world.siege.catalog.machines[bolt].hp,
				tactic.battery_engines[d.difficulty],
				tactic.battery_towers,
				tactic.ruse_turn_distance,
				world.siege.catalog.number("section_depth"),
				world.siege.catalog.number("melee_engine_damage")
			]
		)
	)
	# Seeds are static inputs. Whether and how a ruse is used is decided at
	# the live purchase boundary, not by stepping ahead in the campaign.
	for wave in range(1, d.wave_count):
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([world.rng_seed, "ruse", wave, d.difficulty])
		out.append(rng.state & 0xffffffff)
		out.append((rng.state >> 32) & 0xffffffff)
	for kind in ENGINES:
		var m := SiegeMachine.new(
			1,
			world.siege.catalog.machines[kind],
			0,
			Vector2(world.siege.fortress.x + 100, world.bounds.get_center().y)
		)
		SiegeSession.Towers.append_machine(m, out)
	for label_id: String in ["mercenaries", "necronomicon"]:
		var crown := label_id == "necronomicon"
		var period := tactic.necronomicon_period_ticks if crown else tactic.mercenary_period_ticks
		var chance := tactic.necronomicon_chance if crown else tactic.mercenary_chance
		var groups := tactic.crown_reserve_squads if crown else tactic.mercenary_squads
		var sorted := groups.keys()
		sorted.sort()
		var list := kinds()
		if period < 1 or world.siege.assault_end / period > 512:
			return PackedFloat64Array()
		out.append_array(PackedFloat64Array([period, chance, sorted.size()]))
		for name: String in sorted:
			var kind := StringName(name)
			if not list.has(kind):
				return PackedFloat64Array()
			out.append(list.find(kind))
			out.append(DataConvert.to_int(groups[name]))
		# PCG stream initializers only: no event outcome, victim, lane, ID or
		# live disposition is sampled or predicted during import.
		for tick in range(period, world.siege.assault_end + 1, period):
			var random := RandomNumberGenerator.new()
			random.seed = hash([world.rng_seed, label_id, tick])
			out.append(random.state & 0xffffffff)
			out.append((random.state >> 32) & 0xffffffff)
	if not d.raid and d.camp_day >= 2:
		var camp := world.camp
		out.append_array(
			PackedFloat64Array(
				[world.db.rules.camp.infirmary_ticks, camp.stakes, camp.buildings.size()]
			)
		)
		for name in camp.buildings:
			out.append(EnemyCamp.BUILDINGS.find(name))
		out.append(camp.tents.size())
		for t in camp.tents:
			out.append(EnemyCamp.BRANCHES.find(StringName(str(t["branch"]))))
			out.append(DataConvert.to_int(t["level"]))
			out.append(DataConvert.to_int(t["spent"]))
		for weight in d.intel.lanes:
			out.append(weight)
		var roster_kinds := _troops(world)
		out.append_array(
			PackedFloat64Array(
				[
					d.intel.troops.x,
					d.intel.troops.y,
					roster_kinds.find(&"pavise"),
					world.db.get_unit(&"pavise").cost_gold,
					roster_kinds.find(&"pikeman"),
					world.db.get_unit(&"pikeman").cost_gold
				]
			)
		)
	if (not d.raid and d.camp_day >= 2) or Town.first(world):
		Town.append_sites(world, out)
		if world.front != null and Town.first(world):
			Town.append_answer(world, troop_kinds, out, counter)
	if d.raid:
		out.append_array(
			PackedFloat64Array(
				[
					_troops(world).find(&"saboteur"),
					world.db.get_unit(&"saboteur").cost_gold,
					d.rules.extra_squads[d.difficulty],
					d.rules.smoke_radius,
					world.db.rules.combat.smoke_spread,
					world.db.rules.stratagems.adapt_ranged,
					world.db.rules.stratagems.adapt_riders,
					_troops(world).find(&"pavise"),
					world.db.get_unit(&"pavise").cost_gold,
					_troops(world).find(&"pikeman"),
					world.db.get_unit(&"pikeman").cost_gold,
					world.siege.catalog.machines[&"petardier"].damage,
					world.siege.catalog.machines[&"miner"].damage
				]
			)
		)
		# NightRaid._equipment's charges: price, health and template (battle_defense_plan.cpp).
		for kind: StringName in [&"petardier", &"miner"]:
			out.append(DataConvert.to_int(d.rules.engine_cost.get(String(kind), -1)))
			out.append(world.siege.catalog.machines[kind].hp)
			SiegeSession.Towers.append_machine(
				SiegeMachine.new(
					1,
					world.siege.catalog.machines[kind],
					0,
					Vector2(world.siege.fortress.x + 100, world.bounds.get_center().y)
				),
				out
			)
		out.append(world.siege.machines.size())
		for m in world.siege.machines:
			out.append_array(
				PackedFloat64Array(
					[ENGINES.find(m.profile.id), m.target_section, m.pos.x, m.pos.y, m.hp]
				)
			)
		if d.difficulty:
			out.append(_troops(world).find(&"scout_rider"))
			out.append(world.db.get_unit(&"scout_rider").cost_gold)
		if Hard.dread_night(world):
			out.append(_troops(world).find(&"wight"))
			out.append(world.db.get_unit(&"wight").cost_gold)
	out.append(d.rules.decoy_ticks)
	out.append(d.rules.decoy_distance)
	out.append(d.rules.decoy_sweep)
	if inc.barn_gold and not _veteran(world):
		# Optional tail. Old v22 owners reject additional input rather than
		# ignoring an armed purse. No visitor, payout or tick is predicted.
		out.append_array(
			PackedFloat64Array(
				[
					inc.barn_gold,
					inc.barn_spot.x,
					inc.barn_spot.y,
					rules.barn_reach,
					(
						0
						if reserve_barn and not inc.barn_bandits
						else SiegeIncidents.BANDIT_LINE.hash()
					)
				]
			)
		)
		if not inc.barn_bandits and world.front == null and not reserve_barn:
			# Recruit only: the director rolls for a captain from an independent
			# stream. Send the initial state and rules, not the roll or result.
			if (
				d.difficulty != 0
				or (
					EnemyCaptains.faction_captains(world)
					!= [&"drill_captain", &"war_captain", &"shield_captain"]
				)
				or str(EnemyCaptains.faction_row(world)["retinue"]) != "swordsman"
			):
				return PackedFloat64Array()
			var ring := RandomNumberGenerator.new()
			ring.seed = hash([world.rng_seed, "captains", 0])
			var cap := world.db.rules.captains
			out.append_array(
				PackedFloat64Array(
					[ring.state & 0xffffffff, (ring.state >> 32) & 0xffffffff, cap.chance_percent]
				)
			)
			if not append_single_officer(world, troop_kinds, indexes, out):
				return PackedFloat64Array()
	if world.front != null or _veteran(world):
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([world.rng_seed, "captains", 0])
		out.append_array(
			PackedFloat64Array(
				[
					rng.state & 0xffffffff,
					(rng.state >> 32) & 0xffffffff,
					(
						world.db.rules.captains.hard_extra_chance_percent
						if d.hard and not Hard.fits(world)
						else world.db.rules.captains.chance_percent
					)
				]
			)
		)
	if _veteran(world):
		if Town.first(world):
			var roster_kinds := _troops(world)
			out.append_array(
				PackedFloat64Array(
					[
						roster_kinds.find(&"pavise"),
						world.db.get_unit(&"pavise").cost_gold,
						roster_kinds.find(&"pikeman"),
						world.db.get_unit(&"pikeman").cost_gold,
						tactic.adapt_ranged,
						tactic.adapt_riders,
						tactic.adapt_counters[d.difficulty]
					]
				)
			)
		(
			out
			. append_array(
				PackedFloat64Array(
					[
						_troops(world).find(&"medic"),
						world.db.get_unit(&"medic").cost_gold,
						world.db.get_unit(&"saboteur").cost_gold,
						_troops(world).find(&"saboteur"),
						d.rules.smoke_radius,
						world.db.rules.combat.smoke_spread,
						tactic.sapper_squads[d.difficulty],
						tactic.sapper_traps,
					]
				)
			)
		)
		for wave in d.wave_count:
			out.append(hash([world.rng_seed, wave, "split"]))
		# Veterans can buy an infirmary outright, even before there is
		# an inherited camp to restore on day two.
		out.append(world.db.rules.camp.infirmary_ticks)
		# Hard Story uses the ordinary Veteran captain draw, including no captain.
		if Hard.fits(world):
			if inc.barn_gold:
				out.append_array(
					PackedFloat64Array(
						[
							inc.barn_gold,
							inc.barn_spot.x,
							inc.barn_spot.y,
							rules.barn_reach,
							SiegeIncidents.BANDIT_LINE.hash(),
							int(inc.barn_bandits)
						]
					)
				)
			out.append_array(
				PackedFloat64Array(
					[
						tactic.ruse_reserve_percent,
						tactic.ruse_reserve_ticks,
						_troops(world).find(&"wight"),
						world.db.get_unit(&"wight").cost_gold
					]
				)
			)
			if not append_single_officer(world, _troops(world), indexes, out):
				return PackedFloat64Array()
		# A later veteran morning sends no officer contract (the owner keeps its officer home).
		elif (d.escalation == 9 and d.camp_day < 2) or d.hard:
			var war := world.db.get_unit(&"war_captain")
			if (
				not war.has_tag(&"warcry")
				or not war.has_tag(&"fear")
				or war.is_ranged()
				or war.charge_bonus >= world.db.rules.tactics.recharge_min_bonus
				or (inc.barn_gold and (not d.hard or inc.barn_bandits))
				or (
					EnemyCaptains.faction_captains(world)
					!= [&"drill_captain", &"war_captain", &"shield_captain"]
				)
				or str(EnemyCaptains.faction_row(world)["retinue"]) != "swordsman"
			):
				return PackedFloat64Array()
			var cap := world.db.rules.captains
			if d.hard:
				if cap.hard_guaranteed != 2:
					return PackedFloat64Array()
				if inc.barn_gold:
					out.append_array(
						PackedFloat64Array(
							[inc.barn_gold, inc.barn_spot.x, inc.barn_spot.y, rules.barn_reach]
						)
					)
			out.append_array(
				PackedFloat64Array(
					[
						tactic.ruse_reserve_percent,
						tactic.ruse_reserve_ticks,
						war.cost_gold,
						cap.escort_gap,
						cap.command_range,
						cap.support,
						cap.cry_shock,
						cap.cry_cooldown_ticks,
						war.charge_bonus
					]
				)
			)
			if d.hard:
				out.append_array(
					PackedFloat64Array(
						[
							world.db.get_unit(&"drill_captain").cost_gold,
							cap.focus_pull,
							_troops(world).find(&"wight"),
							world.db.get_unit(&"wight").cost_gold
						]
					)
				)
		elif inc.barn_gold:
			# A later veteran morning keeps the barn whatever the escalation.
			if inc.barn_bandits or (d.escalation not in [6, 7, 8, 10] and d.camp_day < 2):
				return PackedFloat64Array()
			out.append_array(
				PackedFloat64Array(
					[
						inc.barn_gold,
						inc.barn_spot.x,
						inc.barn_spot.y,
						rules.barn_reach,
						tactic.ruse_reserve_percent,
						tactic.ruse_reserve_ticks
					]
				)
			)
			if d.escalation in [6, 8] and d.camp_day < 2:
				if (
					(
						EnemyCaptains.faction_captains(world)
						!= [&"drill_captain", &"war_captain", &"shield_captain"]
					)
					or str(EnemyCaptains.faction_row(world)["retinue"]) != "swordsman"
				):
					return PackedFloat64Array()
				var cap := world.db.rules.captains
				out.append_array(
					PackedFloat64Array(
						[
							world.db.get_unit(&"shield_captain").cost_gold,
							cap.escort_gap,
							cap.command_range,
							cap.support,
							cap.bulwark_rallies
						]
					)
				)
	elif world.front != null:
		var troops := _troops(world)
		if world.front.faction_id == "beasts":
			SiegeSession.Defense.Quay.append(world, troops, out)
			return out
		if Baron.leader(world.front):
			Baron.append(world, troops, out)
			if not append_single_officer(world, troops, indexes, out):
				return PackedFloat64Array()
			return out
		if world.front.faction_id == "barons" and world.front.objective == "evacuate":
			SiegeSession.Defense.append_evacuation(world, troops, out)
			return out
		for kind: StringName in SiegeSession.Defense.Orchard.line_kinds(world.front):
			out.append(troops.find(kind))
			out.append(world.db.get_unit(kind).cost_gold)
		if d.hard or SiegeSession.Defense.Orchard.Horde.bank(world):
			SiegeSession.Defense.Orchard.append_front(world, troops, out)
			return out
		if world.front.objective == "commander":
			SiegeSession.Defense.append_marshal(world, troops, out)
			return out
		var m := world.siege.machines[0]
		out.append_array(
			PackedFloat64Array(
				[m.hp, m.pos.x, m.pos.y, m.profile.id.hash(), m.profile.cover, int(m.profile.wood)]
			)
		)
		if world.water != null:
			var combat := world.db.rules.combat
			out.append_array(
				PackedFloat64Array(
					[
						tactic.ruse_reserve_percent,
						tactic.ruse_reserve_ticks,
						combat.wind_drift_max,
						combat.wind_drift_share
					]
				)
			)
	return out
