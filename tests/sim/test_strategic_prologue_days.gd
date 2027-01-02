# gdlint: disable=max-returns
extends TestCase
## Actual first/second native days separated by six quiet playable days.
## This fixture fixes its own clock, forces no winner and creates no units by hand.

const RUN := "p3_days_test"
const MISSION := StoryOperationPrologue.MISSION
const GEN := 20811
const Lean = preload("res://tests/sim/lean_enemy.gd")


func test_calendar_checkpoints_and_secret_ending_use_native_disposition() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var terms: Array[Dictionary] = []
	for day: int in [1, 8]:
		var row := {
			"day": day,
			"clock": 60,
			"vanguard": 0,
			"crowd": 100,
			"marches": [{"at": 55, "from": "east", "kind": "militia", "men": 8}]
		}
		if day == 8:
			row.merge({"exit_at": 2, "share": 50, "grace": 10, "residents": 1})
		terms.append(row)
	db.story.nodes[MISSION]["calendar"] = terms
	# Seed an actual old strategic profile, then re-enable the new route.
	# Its already signed union_siege must retain the original mission/days.
	var split := db.story.strategic_sieges.duplicate()
	db.story.strategic_sieges.clear()
	BattleSave.remove(StoryFlow.STRATEGIC_DIRECTORY % RUN)
	var flow := _flow(db)
	var campaign := CampaignFlow.new()
	campaign.db = db
	if not _prepare(flow, campaign, db):
		return
	db.story.strategic_sieges.assign(split)
	flow = _flow(db)
	flow.request("deploy", MISSION)
	assert_true(flow.process(campaign), "legacy active signed siege still opens")
	assert_eq(flow.profile.battle.day, 1)
	assert_true(_fight_day(flow, campaign, db, GEN))
	assert_eq(campaign.state.phase, CampaignState.Phase.NIGHT)
	for day in range(2, 9):
		# CampaignFlow's same advance operation UI uses; menu is ignored except
		# for a non-story first day, which this is not.
		assert_true(campaign._advance(null))
		assert_eq(campaign.state.day, day)
		flow.sync(campaign.state, true)
		var checkpoint := CampaignCodec.encode(campaign.state)
		flow = _flow(db)
		flow.request("deploy", MISSION)
		assert_true(flow.process(campaign))
		assert_eq(CampaignCodec.encode(campaign.state), checkpoint, "save and reopen each dawn")
		assert_eq(flow.strategic_ending(), "")
	assert_false(
		CampaignBattle.begin(campaign.state, false), "the final morning needs a cargo choice"
	)
	assert_true(
		flow.load_evacuation_cargo(campaign, 0, 0), "zero cargo is an explicit valid choice"
	)
	assert_false(flow.load_evacuation_cargo(campaign, 0, 0), "zero load is also one-shot")
	assert_true(_fight_day(flow, campaign, db, GEN + 100))
	assert_eq(campaign.state.phase, CampaignState.Phase.VICTORY)
	assert_eq(flow.strategic_ending(), "held")
	assert_true(flow.strategic_evacuation() == null, "secret ending does not open a map")
	flow = _flow(db)
	assert_eq(flow.strategic_ending(), "held")
	flow.request("deploy", db.story.start)
	assert_false(flow.process(campaign), "cannot continue to ordinary act after secret ending")
	assert_true(flow.profile.completed.is_empty())
	BattleSave.remove(StoryFlow.STRATEGIC_DIRECTORY % RUN)


func _flow(db: GameDB) -> StoryFlow:
	var flow := StoryFlow.new()
	flow.bind(db)
	assert_true(flow.enable_strategic_prologue(RUN), flow.notice)
	return flow


func _prepare(flow: StoryFlow, campaign: CampaignFlow, db: GameDB) -> bool:
	while flow.profile.prologue_scene(db.story) != MISSION:
		var mission := flow.profile.prologue_scene(db.story)
		if mission.is_empty():
			return false
		flow.request("decline", mission)
		flow.process(campaign)
		if mission not in flow.profile.prologue_done:
			return false
	flow.request("deploy", MISSION)
	return flow.process(campaign)


func _fight_day(flow: StoryFlow, campaign: CampaignFlow, db: GameDB, generation: int) -> bool:
	if not campaign._advance(null):
		return false
	var active := campaign.state
	var replay := CampaignBattle.scenario(active, db)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(active, generation):
		fail(SimRoute.refusal(world, true))
		return false
	runner.start(20)
	runner.collect()
	var path := StoryFlow.strategic_battle_path(RUN)
	assert_eq(
		BattleSave.write(world, replay, 0, CampaignCodec.encode(active), campaign.retry, path, RUN),
		OK
	)
	var save := BattleSave.read(path)
	if save == null:
		return false
	var loaded := CampaignCodec.decode(save.campaign, db, true)
	if loaded == null:
		return false
	var resumed := SimRunner.new(BattleSetup.from_replay(db, save.replay), false)
	if not resumed.begin_defense(loaded, generation + 1):
		fail(SimRoute.refusal(resumed.world, true))
		return false
	if not resumed.live.restore(
		resumed.world, save.tick, BattleWitness.taken_orders(save.replay), save.checksum
	):
		return false
	flow.adopt(campaign, loaded, save.retry)
	BattleSave.remove(path)
	for i in 100:
		if resumed.live.winner != SimWorld.NO_WINNER or not resumed.live.stopped.is_empty():
			break
		resumed.start(20)
		resumed.collect()
	assert_eq(resumed.live.stopped, "")
	if not campaign.process(resumed.world, null, resumed.live):
		return false
	flow.sync(campaign.state, true)
	return true
