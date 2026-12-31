extends TestCase
## Existing homes are real, unupgradable first-level buildings, not replaceable scenery.
var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func _state(shape: int) -> CampaignState:
	var state := CampaignState.start(db, 700, 1, 0)
	state.fort["west_field"] = true
	state.fort[CampaignFort.WEST_MARCH] = true
	state.fort[CampaignFort.CASTLE] = shape
	CampaignFort.refit(state, db)
	return state


func _siege(state: CampaignState) -> SiegeBattle:
	var siege := CampaignFort.saved_battle(db, state.fort)
	CampaignFort.restore(siege, state.fort)
	return siege


func test_homes_are_physical_on_all_seven_castles_and_cannot_be_built_over() -> void:
	for shape in range(1, 8):
		var state := _state(shape)
		var before := state.gold
		var old_count := CourtTown.of(_siege(state)).homes.size()
		CourtResidences.initialize(state, db)
		var siege := _siege(state)
		var residents := 0
		for building in siege.works.buildings:
			if building.kind != CourtResidences.KIND:
				continue
			residents += 1
			assert_eq(building.hp, CampaignBuildings.capacity(db.siege, "house"))
			assert_true(siege.fortress.holds(SiegeBuilding.footprint(building.point)))
			assert_false(CampaignBuildings.blocker(siege, building.point, "market").is_empty())
			assert_false(siege.works.blocker(FieldWorks.TOWER, building.point).is_empty())
			var saved := state.fort.duplicate(true)
			assert_false(state.build(db, "market", building.point).is_empty())
			assert_eq(state.gold, before)
			assert_eq(state.fort, saved)
		assert_eq(residents, old_count, "castle %d retains every authored home" % shape)
		assert_eq(CourtResidences.count(state), residents)
		assert_false(state.can_build(CourtResidences.KIND))
		assert_eq(state.building_count("house"), 0, "no free paid housing levels")
		var snapshot := state.fort.duplicate(true)
		CourtResidences.initialize(state, db)
		assert_eq(state.fort, snapshot, "initialized only once")


func test_destroyed_house_stays_destroyed_after_save_and_reinitialization() -> void:
	var state := _state(1)
	CourtResidences.initialize(state, db)
	var siege := _siege(state)
	var before := CourtResidences.count(state)
	assert_true(before > 0)
	for building in siege.works.buildings:
		if building.kind == CourtResidences.KIND:
			building.hp = 0
			break
	CampaignBuildings.carry_damage(state, siege)
	CampaignFort.store(state, siege)
	assert_eq(CourtResidences.count(state), before - 1)
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(loaded != null)
	if loaded == null:
		return
	CourtResidences.initialize(loaded, db)
	assert_eq(CourtResidences.count(loaded), before - 1)
	assert_true(DataConvert.to_bool(loaded.fort.get(CourtResidences.SAVED)))


func test_chapel_cannot_cover_permanent_bakehouse() -> void:
	var state := _state(1)
	var siege := _siege(state)
	var bakehouse := siege.court + Vector2(204.0, 66.0 / CourtyardBuildingSpace.DEPTH)
	assert_false(CampaignBuildings.blocker(siege, bakehouse, "chapel").is_empty())
	var before := state.gold
	assert_false(state.build(db, "chapel", bakehouse).is_empty())
	assert_eq(state.gold, before)


func test_level_one_homes_have_no_paid_rank_or_upgrade_button() -> void:
	var state := _state(1)
	CourtResidences.initialize(state, db)
	assert_eq(Settlement.reserve_cap(state), state.settlement_rules.house_caps[0])
	assert_eq(Settlement.house_level(state), 0)
	assert_false(state.can_build(CourtResidences.KIND))
	assert_false(state.build(db, CourtResidences.KIND).is_empty())


func test_large_facades_are_rejected_even_when_the_foundations_fit() -> void:
	var state := _state(1)
	var siege := _siege(state)
	var point := siege.court + Vector2(-300, -290)
	siege.works.buildings.append(SiegeBuilding.new("market", point, 160))
	var next := point + Vector2(150, 0)
	assert_false(SiegeBuilding.footprint(point).intersects(SiegeBuilding.footprint(next)))
	assert_true(CourtyardBuildingSpace.obstructs(siege, "cathedral", next))
	assert_false(CampaignBuildings.blocker(siege, next, "cathedral").is_empty())


func test_native_owner_admits_existing_residences_as_physical_unnamed_sites() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var profile := StoryProfile.new()
	var state := profile.prepare(db, db.story.start)
	assert_true(state != null)
	if state == null:
		return
	assert_true(CourtResidences.count(state) > 0)
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, 92871):
		fail("native owner refused homes: %s" % SimRoute.refusal(world, true))
		return
	runner.start(20)
	runner.collect()
	assert_eq(world.cpp_ticks, 20)
	assert_empty(world.validate())
	runner.join()
