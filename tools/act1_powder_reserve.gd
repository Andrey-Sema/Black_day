extends RefCounted
## A funded rehearsal may top up an operational magazine before an owed night raid.
## Only existing treasury money buys ordinary shipments; this never changes the game rules.

const Assist = preload("res://tools/act1_bot_assist.gd")
const MAX_LOTS: int = 16  # Bound the preparation attempt even with unusually small shipments.


static func prepare(db: GameDB, state: CampaignState, opted_in: bool) -> int:
	if not opted_in or not _eligible(db, state):
		return 0
	var price := state.stock_price("powder")
	var shipment := state.powder_shipment()
	if price <= 0 or shipment <= 0:
		return 0
	var lots := (state.powder_cap() - state.powder + shipment - 1) / shipment
	var bill := lots * price
	var reserve := TownLife.food_cost(state) + state.building_price("market")
	if lots < 1 or lots > MAX_LOTS or state.gold < bill + reserve:
		return 0

	var before := CampaignCodec.encode(state)
	var original := CampaignCodec.decode(before, db)
	var trial := CampaignCodec.decode(before, db)
	if (
		original == null
		or not Assist._admitted(db, original)
		or trial == null
		or not _stock(trial, lots)
		or not trial.audit().is_empty()
		or not Assist._admitted(db, trial, true)
	):
		return 0
	# The unchanged real morning has exactly the quote, funds and stock the clone had.
	return bill if _stock(state, lots) else 0


static func _eligible(db: GameDB, state: CampaignState) -> bool:
	# Narrow to a confirmed shortage before the pair of battles: ammunition was spent
	# faster than it was restored, and this morning's sabotaged market halves shipments.
	if (
		state.phase != CampaignState.Phase.MORNING
		or state.story_assault
		or state.day <= 1
		or not CampaignBattle.raid_due(state)
		or state.ledger.test_daily_amount(state.day) < 0
		or not state.audit().is_empty()
		or not state.hungry
		or state.building_count("market") == 0
		or state.working("market")
		or state.building_count("warehouse") != 1
		or not state.working("warehouse")
		or DataConvert.to_int(state.fort.get("warehouse")) <= 0
		or state.powder >= state.powder_cap()
		or state.powder_assault_sample.x <= state.powder
	):
		return false
	var gunners := 0
	for row: Dictionary in state.roster:
		var kind := StringName(str(row.get("kind", "")))
		if not db.units.has(kind):
			continue
		var def := db.get_unit(kind)
		if def.is_ranged() and def.has_tag(&"gunpowder"):
			gunners += DataConvert.to_int(row.get("fit"))
	return gunners * 2 > state.fit_count()


static func _stock(state: CampaignState, lots: int) -> bool:
	for ignored in lots:
		if not state.stock("powder").is_empty():
			return false
	return state.powder == state.powder_cap()
