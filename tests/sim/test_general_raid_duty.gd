extends TestCase

const PHASE := CampaignState.Phase

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_a_wounded_general_fights_the_raid_before_healing_at_dawn() -> void:
	var state := StoryProfile.new().prepare(db, db.story.start)
	state.oaths |= AssaultDirector.Oath.NIGHT_RAIDS
	var row := _general_row(state)
	var id := DataConvert.to_int(row["id"])
	assert_true(CampaignBattle.begin(state, false))
	var day := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var general := _deployed(day, id).members[0]
	general.hp = 31
	general.withdrawing = true
	day.siege.winner = 0
	assert_true(CampaignBattle.settle(state, day))
	assert_eq(row["fit"], 1)
	assert_true(CampaignBattle.raid_due(state))

	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	assert_true(loaded != null, "a damaged General survives saving before the raid")
	if loaded == null:
		return
	assert_true(CampaignBattle.begin(loaded, true))
	var replay := CampaignBattle.scenario(loaded, db)
	var raid := BattleSetup.from_replay(db, Replay.from_json(replay.to_json()))
	var target := _deployed(raid, id)
	assert_eq(target.members.size(), 1)
	assert_eq(target.members[0].hp, 31, "never heal at the beginning of a night raid")
	raid.morale.assess(raid, target)
	assert_false(target.members[0].withdrawing, "the General does not auto-withdraw")
	var order := MoveCommand.create(
		1, PackedInt32Array([target.id]), target.anchor + Vector2(24, 0)
	)
	assert_true(raid.queue_command(order), "the player still commands the General")
	raid.step()
	assert_eq(target.order, SimSquad.Order.MOVE)

	target.members[0].hp = 17
	raid.siege.winner = 0
	assert_true(CampaignBattle.settle(loaded, raid))
	assert_eq(_general_row(loaded)[CampaignCasualties.RAID_HP], 17)
	assert_true(loaded.advance())
	assert_false(_general_row(loaded).has(CampaignCasualties.RAID_HP))
	assert_true(CampaignBattle.begin(loaded, false))
	var next := BattleSetup.from_replay(db, CampaignBattle.scenario(loaded, db))
	var rested := _deployed(next, id).members[0]
	assert_eq(rested.hp, rested.max_hp)


func test_loading_an_old_night_checkpoint_does_not_leave_the_general_asleep() -> void:
	var state := StoryProfile.new().prepare(db, db.story.start)
	state.oaths |= AssaultDirector.Oath.NIGHT_RAIDS
	var row := _general_row(state)
	var id := DataConvert.to_int(row["id"])
	row["fit"] = 0
	row["wounded"] = [state.day + 1]
	state.phase = PHASE.NIGHT
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	assert_true(loaded != null)
	if loaded == null:
		return
	assert_true(CampaignBattle.begin(loaded, true))
	var recording := CampaignBattle.scenario(loaded, db)
	var night := BattleSetup.from_replay(db, recording)
	var general := _deployed(night, id).members[0]
	assert_eq(general.hp, general.max_hp / 2, "legacy saves have no exact health value")
	assert_eq(DataConvert.to_int(_general_row(loaded)["fit"]), 0, "scenario keeps checkpoint")

	var old_config: Dictionary = recording.setup["campaign"]
	old_config.erase(CampaignCasualties.RAID_DUTY)
	old_config["roster"] = loaded.roster.duplicate(true)
	var historical := BattleSetup.from_replay(db, Replay.from_json(recording.to_json()))
	assert_false(historical.supplies.deployment.has(id), "old replay rosters stay immutable")


func test_a_general_killed_during_the_raid_still_loses_the_siege() -> void:
	var state := CampaignState.start(db, 627, 1, AssaultDirector.Oath.NIGHT_RAIDS)
	state.phase = PHASE.NIGHT
	assert_true(CampaignBattle.begin(state, true))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	world.player_captain_fell = true
	world.siege.winner = 1
	assert_true(CampaignBattle.settle(state, world))
	assert_eq(state.phase, PHASE.DEFEAT)
	assert_false(CampaignBattle.begin(state, true))


func _general_row(state: CampaignState) -> Dictionary:
	for row in state.roster:
		if row["kind"] == "captain":
			return row
	state.reinforce(db.get_unit(&"captain"))
	return state.roster.back()


func _deployed(world: SimWorld, roster_id: int) -> SimSquad:
	var squad_id: int = world.supplies.deployment.get(roster_id, -1)
	assert_true(squad_id >= 0, "the General is deployed on this field")
	return world.get_squad(squad_id)
