extends TestCase
## The three workshop changes share a checkpoint and roster. This goes through actual purchase,
## dawn and battle setup APIs rather than putting finished upgrades straight into the save.


func test_workshop_choices_share_one_signed_preparation_and_replay() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 117, 0, 0)
	state.open_balance("carry", 5000)
	for building: String in [
		"house", "market", "smithy", "armory", "barracks", "school", "tiltyard"
	]:
		assert_eq(state.build(db, building), "", building)
	assert_eq(CampaignSmithy.crew(state, 1), "")
	assert_eq(CampaignSmithy.crew(state, 1), "")
	assert_eq(state.kits, 0, "the armory has no input metal yet")
	var opening_gold := state.gold
	assert_eq(state.stock("metal"), "")
	assert_eq(state.gold, opening_gold - 51)
	assert_eq(state.metal, 3)
	var wall := SiegeFortress.new(db.siege, CampaignFort.field_for(db, state.fort))
	var center := wall.segments.size() / 2 - wall.lane_stride
	assert_eq(CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, center, &"arrow"), "")
	assert_eq(state.metal, 2)
	for stage in range(1, 5):
		assert_eq(BowSchool.upgrade(state, stage), "")
	var swords := _find_swords(state)
	assert_true(swords > 0)
	assert_eq(Tiltyard.promote(state, db, swords, &"rondashier"), "")
	assert_eq(Tiltyard.used(state), 1)
	var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(copy != null)
	if copy == null:
		return
	assert_eq(CampaignCodec.encode(copy), CampaignCodec.encode(state))
	assert_eq(copy.smithy_crew, 2)
	assert_eq(copy.metal, 2)
	assert_eq(BowSchool.active_stage(copy), 4)
	assert_eq(Tiltyard.used(copy), 1)
	assert_empty(copy.audit())
	copy.phase = CampaignState.Phase.NIGHT
	assert_true(copy.advance())
	assert_eq(copy.day, 2)
	assert_eq(copy.kits, 3)
	assert_eq(copy.metal, 7, "two stored plus eight produced minus three kits")
	assert_eq(Tiltyard.used(copy), 0)
	assert_empty(copy.audit())

	assert_true(CampaignBattle.begin(copy, false))
	var replay := CampaignBattle.scenario(copy, db)
	var live := BattleSetup.from_replay(db, replay)
	var repeat := BattleSetup.from_replay(db, replay)
	for tick in 160:
		live.step()
		repeat.step()
	assert_eq(live.checksum(), repeat.checksum())
	assert_empty(live.validate())
	assert_true(live.get_squad(live.supplies.deployment[swords]).def.id == &"rondashier")


func _find_swords(state: CampaignState) -> int:
	for row in state.roster:
		if str(row["kind"]) == "swordsman":
			return DataConvert.to_int(row["id"])
	return -1
