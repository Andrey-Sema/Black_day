extends TestCase
## Campaign challenge levers (rules.json director.challenge_*) and the melee contact fix that
## kept breach fights from stalling until the deadline.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_challenges_grow_harder_in_order() -> void:
	var director := db.rules.director
	var levers: Array[Array] = [
		director.challenge_budget_percent,
		director.challenge_deadline_percent,
		director.challenge_extra_squads,
		director.challenge_extra_ladders,
	]
	for values: Array in levers:
		assert_eq(values.size(), 3, "story, standard and hard")
		for i in range(1, values.size()):
			assert_true(
				DataConvert.to_int(values[i]) >= DataConvert.to_int(values[i - 1]),
				"not harder: %s" % [values]
			)
	assert_true(director.challenge_budget_percent[0] < director.challenge_budget_percent[2])


func test_story_mission_battle_takes_the_challenge_levers() -> void:
	var director := db.rules.director
	var id := db.story.order[3]
	var mission := db.story.nodes[id]
	for challenge: int in [-1, 0, 1]:
		var state := _mission(id, challenge)
		var replay := CampaignBattle.scenario(state, db)
		var settings: Dictionary = replay.setup["campaign"]
		var budget := DataConvert.to_int(mission["budget"])
		var seconds := DataConvert.to_int(mission["seconds"])
		var expected_budget := (
			budget * director.by_challenge(director.challenge_budget_percent, challenge) / 100
		)
		assert_eq(DataConvert.to_int(settings["pressure"]), expected_budget)
		var world := BattleSetup.from_replay(db, replay)
		var commander := world.commander
		assert_eq(
			commander.budget,
			clampi(expected_budget, CampaignBattle.MIN_PRESSURE, director.max_pressure)
		)
		assert_eq(commander.wave_count, director.by_challenge(director.challenge_waves, challenge))
		assert_eq(
			commander.extra_squads,
			director.by_challenge(director.challenge_extra_squads, challenge)
		)
		assert_eq(
			commander.extra_ladders,
			director.by_challenge(director.challenge_extra_ladders, challenge)
		)
		var share := director.by_challenge(director.challenge_deadline_percent, challenge)
		assert_eq(world.siege.assault_end, seconds * share / 100 * SimWorld.TICK_RATE)


func test_hard_waves_spend_their_gold_on_ladders_and_extra_squads() -> void:
	var story := _first_wave(-1)
	var hard := _first_wave(1)
	assert_true(hard.siege.machines.size() > story.siege.machines.size(), "extra ladders")
	assert_true(_attacking_squads(hard) > _attacking_squads(story), "extra squads")
	var ladders := hard.siege.machines.filter(
		func(machine: SiegeMachine) -> bool: return machine.profile.id == &"ladder"
	)
	assert_true(ladders.size() >= db.rules.director.challenge_extra_ladders[2])


func test_old_story_replays_keep_two_waves_and_no_extras() -> void:
	var replay := CampaignBattle.scenario(_mission(db.story.order[3], 1), db)
	var settings: Dictionary = replay.setup["campaign"]
	for key: String in ["waves", "extra_squads", "extra_ladders"]:
		settings.erase(key)
	var world := BattleSetup.from_replay(db, replay)
	assert_eq(world.commander.wave_count, CampaignBattle.STORY_WAVES)
	assert_eq(world.commander.extra_squads, 0)
	assert_eq(world.commander.extra_ladders, 0)


func test_melee_squads_close_on_soldiers_not_on_the_enemy_anchor() -> void:
	var world := SimWorld.new(db, 5, BattleSetup.FIELD)
	var attacker := world.spawn_squad(&"swordsman", 1, Vector2(1200, 300), Vector2.LEFT)
	var target := world.spawn_squad(&"swordsman", 0, Vector2(900, 300), Vector2.RIGHT)
	for member in target.members:
		member.pos = Vector2(820, 300 + member.slot_index * 20)
	var point := SquadAI.contact_point(attacker, target)
	assert_true(point.x < 830.0, "infantry goes for the nearest soldier, got %s" % point)
	var riders := world.spawn_squad(&"gendarme", 1, Vector2(1200, 420), Vector2.LEFT)
	assert_eq(SquadAI.contact_point(riders, target), target.anchor, "cavalry rides at the line")
	target.wall_section = 1
	assert_eq(SquadAI.contact_point(attacker, target), target.anchor, "wall targets keep anchor")


func _mission(id: String, challenge: int) -> CampaignState:
	var row := db.story.nodes[id]
	var state := CampaignState.start(
		db,
		DataConvert.to_int(row["seed"]),
		DataConvert.to_int(row["difficulty"]),
		DataConvert.to_int(row["oaths"])
	)
	state.story_id = id
	state.duration = DataConvert.to_int(row["days"])
	state.challenge = challenge
	assert_true(CampaignBattle.begin(state, false))
	return state


func _first_wave(challenge: int) -> SimWorld:
	var world := BattleSetup.from_replay(
		db, CampaignBattle.scenario(_mission(db.story.order[3], challenge), db)
	)
	while world.commander.waves == 0:
		world.step()
	return world


func _attacking_squads(world: SimWorld) -> int:
	return world.squads.filter(func(squad: SimSquad) -> bool: return squad.team == 1).size()
