extends RefCounted
## Empire Oathbound field formation. Its captain packet carries the cost
## and effect tables, never the outcome of the roll or which escort lives.


static func fits(w: SimWorld) -> bool:
	var f := w.front
	var d := w.commander
	var s := w.siege
	return (
		f.faction_id == "empire"
		and f.objective == "hold"
		and not f.boss
		and f.terrain == "plain"
		and f.layout == "plain"
		and f.weather == "clear"
		and not f.evac_started
		and not f.evacuated
		and f.camp_id == -1
		and w.water == null
		and w.opening == null
		and w.morale.wounded_routes
		and d.difficulty == AssaultDirector.Difficulty.OATHBOUND
		and d.escalation == 30
		and d.camp_day == 1
		and d.wave_count == 3
		and d.hard
		and d.oaths == AssaultDirector.HARD_OATHS
		and not d.raid
		and d.intel == null
		and s.machines.is_empty()
		and s.works.towers.is_empty()
		and s.works.walls.is_empty()
		and s.incidents != null
		and s.incidents.barn_gold > 0
		and not s.incidents.barn_bandits
		and not s.fortress.segments[s.fortress.gate_index].passable()
		and f.faction["line"] == "imperial_guard"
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


static func append_front(w: SimWorld, troops: Array[StringName], out: PackedFloat64Array) -> void:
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
	for kind: StringName in [&"wight", &"drill_captain", &"shield_captain"]:
		out.append(troops.find(kind))
		out.append(w.db.get_unit(kind).cost_gold)
	for wave in d.wave_count:
		out.append(hash([w.rng_seed, wave, "split"]))

	var model := w.siege.catalog.machines[&"bombard"]
	out.append(DataConvert.to_int(d.rules.engine_cost.get("bombard", -1)))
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
	if not d.waves:
		return slots.is_empty()
	if slots.size() != 12:
		return false
	var prev := 0
	d.captain_assault = 0
	d.captain_kinds.clear()
	d.captain_waves.clear()
	for i in 4:
		var mode := slots[3 * i]
		var id := slots[3 * i + 1]
		var retinue := slots[3 * i + 2]
		if mode not in [0, 2]:
			return false
		var kind := &"drill_captain" if not mode else &"shield_captain"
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
			officer.escort_id = retinue
			officer.look = EnemyCaptains.faction_look(w)
		var guard := w.get_squad(retinue)
		if guard != null:
			if guard.def.id != &"imperial_guard" or guard.team != 1:
				return false
			guard.look = EnemyCaptains.faction_look(w)
	return true
