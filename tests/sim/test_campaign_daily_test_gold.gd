extends TestCase

var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func test_normal_reset_and_campaign_gold_are_unchanged() -> void:
	var menu := CommanderMenu.new()
	tree.root.add_child(menu)
	var flow := CampaignFlow.new()
	flow.reset(_db, 71, menu)
	menu.free()
	assert_eq(flow.state.gold, _db.rules.economy.start_gold)
	assert_eq(flow.state.ledger.test_daily_amount(1), -1)
	assert_true(flow.state.verified)
	assert_eq(flow.checkpoint_path(), CampaignFile.PATH)


func test_test_dawn_is_signed_idempotent_and_next_dawn_pays() -> void:
	var menu := CommanderMenu.new()
	tree.root.add_child(menu)
	var flow := CampaignFlow.new()
	flow.test_daily_gold = true
	flow.reset(_db, 71, menu)
	assert_eq(flow.state.ledger.test_daily_amount(1), 5000)
	assert_eq(flow.state.gold, _db.rules.economy.start_gold + 5000)
	assert_false(flow.state.verified)
	var text := CampaignCodec.encode(flow.state)
	var resumed := CampaignCodec.decode(text, _db)
	assert_true(resumed != null)
	if resumed == null:
		menu.free()
		return
	flow.fund_test_dawn(resumed)
	assert_eq(CampaignCodec.encode(resumed), text)
	flow.state = resumed
	# Exercise the real dusk-to-morning transition, not a second credit in the same state.
	resumed.phase = CampaignState.Phase.NIGHT
	flow.fund_test_dawn(resumed)
	assert_eq(resumed.ledger.test_daily_amount(2), -1)
	assert_true(flow._advance(menu))
	menu.free()
	assert_eq(resumed.day, 2)
	assert_eq(resumed.ledger.test_daily_amount(2), 5000)
	assert_empty(resumed.audit())
	assert_true(CampaignFile.load_checkpoint(_db, flow.checkpoint_path()) != null)


func test_capped_zero_credit_still_consumes_the_dawn() -> void:
	var state := CampaignState.start(_db, 72, 1, 0)
	state.earn("assault", state.gold_limit())
	assert_eq(CampaignLedger.grant_test_dawn(state), 0)
	state.pay("stock", 500)
	assert_eq(CampaignLedger.grant_test_dawn(state), -1)
	assert_eq(state.ledger.test_daily_amount(1), 0)
	assert_eq(state.gold, state.gold_limit() - 500)
	assert_empty(state.audit())


func test_funded_assault_uses_the_real_test_purse_and_refunds_only_at_new_dawn() -> void:
	var profile := StoryProfile.new()
	profile.completed.append(_db.story.start)
	var state := profile.prepare(_db, "ridge_pass")
	assert_true(state != null)
	if state == null:
		return
	var normal := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	assert_eq(CampaignLedger.grant_test_dawn(state), 5000)
	var extra := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	assert_eq(extra.assault_player.gold_left(), normal.assault_player.gold_left() + 5000)
	assert_eq(extra.assault_player.enemy_budget, normal.assault_player.enemy_budget)
	state.phase = CampaignState.Phase.NIGHT
	assert_true(state.advance())
	StoryAssault.fund(state, _db)
	assert_eq(CampaignLedger.grant_test_dawn(state), 5000)
	assert_eq(state.day, 2)
	assert_eq(state.ledger.test_daily_amount(2), 5000)
	assert_eq(CampaignLedger.grant_test_dawn(state), -1)
	assert_false(state.verified)
	assert_empty(state.audit())
