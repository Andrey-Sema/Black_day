extends TestCase
## The veteran defenses accept the scripted morning on their authored campaign routes,
## publish a valid world through the live C++ owner, and settle its terminal receipt.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Play = preload("res://tools/act1_play.gd")
const GEN := 62432


func _first_morning(id: String, expected_winner: int, tactics: int = 0) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.load_db()
	var story := Play.new(db)._story_from_predecessor(id)
	var state := story.prepare(db, id)
	state.enemy_tactics = tactics
	StoryBot.prepare(db, state)
	if not CampaignBattle.begin(state, false):
		fail("%s: the campaign refused to begin" % id)
		return
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_eq(world.commander.difficulty, AssaultDirector.Difficulty.VETERAN)
	assert_eq(world.commander.enemy_tactics, tactics)
	assert_true(SiegeSession.Defense.Town.first(world))
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, GEN):
		fail("%s: the native owner refused the prepared morning" % id)
		return
	var limit := world.siege.assault_end + Play.SLACK_TICKS
	while world.get_winner() == SimWorld.NO_WINNER and world.tick < limit:
		runner.start(Play.BATCH_TICKS)
		runner.collect()
		if runner.last_tick_count == 0 or not runner.live.stopped.is_empty():
			fail("%s: the native owner stopped at t%d (%s)" % [id, world.tick, runner.live.stopped])
			return
	assert_eq(world.get_winner(), expected_winner, "%s: battle outcome" % id)
	assert_eq(world.cpp_ticks, world.tick)
	var problems := world.validate()
	assert_true(problems.is_empty(), "\n".join(problems))
	var trial := runner.live.transaction
	assert_true(trial.settle(state, GEN), "%s: the native receipt did not settle" % id)


func test_pale_bridge_prepared_first_morning() -> void:
	_first_morning("pale_bridge", 1)


func test_bellfoundry_prepared_first_morning() -> void:
	_first_morning("bellfoundry", 0)


func test_bellfoundry_relentless_first_morning() -> void:
	_first_morning("bellfoundry", 1, 2)
