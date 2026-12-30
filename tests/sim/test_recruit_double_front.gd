extends TestCase
## A recruit's unarmed barn and Double Front oath must share the t0 snapshot
## contract. This is a synthetic Salt Road morning, not an imported player save.
const Checked = preload("res://src/core/siege_checked_state.gd")
const Director = preload("res://src/sim/siege/siege_session_director.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const GEN := 74123


func test_recruit_barn_oaths_open_on_cpp_and_repeat() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	for oath in range(4):
		_case(oath, false)


func test_hard_story_barn_keeps_the_ordered_ruse_contract() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	_case(0, true)


func _case(oath: int, hard: bool) -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	db.rules.events.barn_chance = 10000
	db.rules.events.barn_bandit_chance = 0
	db.rules.events.barn_gold_min = 120
	db.rules.events.barn_gold_max = 120
	var profile := StoryProfile.new()
	profile.completed.append("raven_keep")
	var state := profile.prepare(db, "salt_road")
	if state == null:
		fail("Salt Road must open")
		return
	ChallengeLevel.choose(state, int(hard))
	state.oaths = oath
	assert_eq(state.build(db, "market"), "")
	if not CampaignBattle.begin(state, false):
		fail("Salt Road must enter combat")
		return
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	assert_eq(world.siege.incidents.barn_gold, 120)
	assert_false(world.siege.incidents.barn_bandits)
	if not hard:
		assert_eq(world.commander.oaths, oath)
		assert_true(Director.typed_barn_officer(world))
	var gen := GEN + oath * 2 + 10 * int(hard)
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, gen):
		fail("oath %d, hard=%s: %s" % [oath, hard, SiegeRefusal.text()])
		return
	assert_eq(runner.live.owner.snapshot(), Checked.new().capture(world, gen))
	runner.start(60)
	runner.collect()
	assert_eq(world.cpp_ticks, 60)
	assert_eq(world.tick, 60)
	assert_false(world.cpp_failed)
	assert_eq(runner.live.stopped, "")
	assert_empty(world.validate())
	assert_eq(Verify.verify(state, replay, world, gen + 1), "")
