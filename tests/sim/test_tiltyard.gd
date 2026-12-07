extends TestCase

var db: GameDB
var state: CampaignState


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	state = CampaignState.start(db, 13, 1, 0)
	assert_eq(state.build(db, Settlement.TILTYARD), "")


func test_only_two_fit_squads_auto_train_and_morale_does_not_change() -> void:
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var trained := 0
	var rules := db.rules.settlement
	for row in state.roster:
		var squad := world.get_squad(world.supplies.deployment[DataConvert.to_int(row["id"])])
		if squad.drill == null or not squad.drill.fearless:
			continue
		trained += 1
		assert_true(Settlement.suits(squad.def, Settlement.TILTYARD))
		assert_eq(squad.drill.damage_percent, 15)
		assert_eq(squad.drill.guard_percent, 8 + SideStats.PLAYER_DEFENSE)
		assert_eq(squad.drill.resolve, squad.def.morale * rules.tiltyard_morale_percent / 100)
	assert_eq(trained, 2)
	assert_empty(world.validate())
	var restored := BattleSetup.from_replay(db, replay)
	assert_eq(restored.checksum(), world.checksum())
	state.idle_buildings[Settlement.TILTYARD] = state.day
	world = BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	for squad in world.squads:
		assert_false(squad.drill != null and squad.drill.fearless)


func test_promotions_require_next_rank_same_branch_and_existing_unlock() -> void:
	var squad := _row(&"swordsman")
	var id := DataConvert.to_int(squad["id"])
	var before := state.gold
	assert_eq(Tiltyard.promote(state, db, id, &"rondashier"), "Tier 3 squads need barracks.")
	assert_false(Tiltyard.promote(state, db, id, &"pikeman").is_empty())
	assert_false(Tiltyard.promote(state, db, id, &"greatsword").is_empty())
	assert_false(Tiltyard.promote(state, db, id, &"landsknecht").is_empty())
	assert_eq(before, state.gold)
	assert_eq(state.build(db, "barracks"), "")
	assert_eq(state.build(db, "war_school"), "")
	squad["fit"] = 5
	squad["wounded"] = [state.day + 1]
	var after_build := state.gold
	assert_eq(Tiltyard.promote(state, db, id, &"rondashier"), "")
	assert_eq(state.gold, after_build - 100)
	assert_eq(squad["fit"], 5)
	assert_eq(squad["wounded"], [state.day + 1])
	assert_eq(squad["id"], id)
	assert_eq(
		Tiltyard.promote(state, db, id, &"greatsword"), "This squad was already promoted today."
	)
	assert_empty(state.audit())


func test_daily_limit_survives_checkpoint_and_dismissal_then_resets_at_dawn() -> void:
	assert_eq(state.build(db, "barracks"), "")
	var first := _row(&"swordsman")
	var second := _row(&"swordsman", 1)
	state.reinforce(db.get_unit(&"militia"))
	var third := _row(&"militia")
	var first_id := DataConvert.to_int(first["id"])
	var second_id := DataConvert.to_int(second["id"])
	var third_id := DataConvert.to_int(third["id"])
	assert_eq(Tiltyard.promote(state, db, first_id, &"rondashier"), "")
	assert_eq(Tiltyard.promote(state, db, second_id, &"rondashier"), "")
	assert_true(state.dismiss(first_id))
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(loaded != null)
	assert_eq(Tiltyard.used(loaded), 2)
	assert_eq(Tiltyard.promote(loaded, db, third_id, &"swordsman"), "No promotions left today.")
	loaded.phase = CampaignState.Phase.NIGHT
	assert_true(loaded.advance())
	assert_eq(Tiltyard.used(loaded), 0)
	assert_eq(Tiltyard.promote(loaded, db, third_id, &"swordsman"), "")
	assert_empty(loaded.audit())


func test_cavalry_can_follow_its_own_ranged_intermediate_ranks() -> void:
	state.reinforce(db.get_unit(&"scout_rider"))
	var rider := _row(&"scout_rider")
	var id := DataConvert.to_int(rider["id"])
	assert_eq(Tiltyard.options(db, db.get_unit(&"scout_rider")), [&"dragoon"])
	assert_eq(Tiltyard.promote(state, db, id, &"dragoon"), "")
	assert_eq(rider["kind"], "dragoon")
	assert_eq(Tiltyard.options(db, db.get_unit(&"dragoon")), [&"reiter"])


func _row(kind: StringName, offset: int = 0) -> Dictionary:
	for row in state.roster:
		if StringName(str(row["kind"])) != kind:
			continue
		if offset == 0:
			return row
		offset -= 1
	return {}
