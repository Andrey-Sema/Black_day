extends TestCase
## Campaign challenge levers (rules.json director.challenge_*) and the melee contact fix that
## kept breach fights from stalling until the deadline.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	# These levers are the scene's climax: no build-up over the days (test_long_scenes).
	db.rules.director.scene_first_day_percent = 100
	db.rules.director.scene_last_day_percent = 100
	db.rules.director.siege_seconds = 0  # the levels' own terms (test_siege_clock has the common one)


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
		var seconds := DataConvert.to_int(mission["seconds"])
		var standard := director.story_first_day_gold[db.story.stages[id]]
		var share := director.by_challenge(director.challenge_budget_percent, challenge)
		var expected_budget := standard * share / 100
		assert_eq(DataConvert.to_int(settings["story_budget"]), expected_budget)
		var world := BattleSetup.from_replay(db, replay)
		var commander := world.commander
		assert_eq(commander.budget, expected_budget)
		assert_eq(commander.wave_count, director.by_challenge(director.challenge_waves, challenge))
		assert_eq(
			commander.extra_squads,
			director.by_challenge(director.challenge_extra_squads, challenge)
		)
		assert_eq(
			commander.extra_ladders,
			director.by_challenge(director.challenge_extra_ladders, challenge)
		)
		var time_share := director.by_challenge(director.challenge_deadline_percent, challenge)
		var deadline := seconds * time_share / 100 * SimWorld.TICK_RATE
		assert_eq(
			world.siege.assault_end,
			SideStats.slow_clock(world, deadline + director.approach_ticks),
			"march included, stretched by the enemy's slower march"
		)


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
	for key: String in [
		"waves", "extra_squads", "extra_ladders", "story_budget", "story_budget_limit"
	]:
		settings.erase(key)
	settings["pressure"] = 5000
	var world := BattleSetup.from_replay(db, replay)
	assert_eq(world.commander.wave_count, CampaignBattle.STORY_WAVES)
	assert_eq(world.commander.budget, 5000 + 900 + 3200 + 2040)
	assert_eq(world.commander.budget_ceiling, -1)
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


## The opening no longer applies a second budget discount, but keeps its squad ceiling.
func test_opening_is_harder_but_still_easier_than_the_second_scene() -> void:
	var director := db.rules.director
	for challenge: int in [-1, 0, 1]:
		var world := BattleSetup.from_replay(
			db, CampaignBattle.scenario(_mission(db.story.start, challenge), db)
		)
		var next := BattleSetup.from_replay(
			db, CampaignBattle.scenario(_mission("salt_road", challenge), db)
		)
		assert_true(world.commander.budget < next.commander.budget)
		assert_true(world.commander.extra_squads <= director.opening_extra_squads)
		if challenge == 0:
			assert_eq(world.commander.budget, 9350 * 96 / 100)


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


func test_reinforcement_skips_kinds_the_gold_no_longer_covers() -> void:
	var world := _first_wave(1)
	var commander := world.commander
	var before := _attacking_squads(world)
	commander.extra_squads = 1
	commander.spent = 0
	var kinds: Array[StringName] = [&"dragon", &"militia"]
	commander._reinforce(world, kinds, 2, db.get_unit(&"militia").cost_gold + 10, 450.0)
	assert_eq(_attacking_squads(world), before + 1, "the cheaper kind is hired")
	assert_eq(world.squads.back().def.id, &"militia")


func test_many_reinforcements_stay_on_the_field_without_stacking() -> void:
	var world := _first_wave(1)
	var commander := world.commander
	commander.extra_squads = CampaignBattle.MAX_EXTRA_SQUADS
	commander.spent = 0
	var first := world.squads.size()
	var kinds: Array[StringName] = [&"militia"]
	commander._reinforce(world, kinds, 2, 1000000, 450.0)
	var anchors: Dictionary[Vector2, bool] = {}
	for index in range(first, world.squads.size()):
		var anchor := world.squads[index].anchor
		assert_true(world.bounds.has_point(anchor), "inside the field: %s" % anchor)
		assert_true(
			anchor.x <= world.bounds.end.x - AssaultDirector.REINFORCE_MARGIN + 0.5,
			"keeps the edge margin: %s" % anchor
		)
		assert_false(anchors.has(anchor), "two squads on one spot: %s" % anchor)
		anchors[anchor] = true
	assert_eq(world.squads.size() - first, CampaignBattle.MAX_EXTRA_SQUADS)


func test_replays_carry_the_build_that_recorded_them() -> void:
	var replay := Replay.new()
	replay.build = "0.12.3"
	var copy := Replay.from_dict(replay.to_dict())
	assert_eq(copy.build, "0.12.3")
	var old := replay.to_dict()
	old.erase("build")
	assert_eq(Replay.from_dict(old).build, "", "older replays have no build")
	var project := ConfigFile.new()
	assert_eq(project.load("res://project.godot"), OK)
	var release := str(project.get_value("application", "config/version", ""))
	assert_false(release.is_empty(), "the project declares a build version")
	assert_eq(BugReport.build_version(), release)


func test_enemy_tactics_survive_story_checkpoint_and_replay_without_bonus() -> void:
	var baseline := -1
	for level in 3:
		var state := StoryProfile.new().prepare(db, db.story.start)
		state.enemy_tactics = level
		var saved := CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
		assert_true(saved != null)
		if saved == null:
			return
		assert_eq(saved.enemy_tactics, level)
		assert_true(CampaignBattle.begin(saved, false))
		var replay := CampaignBattle.scenario(saved, db)
		var world := BattleSetup.from_replay(db, replay)
		assert_eq(world.commander.enemy_tactics, level)
		if level == 0:
			baseline = world.commander.budget
		assert_eq(world.commander.budget, baseline)
