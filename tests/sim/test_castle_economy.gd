extends TestCase
## The current economic rules must use the same price checks as the simulation's paid action.
## Older saved openings and already-recorded force rosters remain valid.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_new_opening_gold_does_not_repeat_on_checkpoint_load() -> void:
	var state := CampaignState.start(db, 541, 0, 0)
	assert_eq(state.gold, 7290)
	assert_eq(state.ledger.entries.size(), 1)
	var resumed := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(resumed != null)
	assert_eq(resumed.gold, 7290)
	assert_eq(resumed.ledger.entries.size(), 1)
	state.open_balance("start", 2515)
	var old := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(old != null)
	assert_eq(old.gold, 2515)
	assert_empty(old.audit())
	var story := StoryProfile.new().prepare(db, db.story.start)
	assert_eq(story.gold, 7290)
	var endless := BattleSetup.from_replay(db, BattleSetup.endless_replay(542, 0, 0))
	assert_eq(endless.commander.camp.gold, 2400)


func test_wall_quotes_and_debits_keep_tower_and_gate_prices_separate() -> void:
	var state := CampaignState.start(db, 543, 0, 0)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var siege := world.siege
	var wall := siege.fortress.segments[0]
	var gate := siege.fortress.segment(siege.fortress.gate_index)
	wall.damage(43)
	gate.damage(43)
	assert_eq(CampaignTowerRepair.section_price(state, siege, wall), 17)
	assert_eq(CampaignTowerRepair.field_wall_price(state), 17)
	assert_eq(CampaignTowerRepair.price(state), 24)
	assert_eq(CampaignTowerRepair.section_price(state, siege, gate), 52)
	var before := state.gold
	assert_eq(CampaignTowerRepair.mend_paid_section(state, siege, wall), "")
	assert_eq(state.gold, before - 17)
	assert_true(wall.hp == wall.max_hp)
	var index := siege.fortress.segments.size() / 2 + 2
	siege.build_tower(index, &"arrow")
	var on_wall := siege.towers_on(index)[0]
	on_wall.hp -= 40
	var attachment := siege.fortress.segment(index)
	assert_eq(CampaignTowerRepair.section_price(state, siege, attachment), 24)
	assert_eq(CampaignTowerRepair.mend_paid_section(state, siege, attachment), "")
	assert_eq(state.gold, before - 17 - 24)
	assert_empty(state.audit())


func test_exact_grade_additions_for_every_rating_and_no_gold_in_defeat() -> void:
	for losses: int in [0, 1, 4, -1]:
		var state := CampaignState.start(db, 544, 0, 0)
		assert_true(CampaignBattle.begin(state, false))
		var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
		# Prevent non-grade salvage/event earnings from obscuring the comparison.
		world.supplies.found_gold = 0
		var lost := 0
		for row in state.roster:
			if lost >= losses:
				break
			var id := DataConvert.to_int(row["id"])
			if row["kind"] == "captain" or not world.supplies.deployment.has(id):
				continue
			var squad := world.get_squad(world.supplies.deployment[id])
			for soldier in squad.members:
				soldier.state = SimUnit.State.DEAD
			lost += 1
		world.siege.winner = 1 if losses < 0 else 0
		var before := state.gold
		assert_true(CampaignBattle.settle(state, world))
		if losses < 0:
			assert_eq(state.gold, before)
		else:
			assert_eq(lost, losses)
			var gold := {0: 875, 1: 625, 4: 440}
			var rating := CampaignBattle.rating(state.economy, losses)
			var base := state.economy.assault_reward
			var reward := base * CampaignBattle.reward_percent(state.economy, rating) / 100
			assert_eq(state.gold, before + reward + gold[losses])
			assert_eq(state.last_rating, rating)
		assert_false(CampaignBattle.settle(state, world))
		assert_empty(state.audit())


func test_hero_offers_hidden_and_rejected_but_the_scripted_general_stays() -> void:
	var state := CampaignState.start(db, 545, 0, 0)
	var general := state.roster.filter(
		func(row: Dictionary) -> bool: return row["kind"] == "captain"
	)
	assert_eq(general.size(), 1)
	var gold := state.gold
	for kind: StringName in [&"captain", &"marshal", &"warden"]:
		assert_false(db.get_unit(kind).is_player_offer())
		assert_false(StoryAssault.eligible(db.get_unit(kind)))
		assert_true(StoryAssault.eligible(db.get_unit(kind), true))
		assert_false(state.hire(db, kind).is_empty())
		assert_false(CampaignBattle._raid_offers(state, db).has(String(kind)))
	assert_false(&"heroes" in UiTiles.TROOP_CLASSES)
	assert_eq(state.gold, gold)
	state.doctrine["house"] = 10
	Doctrine.grant(state, db)
	assert_true(state.roster.any(func(row: Dictionary) -> bool: return row["kind"] == "halberdier"))


func test_masonry_rank_boosts_distinct_ingame_actions_and_uses_localized_values() -> void:
	var state := CampaignState.start(db, 546, 0, 0)
	var original := CampaignFort.repair_amount(state)
	state.doctrine["castle"] = 4
	assert_eq(Doctrine.value(state, "wall_guard"), 8)
	assert_eq(Doctrine.value(state, "tower_reach"), 8)
	assert_eq(Doctrine.value(state, "tower_health"), 15)
	assert_eq(CampaignFort.repair_amount(state), original * 120 / 100)
	assert_eq(CampaignTowerRepair.field_wall_price(state), 16)
	var locale := TranslationServer.get_locale()
	TranslationServer.set_locale("ru")
	assert_true(DoctrineText.describe(db.doctrine, "castle", 0).contains("прочности стены"))
	TranslationServer.set_locale(locale)
