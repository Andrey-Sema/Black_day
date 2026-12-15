extends RefCounted
## A single fogbound shore with no officer in the independent day-one roll.
const TROOPS := [&"troll", &"wyvern", &"harpy", &"hill_giant"]


static func evacuation_kinds(front: Battlefront) -> Array:
	return TROOPS if front.faction_id == "beasts" else [&"scout_rider", &"pavise", &"war_captain"]


static func allowed(front: Battlefront, kind: StringName) -> bool:
	return (
		front != null
		and front.objective == "evacuate"
		and (kind in [&"bone_guard", &"curse_mage"] or kind in evacuation_kinds(front))
	)


static func fits(w: SimWorld) -> bool:
	var field := w.bounds
	var shore := field.position.y + field.size.y * Battlefront.PORT_DEPTH_SHARE
	var x := Battlefront.PORT_X
	var expected := FrontWater.new(field)
	expected.add_area(Rect2(x, shore, field.end.x - x, field.end.y - shore))
	var f := w.front
	var d := w.commander
	var s := w.siege
	return (
		f.faction_id == "beasts"
		and f.objective == "evacuate"
		and not f.boss
		and f.terrain == "port"
		and f.layout == "plain"
		and f.weather == "fog"
		and not f.evac_started
		and not f.evacuated
		and f.camp_id == -1
		and w.water != null
		and w.water.areas == expected.areas
		and w.opening == null
		and w.morale.wounded_routes
		and d.difficulty == AssaultDirector.Difficulty.VETERAN
		and d.escalation == 19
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
		and f.faction["line"] == "troll"
		and f.faction["screen"] == "hill_giant"
		and f.faction["special"] == "wyvern"
		and f.faction["flank"] == "harpy"
		and f.faction["engine"] == "ladder"
		and (EnemyCaptains.faction_captains(w) == [&"war_captain"])
		and EnemyCaptains.faction_row(w)["retinue"] == "troll"
	)


static func append(world: SimWorld, troops: Array[StringName], out: PackedFloat64Array) -> void:
	var d := world.commander
	var r := world.db.rules
	out.append_array(
		PackedFloat64Array(
			[
				world.siege.objective_x,
				world.front.front_rules.evacuate_required,
				world.front.visibility(),
				r.traits.beasts_terror_pressure,
				r.camp.infirmary_ticks,
				r.stratagems.sapper_squads[d.difficulty],
				r.stratagems.sapper_traps
			]
		)
	)
	for kind: StringName in TROOPS:
		out.append(troops.find(kind))
		out.append(world.db.get_unit(kind).cost_gold)
	for wave in d.wave_count:
		out.append(hash([world.rng_seed, wave, "split"]))
