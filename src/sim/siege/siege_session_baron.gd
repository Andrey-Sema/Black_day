extends RefCounted
## Orchard Camp has a required kill, not the commander's instant-win rule.
const KINDS: Array[StringName] = [&"scout_rider", &"pavise", &"baron_general"]


static func leader(f: Battlefront) -> bool:
	return f != null and f.objective == "boss" and f.boss_kind == &"baron_general"


# The native importer restores FEAR only on the verified leader slot.
static func leader_tag(kind: StringName, tag: StringName) -> bool:
	return tag in [&"hero", &"boss", &"enemy_only"] or (kind == &"baron_general" and tag == &"fear")


static func allowed(f: Battlefront, kind: StringName) -> bool:
	return leader(f) and (kind in KINDS or kind == &"curse_mage")


static func fits(w: SimWorld) -> bool:
	if (
		w == null
		or not leader(w.front)
		or w.commander == null
		or w.siege == null
		or w.morale == null
	):
		return false
	var f := w.front
	var d := w.commander
	var s := w.siege
	return (
		f.faction_id == "barons"
		and f.boss
		and f.boss_squad == -1
		and f.boss_engine == -1
		and f.terrain == "plain"
		and f.layout == "hill"
		and f.weather == "rain"
		and not f.evac_started
		and not f.evacuated
		and f.camp_id == -1
		and w.water == null
		and w.opening == null
		and w.morale.wounded_routes
		and d.difficulty == AssaultDirector.Difficulty.VETERAN
		and d.escalation == 16
		and d.camp_day == 1
		and d.wave_count == 3
		and not d.oaths
		and not d.raid
		and d.intel == null
		and s.machines.is_empty()
		and s.works.towers.is_empty()
		and s.works.walls.is_empty()
		and s.incidents != null
		and s.incidents.barn_gold > 0
		and not s.incidents.barn_bandits
		and not s.fortress.segments[s.fortress.gate_index].passable()
		and f.faction["line"] == "swordsman"
		and f.faction["screen"] == "pavise"
		and f.faction["special"] == "crossbowman"
		and f.faction["flank"] == "scout_rider"
		and f.faction["engine"] == "ram"
		and (
			EnemyCaptains.faction_captains(w)
			== [&"drill_captain", &"war_captain", &"shield_captain"]
		)
		and EnemyCaptains.faction_row(w)["retinue"] == "swordsman"
	)


static func append(world: SimWorld, troops: Array[StringName], out: PackedFloat64Array) -> void:
	for kind: StringName in [&"swordsman", &"crossbowman", &"scout_rider", &"pavise"]:
		out.append(troops.find(kind))
		out.append(world.db.get_unit(kind).cost_gold)
	SiegeSession.Defense.Orchard.append_marshal_rules(world, troops, out)
	var rules := world.db.rules
	out.append(rules.weather.rain_misfire_chance)
	out.append(rules.camp.infirmary_ticks)
	out.append(rules.stratagems.sapper_squads[world.commander.difficulty])
	out.append(rules.stratagems.sapper_traps)
	for wave in world.commander.wave_count:
		out.append(hash([world.rng_seed, wave, "split"]))
