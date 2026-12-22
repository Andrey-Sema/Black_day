extends TestCase

var _db: GameDB


func before_each() -> void:
	if _db == null:
		_db = GameDB.load_default(SimWorld.TICK_RATE)


func test_catalog_and_bounded_stats_use_real_rank_two_damage() -> void:
	assert_true(_db.is_valid())
	assert_eq(_db.player_captains.entries.size(), 15)
	var rules := _db.rules.player_captains
	var chances := PackedInt32Array()
	for rank in range(1, 6):
		chances.append(PlayerCaptainRoster.chance(rules, rank))
	assert_eq(chances, PackedInt32Array([5, 10, 15, 20, 25]))
	var officer := PlayerCaptain.new()
	officer.origin_rank = 1
	officer.kind = &"garrison"
	assert_eq(officer.stats(_db), Vector2i(350, roundi(_db.get_unit(&"swordsman").damage)))
	officer.origin_rank = 5
	officer.kind = &"last_line"
	assert_eq(officer.stats(_db), Vector2i(493, 17))
	assert_true(PlayerCaptainRoster.bishop_origin(_db.get_unit(&"patriarch")))
	assert_false(PlayerCaptainRoster.bishop_origin(_db.get_unit(&"swordsman")))


func test_paid_training_and_exact_offer_survive_checkpoint_without_a_second_roll() -> void:
	var state := _offered_morning()
	assert_true(state != null)
	if state == null:
		return
	var offer := state.captains.offers[1].duplicate()
	var gold := state.gold
	var copy := CampaignCodec.decode(CampaignCodec.encode(state), _db)
	assert_true(copy != null)
	if copy == null:
		return
	assert_eq(copy.captains.offers[1], offer)
	var saved: Dictionary = DataConvert.parse_json(CampaignCodec.encode(copy)) as Dictionary
	assert_eq(DataConvert.to_int(saved["version"]), CampaignCodec.CAPTAINS_VERSION)
	var empty := CampaignState.start(_db, 11, AssaultDirector.Difficulty.RECRUIT, 0)
	var unchanged: Dictionary = DataConvert.parse_json(CampaignCodec.encode(empty)) as Dictionary
	assert_eq(DataConvert.to_int(unchanged["version"]), 12)
	assert_false(copy.captains.train(copy, _db, 1).is_empty())
	assert_eq(copy.gold, gold)
	var price: int = _db.player_captains.by_id[StringName(str(offer["kind"]))].cost
	assert_eq(copy.captains.hire(copy, _db, 1), "")
	assert_eq(copy.gold, gold - price)
	assert_true(copy.captains.for_squad(1) != null)
	assert_false(copy.captains.hire(copy, _db, 1).is_empty())
	assert_empty(copy.audit())


func test_real_war_school_roll_labels_clergy_and_retains_the_officer_pool() -> void:
	for seed_value in range(1, 120):
		var state := CampaignState.start(_db, seed_value, AssaultDirector.Difficulty.RECRUIT, 0)
		assert_eq(state.build(_db, "war_school"), "")
		var priest_id := state.next_id
		state.reinforce(_db.get_unit(&"patriarch"))
		assert_eq(state.captains.train(state, _db, priest_id), "")
		if not state.captains.offers.has(priest_id):
			continue
		var offer := state.captains.offers[priest_id]
		assert_true(DataConvert.to_bool(offer["episcopal"]))
		assert_true(_db.player_captains.by_id.has(StringName(str(offer["kind"]))))
		assert_eq(state.captains.hire(state, _db, priest_id), "")
		var restored := CampaignCodec.decode(CampaignCodec.encode(state), _db)
		assert_true(restored != null)
		if restored != null:
			assert_true(restored.captains.for_squad(priest_id).episcopal)
		return
	fail("no bishop emerged from the legal deterministic pool")


func test_wounded_officer_restores_through_full_day_and_can_edit_doctrine() -> void:
	var state := _offered_morning()
	if state == null:
		fail("expected a paid officer offer")
		return
	assert_eq(state.captains.hire(state, _db, 1), "")
	var officer := state.captains.for_squad(1)
	assert_true(officer != null)
	if officer == null:
		return
	state.captains.injure_from_receipt(officer.id, state.day, _db.rules.player_captains)
	assert_true(officer.resting(state.day))
	assert_eq(state.captains.study(state, _db, officer.id, &"command"), "")
	assert_eq(state.captains.select_doctrine(state, officer.id, &""), "")
	assert_eq(state.captains.select_doctrine(state, officer.id, &"command"), "")
	var restored := CampaignCodec.decode(CampaignCodec.encode(state), _db)
	assert_true(restored != null)
	if restored == null:
		return
	var survivor := restored.captains.for_squad(1)
	assert_eq(survivor.active_doctrine, &"command")
	restored.phase = CampaignState.Phase.NIGHT
	assert_true(restored.advance())
	assert_true(survivor.resting(restored.day))
	restored.phase = CampaignState.Phase.NIGHT
	assert_true(restored.advance())
	assert_false(survivor.resting(restored.day))
	assert_true(restored.dismiss(1))
	assert_eq(survivor.squad_id, 0)
	assert_true(restored.captains.owned.has(survivor.id))
	assert_empty(restored.audit())


func test_workshop_request_refuses_stale_screen_and_building_exposes_training() -> void:
	var state := CampaignState.start(_db, 11, AssaultDirector.Difficulty.RECRUIT, 0)
	assert_eq(state.build(_db, "war_school"), "")
	var flow := CampaignFlow.new()
	flow.state = state
	flow.db = _db
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	var popup := BuildingPopup.new()
	tree.root.add_child(popup)
	popup.open("war_school", Vector2.ZERO, Vector2(960, 720))
	popup.refresh(state, world)
	assert_true(popup._captain_panel.visible and not popup._captain_panel._train.disabled)
	popup.requested.connect(flow.receive)
	var gold := state.gold
	popup._captain_panel._train.pressed.emit()
	assert_true(flow.process(world, null))
	assert_eq(state.gold, gold - _db.rules.player_captains.training_gold)
	flow.receive("captain_train", "2")
	state.phase = CampaignState.Phase.NIGHT
	assert_false(flow.process(world, null))
	assert_false(state.captains.trained.has(2))
	assert_empty(state.audit())
	popup.free()


func _offered_morning() -> CampaignState:
	# Select a valid seed via the public campaign action, not a forged offer.
	for seed_value in range(1, 60):
		var state := CampaignState.start(_db, seed_value, AssaultDirector.Difficulty.RECRUIT, 0)
		var opening := state.gold
		if not state.build(_db, "war_school").is_empty():
			return null
		var after_build := state.gold
		if not state.captains.train(state, _db, 1).is_empty():
			return null
		if state.captains.offers.has(1):
			assert_true(after_build < opening)
			assert_eq(state.gold, after_build - _db.rules.player_captains.training_gold)
			return state
	return null
