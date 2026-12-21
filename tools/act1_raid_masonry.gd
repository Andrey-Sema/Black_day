extends RefCounted
## Optional Act I test-bot preparation for a retry from a signed, settled night.
## Only ordinary paid work: never alter the keep, open a new dawn or create treasury money.


static func prepare(db: GameDB, state: CampaignState, funded_opt_in: bool) -> PackedInt32Array:
	var repaired := PackedInt32Array()
	if (
		not funded_opt_in
		or state == null
		or state.verified
		or state.phase != CampaignState.Phase.NIGHT
		or not CampaignBattle.raid_due(state)
		or state.ledger.test_daily_amount(state.day) < 0
		or not state.audit().is_empty()
	):
		return repaired
	var siege := _fort(db, state)
	var miner: SiegeProfile = db.siege.machines.get(&"miner")
	var mend := CampaignFort.repair_amount(state)
	if miner == null or miner.damage <= 0 or mend <= 0:
		return repaired
	# Patch open masonry on the east/front curtain; the raid attacks it even with a
	# second approach. Never rebuild gates: their separate forge/crew rules still apply.
	var target := miner.damage + 1
	var steps := ceili(float(target) / float(mend))
	var rules := db.rules.act1_bot
	if steps <= 0 or steps > rules.repair_limit:
		return repaired
	for section in siege.fortress.segments:
		if (
			section.gate
			or section.hp != 0
			or section.max_hp < target
			or not siege.needs_repair(section)
		):
			continue
		var quote := CampaignTowerRepair.section_price(state, siege, section)
		if quote <= 0 or state.gold - quote * steps < rules.reserve_gold:
			continue
		if not _buy(db, state, section.index, steps, target, rules.reserve_gold):
			return repaired
		repaired.append(section.index)
	return repaired


static func _buy(
	db: GameDB, state: CampaignState, index: int, steps: int, target: int, reserve: int
) -> bool:
	for step in steps:
		var siege := _fort(db, state)
		var section := siege.fortress.segment(index)
		if section.hp >= target:
			return true
		var price := CampaignTowerRepair.section_price(state, siege, section)
		if price <= 0 or state.gold - price * (steps - step) < reserve:
			return false
		var notice := CampaignFort.change(state, db, SiegeCommand.Action.REPAIR, index, &"")
		if not notice.is_empty():
			return false
	return _fort(db, state).fortress.segment(index).hp >= target


static func _fort(db: GameDB, state: CampaignState) -> SiegeBattle:
	var saved := CampaignBuildings.ready_fort(state, db)
	var siege := CampaignFort.saved_battle(db, saved)
	CampaignFort.restore(siege, saved)
	return siege
