extends RefCounted
## Wild Host shore and ford defenses. A sortie has no refugees.
const TROOPS := [&"troll", &"wyvern", &"harpy", &"hill_giant"]


static func evacuation_kinds(front: Battlefront) -> Array:
	if front.faction_id == "beasts":
		return TROOPS + [&"war_captain"] if front.terrain == "ford" else TROOPS
	return [&"scout_rider", &"pavise", &"war_captain"]


static func allowed(front: Battlefront, kind: StringName) -> bool:
	return (
		front != null
		and (
			(front.objective == "evacuate" and front.faction_id in ["barons", "beasts"])
			or (front.faction_id == "beasts" and front.objective == "sortie")
		)
		and (kind in [&"bone_guard", &"curse_mage"] or kind in evacuation_kinds(front))
	)


static func entry_matches(w: SimWorld, sortie: bool) -> bool:
	var s := w.siege
	var wall := s.fortress
	var gate := wall.segments[wall.gate_index]
	if not sortie:
		return w.front.camp_id == -1 and s.machines.is_empty() and not gate.passable()
	if w.front.camp_id != 1 or s.machines.size() != 1:
		return false
	var camp := s.machines[0]
	return (
		camp.id == w.front.camp_id
		and camp.profile.id == &"field_camp"
		and camp.active()
		and camp.hp == camp.max_hp
		and camp.target_section == gate.index
		and gate.leaves_open
		and gate.passable()
		and camp.pos == wall.face(gate, 1, 118.0)
	)


static func fits(w: SimWorld) -> bool:
	var field := w.bounds
	var shore := field.position.y + field.size.y * Battlefront.PORT_DEPTH_SHARE
	var x := Battlefront.PORT_X
	var expected := FrontWater.new(field)
	var ford := w.commander.hard
	var sortie := ford and w.front.objective == "sortie"
	if ford:
		var wall := w.siege.fortress
		expected.add_band(
			Battlefront.FORD_X - Battlefront.FORD_HALF_WIDTH,
			Battlefront.FORD_X + Battlefront.FORD_HALF_WIDTH,
			wall.segments[wall.gate_index].center(),
			Battlefront.FORD_BANK
		)
	else:
		expected.add_area(Rect2(x, shore, field.end.x - x, field.end.y - shore))
	var f := w.front
	var d := w.commander
	var s := w.siege
	return (
		f.faction_id == "beasts"
		and (sortie or f.objective == "evacuate")
		and not f.boss
		and f.terrain == ("ford" if ford else "port")
		and f.layout == "plain"
		and f.weather == ("rain" if sortie else "wind" if ford else "fog")
		and not f.evac_started
		and not f.evacuated
		and entry_matches(w, sortie)
		and w.water != null
		and w.water.areas == expected.areas
		and w.opening == null
		and w.morale.wounded_routes
		and (
			d.difficulty
			== (
				AssaultDirector.Difficulty.OATHBOUND if ford else AssaultDirector.Difficulty.VETERAN
			)
		)
		and d.escalation == (23 if sortie else 22 if ford else 19)
		and d.camp_day == 1
		and d.wave_count == 3
		and d.oaths == (AssaultDirector.HARD_OATHS if ford else 0)
		and not d.raid
		and d.intel == null
		and s.works.towers.is_empty()
		and s.works.walls.is_empty()
		and s.incidents != null
		and s.incidents.barn_gold > 0
		and not s.incidents.barn_bandits
		and f.faction["line"] == "troll"
		and f.faction["screen"] == "hill_giant"
		and f.faction["special"] == "wyvern"
		and f.faction["flank"] == "harpy"
		and f.faction["engine"] == "ladder"
		and (EnemyCaptains.faction_captains(w) == [&"war_captain"])
		and EnemyCaptains.faction_row(w)["retinue"] == "troll"
	)


static func append_camp(world: SimWorld, out: PackedFloat64Array) -> void:
	var camp := world.siege.machines[0]
	(
		out
		. append_array(
			PackedFloat64Array(
				[
					camp.hp,
					camp.pos.x,
					camp.pos.y,
					camp.profile.id.hash(),
					camp.profile.cover,
					int(camp.profile.wood),
				]
			)
		)
	)


static func append(world: SimWorld, troops: Array[StringName], out: PackedFloat64Array) -> void:
	var d := world.commander
	var r := world.db.rules
	var sortie := world.front.objective == "sortie"
	if sortie:
		append_camp(world, out)
		out.append(r.weather.rain_misfire_chance)
	else:
		out.append(world.siege.objective_x)
		out.append(world.front.front_rules.evacuate_required)
	out.append_array(
		PackedFloat64Array(
			[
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
	if d.hard:
		var c := r.captains
		var war := world.db.get_unit(&"war_captain")
		out.append_array(
			PackedFloat64Array(
				[
					c.hard_guaranteed,
					c.hard_extra,
					c.command_range,
					c.support,
					c.cry_shock,
					c.cry_cooldown_ticks,
					war.charge_bonus,
					war.cost_gold,
					troops.find(&"war_captain"),
					troops.find(&"wight"),
					world.db.get_unit(&"wight").cost_gold,
					0 if sortie else r.combat.wind_drift_max,
					0 if sortie else r.combat.wind_drift_share,
					r.stratagems.ruse_reserve_percent,
					r.stratagems.ruse_reserve_ticks
				]
			)
		)
	for wave in d.wave_count:
		out.append(hash([world.rng_seed, wave, "split"]))
