extends RefCounted
const Horde = preload("res://src/sim/siege/siege_session_horde.gd")
const Quay = preload("res://src/sim/siege/siege_session_quay.gd")
## Oathbound field formations. Its captain packet carries the cost
## and effect tables, never the outcome of the roll or which escort lives.


## Stable after the battle has begun. Do not re-run admission against
## mutable objectives, purchases or opened gates when projecting a save.
static func company_profile(w: SimWorld) -> bool:
	var f := w.front
	var d := w.commander
	if f == null or d == null or not d.hard:
		return false
	if f.faction_id == "horde":
		return Horde.profile(f, d.escalation)
	if d.escalation == 24 and f.faction_id == "undead":
		return (
			f.terrain == "plain"
			and f.layout == "double"
			and f.objective == "hold"
			and f.weather == "night"
		)
	if d.escalation == 34:
		return (
			f.faction_id == "undead"
			and f.terrain == "ford"
			and f.layout == "river"
			and f.objective == "evacuate"
			and f.weather == "night"
		)
	if d.escalation == 38:
		return (
			f.faction_id == "undead"
			and f.terrain == "ford"
			and f.layout == "river"
			and f.objective == "sortie"
			and f.weather == "fog"
		)
	if d.escalation in [33, 36, 37]:
		return (
			f.faction_id == "undead"
			and f.terrain == "ford"
			and f.layout == ("double" if d.escalation == 36 else "river")
			and f.objective == ("gates" if d.escalation == 36 else "hold")
			and f.weather == ("fog" if d.escalation == 33 else "rain")
		)
	if d.escalation == 35:
		return (
			f.faction_id == "undead"
			and f.terrain == "plain"
			and f.layout == "plain"
			and f.objective == "well"
			and f.weather == "night"
		)
	if d.escalation == 28:
		return (
			f.faction_id == "empire"
			and f.terrain == "plain"
			and f.layout == "plain"
			and f.objective == "well"
		)
	if d.escalation in [26, 27, 29]:
		return (
			f.faction_id == "empire"
			and f.terrain == "ford"
			and f.layout == "river"
			and f.objective == ("evacuate" if d.escalation == 27 else "gates")
		)
	if d.escalation == 32:
		return (
			f.faction_id == "empire"
			and f.terrain == "ford"
			and f.layout == "double"
			and f.objective == "commander"
		)
	if d.escalation == 31:
		return (
			f.faction_id == "empire"
			and f.terrain == "plain"
			and f.layout == "double"
			and f.objective == "sortie"
		)
	if d.escalation in [24, 25]:
		return (
			f.faction_id == "empire"
			and f.terrain == "port"
			and f.layout == "double"
			and f.objective == ("gates" if d.escalation == 24 else "commander")
		)
	if d.escalation == 23:
		if f.faction_id == "empire":
			return f.terrain == "pass" and f.layout == "hill" and f.objective == "hold"
		return f.faction_id == "beasts" and f.terrain == "ford" and f.objective == "sortie"
	if d.escalation in [20, 21]:
		return (
			f.faction_id == "empire"
			and f.terrain == "port"
			and f.layout == "river"
			and f.objective == ("gates" if d.escalation == 20 else "evacuate")
		)
	if d.escalation == 22:
		if f.faction_id == "empire":
			return f.terrain == "port" and f.layout == "double" and f.objective == "well"
		return f.faction_id == "beasts" and f.terrain == "ford" and f.objective == "evacuate"
	return (
		d.escalation == 30
		and f.faction_id == "empire"
		and f.terrain == "plain"
		and f.objective == "hold"
	)


static func river_layout(w: SimWorld, weather: String, terrain := "port") -> bool:
	var f := w.front
	var wall := w.siege.fortress
	if f.terrain != terrain or f.layout != "river" or f.weather != weather or w.water == null:
		return false
	var expected := FrontWater.new(w.bounds)
	if terrain == "ford":
		var x := Battlefront.FORD_X
		expected.add_band(
			x - Battlefront.FORD_HALF_WIDTH,
			x + Battlefront.FORD_HALF_WIDTH,
			wall.segments[wall.gate_index].center(),
			Battlefront.FORD_BANK
		)
	else:
		var shore := w.bounds.position.y + w.bounds.size.y * Battlefront.PORT_DEPTH_SHARE
		var x := Battlefront.PORT_X
		expected.add_area(Rect2(x, shore, w.bounds.end.x - x, w.bounds.end.y - shore))
	var r := w.db.rules.front
	expected.add_band(
		wall.x + r.river_near,
		wall.x + r.river_far,
		wall.segments[wall.gate_index].center(),
		r.causeway_half
	)
	return w.water.areas == expected.areas


static func _terrain(w: SimWorld) -> bool:
	var f := w.front
	if f.faction_id == "horde" and f.layout == "double":
		if f.objective == "boss":
			return f.terrain == "pass" and f.weather == "clear" and w.water == null
		return (
			f.terrain == "plain"
			and f.weather == ("winter" if f.objective == "well" else "wind")
			and w.water == null
		)
	if f.faction_id == "undead" and f.terrain == "plain" and f.layout == "double":
		return f.weather == "night" and w.water == null
	if f.objective == "well" and f.layout == "plain":
		return f.weather == ("night" if f.faction_id == "undead" else "rain") and w.water == null
	if f.layout == "hill":
		return (
			f.terrain == "pass"
			and (f.faction_id == "horde" or f.weather == "wind")
			and w.water == null
		)
	if f.objective == "sortie":
		if f.faction_id == "undead":
			return river_layout(w, "fog", "ford")
		return f.weather == "wind" and w.water == null
	if f.terrain == "ford":
		if f.objective == "evacuate" and f.faction_id == "undead":
			return river_layout(w, "night", "ford")
		if f.layout == "double":
			if (
				f.weather != ("rain" if w.commander.escalation == 36 else "clear")
				or w.water == null
			):
				return false
			var expected := FrontWater.new(w.bounds)
			var wall := w.siege.fortress
			var x := Battlefront.FORD_X
			expected.add_band(
				x - Battlefront.FORD_HALF_WIDTH,
				x + Battlefront.FORD_HALF_WIDTH,
				wall.segments[wall.gate_index].center(),
				Battlefront.FORD_BANK
			)
			return expected.areas == w.water.areas
		var weather := (
			"fog"
			if f.objective == "evacuate" or w.commander.escalation == 33
			else "night" if w.commander.escalation == 29 else "rain"
		)
		return river_layout(w, weather, "ford")
	if f.terrain == "port" and f.layout == "double":
		var y := w.bounds.position.y + w.bounds.size.y * Battlefront.PORT_DEPTH_SHARE
		var x := Battlefront.PORT_X
		var expected := FrontWater.new(w.bounds)
		expected.add_area(Rect2(x, y, w.bounds.end.x - x, w.bounds.end.y - y))
		return (
			f.weather == ("rain" if f.objective == "well" else "wind")
			and w.water != null
			and w.water.areas.size() == 1
			and w.water.areas == expected.areas
		)
	if f.terrain == "port":
		return river_layout(w, "wind" if f.objective == "gates" else "fog")
	return f.layout == "plain" and f.weather == "clear" and w.water == null


static func fits(w: SimWorld) -> bool:
	var f := w.front
	var d := w.commander
	var s := w.siege
	var leader := &"ogre_ram" if f.faction_id == "horde" else &"imperial_marshal"
	return (
		f.faction_id in ["empire", "undead", "horde"]
		and company_profile(w)
		and f.boss == (f.objective in ["boss", "commander"])
		and (not f.boss or (f.boss_kind == leader and f.boss_squad == -1 and f.boss_engine == -1))
		and _terrain(w)
		and not f.well_taint
		and not f.well_lost
		and not f.evac_started
		and not f.evacuated
		and Quay.entry_matches(w, f.objective == "sortie")
		and w.opening == null
		and w.morale.wounded_routes
		and d.difficulty == AssaultDirector.Difficulty.OATHBOUND
		and d.camp_day == 1
		and d.wave_count == 3
		and d.hard
		and d.oaths == AssaultDirector.HARD_OATHS
		and not d.raid
		and d.intel == null
		and s.works.towers.is_empty()
		and s.works.walls.is_empty()
		and s.incidents != null
		and (
			s.incidents.barn_gold == 0
			if (
				(
					f.terrain == "ford"
					and f.faction_id == "empire"
					and f.objective in ["gates", "commander"]
				)
				or (f.faction_id == "horde" and d.escalation in [26, 28, 31])
				or (f.faction_id == "undead" and d.escalation in [24, 33, 34])
				or (f.faction_id != "horde" and f.objective in ["sortie", "well"])
			)
			else s.incidents.barn_gold > 0
		)
		and (
			d.escalation not in [27, 30, 36, 37]
			or s.incidents.barn_spot == SiegeIncidents.barn_point(w)
		)
		and not s.incidents.barn_taken
		and not s.incidents.barn_bandits
		and (
			_hollow_fits(w)
			if f.faction_id == "undead"
			else Horde.fits(w) if f.faction_id == "horde" else _empire_fits(w)
		)
	)


## Supply only the proven retinue combinations. Cavalry threats that
## would require a brace are not admitted by the formation guard.
static func append_hollow(w: SimWorld, troops: Array[StringName]) -> void:
	troops.append(&"necromancer")
	if w.front.objective == "evacuate":
		troops.append_array([&"drill_captain", &"shield_captain"])
		return
	if w.front.objective in ["hold", "gates", "sortie"]:
		troops.append(_first_hollow_officer(w))
	if w.front.objective != "sortie":
		troops.append(&"war_captain")


static func _first_hollow_officer(w: SimWorld) -> StringName:
	return &"shield_captain" if w.commander.escalation in [24, 36, 37, 38] else &"drill_captain"


static func _hollow_fits(w: SimWorld) -> bool:
	var f := w.front
	return (
		not f.raised
		and f.faction["line"] == "bone_guard"
		and f.faction["screen"] == "bone_guard"
		and f.faction["brace"] == "grave_pike"
		and f.faction["special"] == "necromancer"
		and f.faction["flank"] == "wight"
		and f.faction["engine"] == "great_tower"
		and (
			EnemyCaptains.faction_captains(w)
			== [&"shield_captain", &"drill_captain", &"war_captain"]
		)
		and EnemyCaptains.faction_row(w)["retinue"] == "bone_guard"
	)


static func _empire_fits(w: SimWorld) -> bool:
	var f := w.front
	return (
		f.faction["line"] == "imperial_guard"
		and f.faction["screen"] == "imperial_guard"
		and f.faction["special"] == "musketeer"
		and f.faction["flank"] == "reiter"
		and f.faction["engine"] == "bombard"
		and (
			EnemyCaptains.faction_captains(w)
			== [&"drill_captain", &"drill_captain", &"shield_captain"]
		)
		and EnemyCaptains.faction_row(w)["retinue"] == "imperial_guard"
	)


static func append_marshal_rules(
	world: SimWorld, troops: Array[StringName], out: PackedFloat64Array
) -> void:
	var chief := world.db.rules.bosses
	out.append_array(
		PackedFloat64Array(
			[
				troops.find(world.front.boss_kind),
				world.db.get_unit(world.front.boss_kind).cost_gold,
				chief.command_range,
				chief.command_resolve,
				chief.enrage_hp_percent,
				chief.enrage_attack_factor,
				chief.enrage_shock_range,
				chief.enrage_shock
			]
		)
	)


static func append_front(w: SimWorld, troops: Array[StringName], out: PackedFloat64Array) -> void:
	if w.front.faction_id == "horde" and w.front.weather in ["fog", "night"]:
		out.append(w.front.visibility())
	elif w.front.objective == "well":
		var rules := w.front.front_rules
		if w.front.faction_id == "undead":
			out.append(w.front.visibility())
		elif w.front.faction_id == "empire":
			out.append(w.db.rules.weather.rain_misfire_chance)
		out.append(rules.well_radius)
		out.append(rules.well_poison_ticks)
		out.append(rules.well_recover)
	elif w.front.faction_id == "undead" and w.front.objective in ["hold", "gates", "sortie"]:
		if w.front.objective == "sortie":
			Quay.append_camp(w, out)
		out.append(
			(
				w.db.rules.weather.rain_misfire_chance
				if w.front.weather == "rain"
				else w.front.visibility()
			)
		)
	elif w.front.terrain == "ford" and w.front.objective == "gates":
		out.append(
			(
				w.front.visibility()
				if w.front.weather == "night"
				else w.db.rules.weather.rain_misfire_chance
			)
		)
	elif (
		w.front.objective in ["gates", "sortie", "commander"]
		or (w.front.layout == "hill" and w.front.objective != "evacuate")
	):
		if w.front.objective == "commander":
			append_marshal_rules(w, troops, out)
		if w.front.objective == "sortie":
			Quay.append_camp(w, out)
		if w.front.weather == "wind":
			out.append(w.db.rules.combat.wind_drift_max)
			out.append(w.db.rules.combat.wind_drift_share)
	elif w.front.objective == "evacuate":
		out.append(w.siege.objective_x)
		out.append(w.front.front_rules.evacuate_required)
		out.append(w.front.visibility())
	var c := w.db.rules.captains
	var t := w.db.rules.stratagems
	var d := w.commander
	out.append_array(
		PackedFloat64Array(
			[
				c.hard_guaranteed,
				c.hard_extra,
				c.escort_gap,
				c.command_range,
				c.support,
				c.focus_pull,
				c.bulwark_rallies,
				t.sapper_squads[d.difficulty],
				t.sapper_traps,
				t.ruse_reserve_percent,
				t.ruse_reserve_ticks,
				w.db.rules.camp.infirmary_ticks
			]
		)
	)
	var hollow := w.front.faction_id == "undead"
	if w.front.faction_id == "horde":
		Horde.append(w, troops, out)
	elif hollow:
		if w.front.objective in ["hold", "gates", "sortie"]:
			var first := _first_hollow_officer(w)
			out.append(troops.find(first))
			out.append(w.db.get_unit(first).cost_gold)
		if w.front.objective == "evacuate":
			for kind: StringName in [&"drill_captain", &"shield_captain"]:
				out.append(troops.find(kind))
				out.append(w.db.get_unit(kind).cost_gold)
		elif w.front.objective != "sortie":
			var war := w.db.get_unit(&"war_captain")
			out.append_array(
				PackedFloat64Array(
					[
						troops.find(&"war_captain"),
						war.cost_gold,
						c.cry_shock,
						c.cry_cooldown_ticks,
						war.charge_bonus
					]
				)
			)
		var r := w.front.front_rules
		out.append_array(
			PackedFloat64Array(
				[
					r.raise_range,
					r.raise_cooldown_ticks,
					w.front.raise_limit(w),
					w.db.get_unit(&"risen").morale
				]
			)
		)
	else:
		for kind: StringName in [&"wight", &"drill_captain", &"shield_captain"]:
			out.append(troops.find(kind))
			out.append(w.db.get_unit(kind).cost_gold)
	for wave in d.wave_count:
		out.append(hash([w.rng_seed, wave, "split"]))

	var engine := (
		&"great_tower" if hollow else &"ogre_ram" if w.front.faction_id == "horde" else &"bombard"
	)
	var model := w.siege.catalog.machines[engine]
	out.append(DataConvert.to_int(d.rules.engine_cost.get(String(engine), -1)))
	out.append(model.hp)
	SiegeSession.Towers.append_machine(
		SiegeMachine.new(1, model, 0, Vector2(w.siege.fortress.x + 100, w.bounds.get_center().y)),
		out
	)


## Long-lived slot identities, not just the surviving captain count. A
## repeated kind can have multiple dead or living holders with different
## escorts. Never pair them by a search for the first matching kind.
static func project(w: SimWorld, p: Dictionary) -> bool:
	if not p.get("company") is PackedInt32Array:
		return false
	var d := w.commander
	var slots: PackedInt32Array = p.company
	var war := w.front.faction_id in ["beasts", "undead", "horde"]
	var four := (
		(w.front.faction_id == "undead" and d.escalation == 24)
		or (w.front.faction_id == "horde" and d.escalation == 30)
	)
	var count := (
		2
		if (
			(w.front.faction_id == "horde" and not four)
			or (not four and w.front.objective in ["sortie", "well"])
			or (
				not four
				and w.front.faction_id == "undead"
				and w.front.objective in ["hold", "gates"]
			)
			or (not war and w.front.layout in ["river", "double", "hill"])
		)
		else 4
	)
	var cooldowns: PackedInt32Array = []
	if war:
		if not p.get("company_cooldowns") is PackedInt32Array:
			return false
		cooldowns = p.company_cooldowns
		if cooldowns.size() != (count if d.waves else 0):
			return false
	if not d.waves:
		return slots.is_empty()
	if slots.size() != 3 * count:
		return false
	var prev := 0
	d.captain_assault = 0
	d.captain_kinds.clear()
	d.captain_waves.clear()
	for i in count:
		var mode := slots[3 * i]
		var id := slots[3 * i + 1]
		var retinue := slots[3 * i + 2]
		var flank := 2 if d.escalation in [36, 37] else 0
		var expected := flank if w.front.objective in ["hold", "gates"] and i == 0 else 1
		if w.front.faction_id == "horde":
			expected = Horde.officer_mode(d.escalation, i)
		elif d.escalation == 38:
			expected = 2
		elif d.escalation == 34:
			expected = 2 if i == 3 else 0
		elif four:
			expected = 2 if i == 1 else 1
		if (
			(war and (mode != expected or cooldowns[i] < 0))
			or (not war and mode not in [0, 2])
			or (
				not war
				and w.front.objective == "well"
				and w.front.terrain == "plain"
				and mode != (2 if i == 0 else 0)
			)
			or (
				not war
				and (w.front.objective == "sortie" or w.front.layout == "hill")
				and mode != 0
			)
			or (
				not war
				and w.front.terrain == "ford"
				and (
					mode
					!= (
						2
						if (
							d.escalation == 32
							or (d.escalation == 26 and i == 0)
							or (d.escalation == 27 and i == 1)
						)
						else 0
					)
				)
			)
			or (
				not war
				and w.front.terrain == "port"
				and (
					mode
					!= (
						2
						if w.front.objective == "evacuate" or (d.escalation == 24 and i == 0)
						else 0
					)
				)
			)
		):
			return false
		var kind: StringName = [&"drill_captain", &"war_captain", &"shield_captain"][mode]
		d.captain_kinds.append(kind)
		d.captain_waves.append(i / 2)
		if id == -1 and retinue == -1:
			continue
		if retinue <= prev or id != retinue + 1 or i / 2 >= d.waves:
			return false
		prev = id
		var officer := w.get_squad(id)
		if officer != null:
			if officer.def.id != kind or officer.team != 1:
				return false
			if war:
				officer.ability_ready = cooldowns[i]
			officer.escort_id = retinue
			officer.look = EnemyCaptains.faction_look(w)
		var guard := w.get_squad(retinue)
		if guard != null:
			if (
				(
					guard.def.id
					!= (
						&"bone_guard"
						if w.front.faction_id == "undead"
						else (
							&"orc_raider"
							if w.front.faction_id == "horde"
							else (&"troll" if war else &"imperial_guard")
						)
					)
				)
				or guard.team != 1
			):
				return false
			guard.look = EnemyCaptains.faction_look(w)
	return true


static func line_kinds(front: Battlefront) -> Array[StringName]:
	var units: Array[StringName] = [&"imperial_guard", &"musketeer", &"reiter"]
	if front.faction_id == "undead":
		units = [&"bone_guard", &"necromancer", &"wight"]
	elif front.faction_id == "horde":
		units = [&"orc_raider", &"goblin_sapper", &"tunneler"]
	return units
