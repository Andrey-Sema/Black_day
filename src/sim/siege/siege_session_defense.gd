extends RefCounted
## A defense imports the actual deployed day boundary, never an invented
## mirrored attack. No commander update, shop order or RNG draw during capture.


static func configuration(w: SimWorld) -> Dictionary:
	if (
		w == null
		or w.tick != 0
		or w.attacker_controlled
		or w.assault_player != null
		or w.siege == null
		or w.opening == null
		or w.commander == null
		or w.supplies == null
		or w.morale == null
		or w.camp == null
		or w.front != null
		or w.water != null
		or not w.army_balance
		or not w.siege_tuning
		or not w.castle_balance
		or not w.corpses.is_empty()
		or not w.projectiles.active.is_empty()
		or w.bounds != w.db.siege.march_field(true, true)
	):
		return {}
	var d := w.commander
	var s := w.siege
	var o := w.opening
	var p := w.supplies
	if (
		d.endless
		or d.raid
		or d.hard
		or d.west_raid
		or not d.west_front
		or d.waves
		or d.spent
		or d.west_spent
		or d.next_wave != 1
		or not d.recent_lane_losses.is_empty()
		or d.smoke_until
		or d.feint_until
		or d.escalation
		or d.camp_day != 1
		or s.phase != SiegeBattle.Phase.ASSAULT
		or s.winner != SimWorld.NO_WINNER
		or not s.fortress.west_march
		or not s.fortress.west_field
		or s.fortress.ring == null
		or s.ring_turrets == null
		or s.corners != null
		or s.incidents == null
		or not s.machines.is_empty()
		or not s.tasks.is_empty()
		or not s.shots.is_empty()
		or s.gate_sealed
		or s.wall_guard
		or s.tower_damage
		or s.tower_health
		or s.tower_rate
		or s.engine_rate
		or s.tower_reach
		or s.powder_heat
		or s.keep.level
		or s.keep.held_ticks
		or s.keep.hp != s.keep.max_hp
		or not s.night_repair_enabled()
		or o.kind != "reserve"
		or o.complete
		or o.held
		or o.blocked
		or o.escorted
		or o.reserve_count
		or p.hungry
		or p.armor
		or p.powder_spent
		or p.warehouse_lost
		or p.kills
		or p.bounty
		or p.crystals
		or p.shooter_gold
		or not p.books.is_empty()
		or not p.doctrine.is_empty()
		or p.buildings != PackedStringArray(["warehouse"])
		or p.bow_school_stage
		or p.smithy_working
		or p.found_gold
		or not w.camp.buildings.is_empty()
		or not w.camp.tents.is_empty()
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


static func encode(w: SimWorld, extra := PackedFloat64Array()) -> PackedFloat64Array:
	if w.commander == null:
		return PackedFloat64Array([0])
	var d := w.commander
	var o := w.opening
	var s := w.siege
	var p := w.supplies
	var payload := PackedFloat64Array(
		[
			1,
			d.camp_day,
			d.difficulty,
			d.oaths,
			int(d.raid),
			o.deadline,
			o.needed,
			o.point.x,
			o.point.y,
			o.radius,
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
			o.held,
			int(o.complete),
			int(o.blocked),
			p.starting_gold,
			p.powder_spent
		]
	)
	payload.append_array(preload("res://src/sim/siege/siege_session_director.gd").inputs(w))
	payload.append_array(extra)
	return payload
