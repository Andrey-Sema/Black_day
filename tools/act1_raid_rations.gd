extends RefCounted
## Optional funded rehearsal policy: pay for an unserved night meal rather than hide the
## hunger penalty. This is not a player action or an alternate battle owner.


static func prepare(db: GameDB, state: CampaignState, opted_in: bool) -> bool:
	if not opted_in or not _eligible(state):
		return false
	var price := _quote(state)
	if price.x < 0:
		return false
	var before := CampaignCodec.encode(state)
	var copy := CampaignCodec.decode(before, db, false, true)
	if copy == null or not _pay(db, copy, price) or not _admitted(db, copy):
		return false
	# The same upkeep transaction is deterministic on the unchanged real night. The
	# forecast paid on a separate signed campaign and neither consumes the real cash
	# nor begins the player's battle.
	return _pay(db, state, price)


static func _eligible(state: CampaignState) -> bool:
	if (
		state.phase != CampaignState.Phase.NIGHT
		or not state.can_manage()
		or not CampaignBattle.raid_due(state)
		or not state.hungry
		or state.ledger.test_daily_amount(state.day) < 0
		or not state.audit().is_empty()
	):
		return false
	for row: Dictionary in state.ledger.entries:
		if row["day"] == state.day and row["reason"] == "food":
			return false
	return true


## The market needs no smithy crew. A standing but sabotaged market is not rebuilt,
## upgraded, or opened early. Reserve the full bill before committing any construction.
static func _quote(state: CampaignState) -> Vector2i:
	var meal := TownLife.food_cost(state)
	var market := 0
	if not state.working("market"):
		if state.building_count("market") != 0 or not state.can_build("market"):
			return Vector2i(-1, -1)
		market = state.building_price("market")
		if market <= 0:
			return Vector2i(-1, -1)
	if meal <= 0 or state.gold < market + meal:
		return Vector2i(-1, -1)
	return Vector2i(market, meal)


static func _pay(db: GameDB, state: CampaignState, price: Vector2i) -> bool:
	if _quote(state) != price:
		return false
	if price.x > 0 and not state.build(db, "market").is_empty():
		return false
	var paid := TownLife.feed(state)
	return paid == price.y and not state.hungry


static func _admitted(db: GameDB, state: CampaignState) -> bool:
	if not CampaignBattle.begin(state, true):
		return false
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	if world.supplies.hungry:
		return false
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, 1):
		return false
	runner.start(1)
	runner.collect()
	return (
		world.tick == 1
		and world.cpp_ticks == 1
		and runner.live.stopped.is_empty()
		and world.validate().is_empty()
	)
