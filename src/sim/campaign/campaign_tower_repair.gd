class_name CampaignTowerRepair
extends RefCounted
## Paid repair of a single tower at its field location or exact wall site.


static func price(state: CampaignState, tower: SiegeTower = null) -> int:
	var cost := Doctrine.discount(state, "repair_percent", CampaignFort.repair_base(state.economy))
	return cost + (state.economy.tower_rebuild_surcharge if tower != null and tower.hp == 0 else 0)


static func field_wall_price(state: CampaignState) -> int:
	return Doctrine.discount(state, "repair_percent", CampaignFort.wall_repair_price(state.economy))


static func pay_for(
	state: CampaignState, siege: SiegeBattle, section: int, site: int, at: Vector2
) -> String:
	var tower: SiegeTower = (
		siege.works.tower_at(at, 0.0, true) if at.is_finite() else siege.towers.get(site)
	)
	if tower == null or (not tower.on_field() and tower.section != section):
		return "There is no tower here."
	var full := tower.max_hp(siege.catalog)
	if tower.hp >= full:
		return "This section is already repaired."
	var reason := restoration_blocker(siege, tower, state)
	if not reason.is_empty():
		return reason
	var cost := price(state, tower)
	if state.gold < cost:
		return "This work costs %d gold." % cost
	var mend := maxi(1, full * state.economy.tower_repair_percent / 100)
	var rebuilding := tower.hp == 0
	state.pay("fort", cost)
	tower.hp = mini(full, tower.hp + mend)
	if rebuilding:
		if tower.in_wall and not tower.on_field():
			var wall := siege.fortress.segment(tower.section)
			if wall.tower_profile == &"":
				WallTowerWorks.install(siege, wall, tower.profile.id)
		RingTurrets.refresh_overlap(siege)
		siege.works.revision += 1
	return ""


static func restoration_blocker(
	siege: SiegeBattle, tower: SiegeTower, state: CampaignState = null
) -> String:
	if tower.hp > 0 or tower.on_field():
		return ""
	var wall := siege.fortress.segment(tower.section)
	if wall == null or wall.hp <= 0 or wall.dismantled or wall.captured:
		return "Rebuild the wall before restoring this tower."
	if (
		tower.in_wall
		and state != null
		and CampaignWallTower._reserved(state, siege.fortress, tower.section)
	):
		return "Move the defenders off this wall section first."
	return ""


static func mend_paid_ring(state: CampaignState, siege: SiegeBattle, tower: SiegeTower) -> String:
	var reason := RingTurrets.repair_blocker(siege, tower)
	if not reason.is_empty():
		return reason
	var cost := field_wall_price(state)
	if state.gold < cost:
		return "This work costs %d gold." % cost
	state.pay("fort", cost)
	RingTurrets.mend(siege, tower, CampaignFort.repair_amount(state))
	return ""


static func mechanism_only(state: CampaignState, siege: SiegeBattle, wall: SiegeSegment) -> bool:
	return (
		wall.gate
		and wall.hp > 0
		and not wall.dismantled
		and not wall.captured
		and wall.index == siege.fortress.gate_index
		and state.gate_broken
		and state.event_rules != null
		and not siege.needs_repair(wall)
	)


static func section_price(state: CampaignState, siege: SiegeBattle, wall: SiegeSegment) -> int:
	if mechanism_only(state, siege, wall):
		return state.event_rules.gate_repair_cost
	if not wall.gate and wall.hp >= wall.max_hp:
		return price(state)
	return Doctrine.discount(
		state, "repair_percent", CampaignFort.repair_price(state.economy, wall)
	)


## A shared transaction: touching the wall and debiting the ledger are both conditional.
static func mend_paid_section(
	state: CampaignState, siege: SiegeBattle, wall: SiegeSegment
) -> String:
	if mechanism_only(state, siege, wall):
		return CampaignEvents.repair_gate(state)
	if not siege.needs_repair(wall):
		return "This section is already repaired."
	if wall.gate:
		var refusal := CampaignSmithy.gate_refusal(state)
		if not refusal.is_empty():
			return refusal
	var cost := section_price(state, siege, wall)
	if state.gold < cost:
		return "This work costs %d gold." % cost
	state.pay("fort", cost)
	mend_section(state, siege, wall)
	return ""


## Repairs all legal wall jobs in the same round-robin order as individual orders,
## but restores/saves the fortress only once. Skip gated jobs without hiding actual spend.
static func all_walls(state: CampaignState, db: GameDB) -> String:
	if not state.can_manage():
		return "Fortification work is available in the morning and at night."
	var saved := CampaignBuildings.ready_fort(state, db)
	var siege := SiegeBattle.new(db.siege, CampaignFort.field_for(db, saved))
	CampaignFort.restore(siege, saved)
	var count := CampaignPerimeter.count_sections(siege.fortress)
	var field_cost := field_wall_price(state)
	var before := state.gold
	var progress := true
	var skipped_gate := false
	while progress:
		progress = false
		for index in count:
			var wall := siege.fortress.segment(index)
			var result := mend_paid_section(state, siege, wall)
			progress = progress or result.is_empty()
			skipped_gate = skipped_gate or result == CampaignSmithy.GATE_LOCK
		for wall in siege.works.walls:
			if state.gold >= field_cost and wall.hp < wall.max_hp:
				state.pay("fort", field_cost)
				wall.hp = mini(wall.max_hp, wall.hp + CampaignFort.repair_amount(state))
				progress = true
		if siege.ring_turrets != null:
			for turret in siege.ring_turrets.towers:
				progress = mend_paid_ring(state, siege, turret).is_empty() or progress
	var spent := before - state.gold
	if spent > 0:
		CampaignFort.store(state, siege)
		if skipped_gate:
			return "Repairs done for %d gold. Gates still need a working smithy." % spent
		return "Repairs done for %d gold." % spent
	return CampaignSmithy.GATE_LOCK if skipped_gate else "Nothing needs repair."


static func mend_section(state: CampaignState, siege: SiegeBattle, wall: SiegeSegment) -> void:
	if wall.hp >= wall.max_hp:
		siege.repair_tower(wall, 0, 0, state.economy.tower_repair_percent)
		return
	var rebuilding := wall.hp == 0
	wall.repair(CampaignFort.repair_amount(state))
	if rebuilding and wall.hp > 0 and wall.gate:
		wall.reset_gate()
		if wall.index == siege.fortress.gate_index:
			state.gate_broken = false
