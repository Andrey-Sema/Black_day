extends RefCounted
const Town = preload("res://src/sim/siege/siege_session_town.gd")
const Hard = preload("res://src/sim/siege/siege_session_hard.gd")

const Baron = preload("res://src/sim/siege/siege_session_baron.gd")
const Quay = preload("res://src/sim/siege/siege_session_quay.gd")
const Orchard = preload("res://src/sim/siege/siege_session_orchard.gd")
const Escort = preload("res://src/sim/siege/siege_session_escort.gd")
## A defense imports the actual deployed day boundary, never an invented
## mirrored attack. No commander update, shop order or RNG draw during capture.

# Doctrines whose whole battle effect is the garrison's drill at deployment
# (imported with the roster) or the attackers' weakness on hiring (director inputs).
const Doctrines = preload("res://src/sim/siege/siege_session_doctrine.gd")
const DOCTRINE: Array[String] = Doctrines.LIST
## An explicit NativeDefense mode flag; the raid's camp day is still one.
const HUNGRY_RAID_MODE := 128


static func configuration(w: SimWorld, ordinary_trial := false) -> Dictionary:
	if (
		w == null
		or w.tick != 0
		or w.attacker_controlled
		or w.assault_player != null
		or w.siege == null
		or w.commander == null
		or w.supplies == null
		or w.morale == null
		or w.camp == null
		or (
			w.front != null
			and not (
				ordinary_trial
				and (
					_empire_sortie(w)
					or _empire_marshal(w)
					or Baron.fits(w)
					or Orchard.Horde.bank(w)
					or _evacuation(w)
					or Orchard.fits(w)
					or Quay.fits(w)
				)
			)
			and SiegeRefusal.hit(true, "day: this front")
		)
		or (w.front == null and w.water != null)
		or SiegeRefusal.hit(not w.army_balance, "day: old army rules")
		or not w.siege_tuning
		or not w.castle_balance
		or not w.corpses.is_empty()
		or not w.projectiles.active.is_empty()
		or SiegeRefusal.hit(w.bounds != w.db.siege.march_field(true, true), "day: the field's size")
	):
		return {}
	var d := w.commander
	var s := w.siege
	var o := w.opening
	var p := w.supplies
	var veteran_trial := ordinary_trial and (_veteran(w) or Hard.fits(w))
	if d.raid:
		if SiegeRefusal.hit(not _night(w), "night: the raid's terms"):
			return {}
	elif (
		not d.west_front
		or (w.front == null and not s.machines.is_empty())
		or SiegeRefusal.hit(not _day_camp(w), "day: the enemy's camp")
		or (
			w.front == null
			and not _opening(d, o, ordinary_trial)
			and not veteran_trial
			and not ((ordinary_trial or d.camp_day >= 2) and Escort.fits(w))
			and SiegeRefusal.hit(true, "day: difficulty %d, oaths %d" % [d.difficulty, d.oaths])
		)
	):
		return {}
	var hard_front := (
		d.hard and ordinary_trial and w.front != null and (Orchard.fits(w) or Quay.fits(w))
	)
	if (
		d.endless
		or (d.hard and not (veteran_trial or hard_front))
		or d.west_raid != d.raid
		or d.waves
		or d.spent
		or d.west_spent
		or d.next_wave != 1
		or not d.recent_lane_losses.is_empty()
		or d.smoke_until
		or d.feint_until
		or (d.escalation and (d.raid or (o != null and o.kind != "escort")))
		or s.phase != SiegeBattle.Phase.ASSAULT
		or s.winner != SimWorld.NO_WINNER
		or not s.fortress.west_march
		or not s.fortress.west_field
		or s.fortress.ring == null
		or s.ring_turrets == null
		or s.corners != null
		or s.incidents == null
		or not s.tasks.is_empty()
		or not s.shots.is_empty()
		or s.gate_sealed
		or SiegeRefusal.hit(not Doctrines.tower_damage_fits(s), "day: tower damage")
		or SiegeRefusal.hit(not Doctrines.fortification_fits(w), "day: fort doctrine")
		or s.engine_rate
		or s.powder_heat
		or SiegeRefusal.hit(
			not preload("res://src/sim/siege/siege_session_keep.gd").fits(w), "day: the keep"
		)
		or s.keep.held_ticks
		or not s.night_repair_enabled()
		or (p.armor and not Town.first(w))
		or p.powder_spent
		or p.warehouse_lost
		or p.kills
		or p.bounty
		or p.crystals
		or p.shooter_gold
		or SiegeRefusal.hit(not Doctrines.fits(p.doctrine), "day: doctrine")
		or SiegeRefusal.hit(not Town.courtyard(w), "day: the courtyard")
		or p.found_gold
		or w.camp.opened
	):
		return {}
	for squad in w.squads:
		if squad.team != 0:
			return {}
	for tower: SiegeTower in s.towers.values():
		if tower.ready_at or tower.struck_until or tower.heat_until or tower.sabotaged_until:
			return {}
	for trap: SiegeTrap in s.traps.values():
		if trap.ready_at or trap.spent or trap.heat_until:
			return {}
	return {"ring": true, "act": s.ring_turrets.act_id, "morale": true, "powder": p.powder}


# Rain on the ford is a separate contract. A commander can win the
# defense on death, without waiting for the other two scheduled waves.
static func _empire_marshal(w: SimWorld) -> bool:
	var f := w.front
	var d := w.commander
	var s := w.siege
	if (
		f.faction_id != "empire"
		or f.terrain != "ford"
		or f.layout != "plain"
		or f.weather != "rain"
		or f.objective != "commander"
		or not f.boss
		or f.boss_kind != &"imperial_marshal"
		or f.boss_squad != -1
		or f.boss_engine != -1
		or f.camp_id != -1
		or w.water == null
		or w.opening != null
		or d.raid
		or d.oaths
		or d.escalation != 20
		or d.camp_day != 1
		or not w.morale.wounded_routes
		or d.difficulty != AssaultDirector.Difficulty.VETERAN
		or d.intel != null
		or d.wave_count != 3
		or not s.machines.is_empty()
		or s.incidents == null
		or not s.incidents.barn_gold
		or not s.incidents.barn_bandits
		or f.faction["line"] != "imperial_guard"
		or f.faction["screen"] != "imperial_guard"
		or f.faction["special"] != "musketeer"
		or f.faction["flank"] != "reiter"
		or f.faction["engine"] != "bombard"
	):
		return false
	for tower: SiegeTower in s.towers.values():
		if tower.hp > 0 and tower.profile.mode == &"magic":
			return false
	var wall := s.fortress
	var gate := wall.segments[wall.gate_index]
	var expected := FrontWater.new(w.bounds)
	expected.add_band(
		Battlefront.FORD_X - Battlefront.FORD_HALF_WIDTH,
		Battlefront.FORD_X + Battlefront.FORD_HALF_WIDTH,
		gate.center(),
		Battlefront.FORD_BANK
	)
	return not gate.passable() and w.water.areas == expected.areas


# The shoreline is ordered before both banks. The crossing belongs to
# the existing ring gate; no extra opening or legacy river gate is allowed.
static func _sortie_terrain(w: SimWorld) -> bool:
	var f := w.front
	if f.terrain == "pass":
		return f.layout == "plain" and f.weather == "winter" and w.water == null
	return w.commander.escalation == 18 and Orchard.river_layout(w, "wind")


# Veteran sortie is a distinct front: the pre-existing field camp is the
# objective, not one of the director's shops. Reject every unsupported rule.
static func _empire_sortie(w: SimWorld) -> bool:
	var f := w.front
	var d := w.commander
	var s := w.siege
	var wall := s.fortress
	if (
		f.faction_id != "empire"
		or not _sortie_terrain(w)
		or f.objective != "sortie"
		or f.boss
		or f.camp_id != 1
		or w.opening != null
		or d.raid
		or d.oaths
		or not w.morale.wounded_routes
		or d.difficulty != AssaultDirector.Difficulty.VETERAN
		or d.camp_day != 1
		or d.intel != null
		or d.wave_count != 3
		or s.machines.size() != 1
		or s.incidents == null
		or s.incidents.barn_gold
		or f.faction["line"] != "imperial_guard"
		or f.faction["screen"] != "imperial_guard"
		or f.faction["special"] != "musketeer"
		or f.faction["flank"] != "reiter"
	):
		return false
	var camp := s.machines[0]
	var gate := wall.segments[wall.gate_index]
	return (
		camp.id == f.camp_id
		and camp.profile.id == &"field_camp"
		and camp.active()
		and camp.hp == camp.max_hp
		and camp.target_section == gate.index
		and gate.leaves_open
		and gate.passable()
		and camp.pos == wall.face(gate, 1, 118.0)
	)


# Plain veteran: no frontier doctrine, preassigned captain or field works, raid or
# opening. The day boundary separately requires the authored campaign route. A later
# veteran morning (not oathbound) carries yesterday's intel and the enemy camp.
static func _veteran(w: SimWorld) -> bool:
	var d := w.commander
	var s := w.siege
	var later := d.camp_day >= 2 and d.difficulty == AssaultDirector.Difficulty.VETERAN
	var day_oaths := AssaultDirector.Oath.DOUBLE_FRONT if d.escalation in [8, 10] else 0
	return (
		w.front == null
		and w.opening == null
		and (d.camp_day == 1 or later)
		and not d.raid
		and (
			(
				d.difficulty == AssaultDirector.Difficulty.VETERAN
				and not d.hard
				and d.escalation in [5, 6, 7, 8, 9, 10, 11]
				# A raid-scheduling oath alone does not change this daylight contract.
				and (
					d.oaths == day_oaths
					or (day_oaths == 0 and d.oaths == AssaultDirector.Oath.NIGHT_RAIDS)
				)
			)
			or (
				d.difficulty == AssaultDirector.Difficulty.OATHBOUND
				and d.hard
				and d.escalation in [12, 13]
				and d.oaths == AssaultDirector.HARD_OATHS
			)
		)
		and (d.intel != null) == later
		and d.wave_count == 3
		and d.captain_kinds.is_empty()
		and s.incidents != null
		and (
			not s.incidents.barn_bandits
			if later
			else (
				(s.incidents.barn_gold > 0 and not s.incidents.barn_bandits)
				if d.escalation in [6, 7, 8, 10, 12]
				else s.incidents.barn_gold == 0
			)
		)
		and w.morale.wounded_routes
	)


static func _opening(d: AssaultDirector, opening: StoryOpening, ordinary_trial: bool) -> bool:
	if opening == null:
		# Ordinary recruit defense is not a reserve mission with zero duration.
		# Night raids change the nights, not the day's wave.
		return (
			(ordinary_trial or d.camp_day >= 2)
			and d.difficulty == 0
			and (
				(d.oaths & ~(AssaultDirector.Oath.NIGHT_RAIDS | AssaultDirector.Oath.DOUBLE_FRONT))
				== 0
			)
		)
	return (
		opening.kind == "reserve"
		and not opening.complete
		and not opening.held
		and not opening.blocked
		and not opening.escorted
		and not opening.reserve_count
	)


static func _day_camp(w: SimWorld) -> bool:
	var d := w.commander
	var p := w.supplies
	var c := w.camp
	if SiegeRefusal.hit(d.camp_day > 1 and d.intel == null, "camp: no news of yesterday"):
		return false
	if c.asleep or c.spent or not c.tent_ids.is_empty() or not c.building_ids.is_empty():
		return false
	if d.camp_day == 1:
		return (
			not p.hungry
			and (Town.first(w) or p.buildings == PackedStringArray(["warehouse"]))
			and c.buildings.is_empty()
			and c.tents.is_empty()
		)
	# The second morning: yesterday's intelligence, the camp and the defenders'
	# buildings (a courtyard goes through Town); the store may still stand.
	return (
		d.camp_day >= 2
		and d.intel != null
		and d.intel.lanes.size() == w.siege.fortress.segments.size()
		and (
			not d.difficulty or (d.difficulty == AssaultDirector.Difficulty.VETERAN and not d.hard)
		)
		and not SiegeRefusal.hit(
			c.day != d.camp_day - 1, "camp: of day %d on day %d" % [c.day, d.camp_day]
		)
		and (p.buildings.is_empty() or Town.first(w))
		and EnemyCamp.valid(c.write(w))
	)


static func _night(w: SimWorld) -> bool:
	var camp := w.camp
	var d := w.commander
	if (
		d.camp_day != 1
		or not _night_stock(w)
		or w.opening != null
		or not camp.asleep
		or d.west_front
		or d.wave_count != 1
		or d.raid_smoke_squad != -1
		or d.vigor_level >= 0
		or (d.oaths & ~AssaultDirector.Oath.NIGHT_RAIDS) != 0  # the oath only schedules raids
		# A veteran raid adds a second front (NightRaid._second_front); oathbound is not ported.
		or (d.difficulty and (d.hard or d.difficulty != AssaultDirector.Difficulty.VETERAN))
		or w.siege.machines.size() != camp.tents.size() + camp.buildings.size()
	):
		return false
	for i in w.siege.machines.size():
		var machine := w.siege.machines[i]
		var expected := &"tent" if i < camp.tents.size() else &"camp_works"
		if (
			machine.id != i + 1
			or machine.profile.id != expected
			or not machine.active()
			or machine.hp != machine.max_hp
		):
			return false
	return true


static func encode(w: SimWorld, extra := PackedFloat64Array()) -> PackedFloat64Array:
	if w.commander == null:
		return PackedFloat64Array([0])
	var d := w.commander
	var o := w.opening
	var s := w.siege
	var p := w.supplies
	# The escort rides on an ordinary day (Escort.packet); only the reserve is a task mode.
	if o != null and o.kind == "escort":
		o = null
	var mode := 1 if d.raid or o != null else (4 if d.difficulty else 2)
	if Hard.fits(w):
		mode = 39
	if w.front != null:
		if Baron.leader(w.front):
			mode = 38
		elif Orchard.Horde.bank(w):
			mode = 36
		elif d.hard and w.front.faction_id == "horde" and Orchard.company_profile(w):
			mode = {26: 30, 27: 32, 28: 33, 29: 31, 30: 34, 31: 35}.get(d.escalation, 0)
		elif d.hard and w.front.faction_id == "undead" and Orchard.company_profile(w):
			mode = {24: 29, 33: 24, 34: 28, 35: 23, 36: 26, 37: 25, 38: 27}.get(d.escalation, 0)
		elif d.hard and w.front.faction_id == "empire" and w.front.layout == "hill":
			mode = 20
		elif (
			d.hard
			and w.front.faction_id == "empire"
			and w.front.layout == "plain"
			and w.front.objective == "well"
		):
			mode = 22
		elif d.hard and w.front.faction_id == "empire" and w.front.layout == "double":
			if w.front.objective == "well":
				mode = 21
			elif w.front.objective == "commander":
				mode = 19 if w.front.terrain == "ford" else 18
			else:
				mode = 17 if w.front.objective == "sortie" else 16
		elif d.hard and w.front.faction_id == "empire" and w.front.layout == "river":
			if w.front.terrain == "ford":
				mode = (
					15
					if w.front.objective == "evacuate"
					else 14 if w.front.weather == "night" else 13
				)
			else:
				mode = 11 if w.front.objective == "gates" else 12
		elif d.hard:
			mode = (
				10 if w.front.objective == "sortie" else 9 if w.front.faction_id == "beasts" else 7
			)
		elif w.front.objective == "evacuate":
			mode = 8 if w.front.faction_id == "beasts" else 6
		else:
			mode = 5 if w.front.objective == "commander" else 3
	if Town.first(w):
		mode += Town.YARD_MODE
	if d.raid and p.hungry:
		mode += HUNGRY_RAID_MODE
	var payload := PackedFloat64Array(
		[
			mode,
			d.camp_day,
			d.difficulty,
			d.oaths,
			int(d.raid),
			o.deadline if o != null else 0,
			o.needed if o != null else 0,
			o.point.x if o != null else 0,
			o.point.y if o != null else 0,
			o.radius if o != null else 0,
			d.budget,
			d.budget_ceiling,
			d.west_budget,
			d.spent,
			d.west_spent,
			d.next_wave,
			d.waves,
			d.wave_count,
			d.extra_squads,
			d.extra_ladders,
			s.enemy_engine_hp_percent,
			s.crown_reserves_left,
			p.mana,
			o.held if o != null else 0,
			int(o != null and o.complete),
			int(o != null and o.blocked),
			p.starting_gold,
			p.powder_spent
		]
	)
	payload.append_array(preload("res://src/sim/siege/siege_session_director.gd").inputs(w))
	payload.append_array(extra)
	return payload


# The commander extension follows the common faction roster. Rules and
# deterministic seeds only; C++ issues the actual purchases and decisions.
static func append_marshal(
	world: SimWorld, troops: Array[StringName], out: PackedFloat64Array
) -> void:
	var d := world.commander
	var tactic := world.db.rules.stratagems
	Orchard.append_marshal_rules(world, troops, out)
	var model := world.siege.catalog.machines[&"bombard"]
	var base := world.siege.fortress.x
	out.append_array(
		PackedFloat64Array(
			[
				world.db.rules.weather.rain_misfire_chance,
				world.db.rules.camp.infirmary_ticks,
				tactic.sapper_squads[d.difficulty],
				tactic.sapper_traps,
				DataConvert.to_int(d.rules.engine_cost.get("bombard", -1)),
				model.hp
			]
		)
	)
	for wave in d.wave_count:
		out.append(hash([world.rng_seed, wave, "split"]))
	SiegeSession.Towers.append_machine(
		SiegeMachine.new(1, model, 0, Vector2(base + 100, world.bounds.get_center().y)), out
	)


static func _evacuation(w: SimWorld) -> bool:
	var f := w.front
	var d := w.commander
	var s := w.siege
	return (
		f.faction_id == "barons"
		and f.objective == "evacuate"
		and not f.boss
		and f.terrain == "pass"
		and f.layout == "plain"
		and f.weather == "wind"
		and not f.evac_started
		and not f.evacuated
		and f.camp_id == -1
		and w.water == null
		and w.opening == null
		and w.morale.wounded_routes
		and d.difficulty == AssaultDirector.Difficulty.VETERAN
		and d.escalation == 14
		and d.camp_day == 1
		and d.wave_count == 3
		and not d.oaths
		and not d.raid
		and d.intel == null
		and s.machines.is_empty()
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


static func append_evacuation(
	world: SimWorld, troops: Array[StringName], out: PackedFloat64Array
) -> void:
	var d := world.commander
	var cap := world.db.rules.captains
	var war := world.db.get_unit(&"war_captain")
	var tactic := world.db.rules.stratagems
	var combat := world.db.rules.combat
	out.append_array(
		PackedFloat64Array(
			[
				world.siege.objective_x,
				world.front.front_rules.evacuate_required,
				war.cost_gold,
				cap.escort_gap,
				cap.command_range,
				cap.support,
				cap.cry_shock,
				cap.cry_cooldown_ticks,
				war.charge_bonus,
				combat.wind_drift_max,
				combat.wind_drift_share,
				world.db.rules.camp.infirmary_ticks,
				tactic.sapper_squads[d.difficulty],
				tactic.sapper_traps
			]
		)
	)
	for kind: StringName in [&"swordsman", &"crossbowman", &"scout_rider", &"pavise"]:
		out.append(troops.find(kind))
		out.append(world.db.get_unit(kind).cost_gold)
	for wave in d.wave_count:
		out.append(hash([world.rng_seed, wave, "split"]))


static func append_refugees(
	world: SimWorld, samples: SimWorld, defs: PackedFloat64Array, out: PackedFloat64Array
) -> bool:
	var refugees := samples.spawn_squad(
		&"refugees", 0, samples.bounds.get_center(), Vector2.LEFT, 1
	)
	if refugees == null or not refugees.def.civilian:
		return false
	var stats := SiegeSession._definition(refugees, world.db)
	if stats.is_empty():
		return false
	defs.append_array(stats)
	out.append_array(PackedFloat64Array([samples.squads.size() - 1, refugees.def.morale]))
	return true


static func _night_stock(w: SimWorld) -> bool:
	if not w.supplies.buildings.has("warehouse") and not (Town.first(w) and Town.no_store(w)):
		return false
	for kind in w.supplies.buildings:
		if kind != "warehouse" and kind not in Town.STOCK:
			return false
	return true
