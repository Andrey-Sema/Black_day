extends TestCase
## The story's mornings and nights the core used to refuse, which put the whole battle on the
## frozen GDScript simulator: Easy with an unarmed barn on the first day, a veteran scene
## reached by another route, and the Hard level after its first morning.
const Play = preload("res://tools/act1_play.gd")
const GENERATION := 81200


## Scene [param id] at [param level], [param shift] scenes further along the campaign than the
## tool's route, ready for its first morning.
func _morning(db: GameDB, id: String, level: int, shift: int) -> CampaignState:
	var state := Play.new(db)._story_from_predecessor(id).prepare(db, id)
	ChallengeLevel.choose(state, level)
	state.days_before = maxi(0, state.days_before + shift)
	StoryBot.prepare(db, state)
	return state


## Fights the phase that is due on the core alone and settles it. Empty when all went well.
func _fight(db: GameDB, state: CampaignState, raid: bool) -> String:
	if not CampaignBattle.begin(state, raid):
		return "the campaign did not begin the battle"
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(world, false)
	SiegeRefusal.clear()
	if not runner.begin_defense(state, GENERATION + state.day):
		return "refused: %s / %s" % [SiegeRefusal.text(), SiegeRefusal.native()]
	while (
		world.tick < world.siege.assault_end + 2400
		and world.get_winner() == SimWorld.NO_WINNER
		and runner.live.stopped.is_empty()
	):
		runner.start(100)
		runner.collect()
		if runner.last_tick_count <= 0:
			break
	if not runner.live.stopped.is_empty() or world.cpp_failed:
		return "stopped at %d: %s" % [world.tick, runner.live.stopped]
	if world.get_winner() not in [0, 1] or world.cpp_ticks != world.tick:
		return "no outcome on the core"
	var faults := world.validate()
	if not faults.is_empty():
		return str(faults)
	return "" if runner.live.settle(state, world) else "not settled"


func _plays(id: String, level: int, shift: int) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _morning(db, id, level, shift)
	assert_eq(_fight(db, state, false), "", "%s, level %d, route %+d" % [id, level, shift])


func test_easy_bellfoundry_with_an_unarmed_barn_on_the_first_day() -> void:
	_plays("bellfoundry", -1, 0)


func test_medium_veterans_by_a_shorter_route() -> void:
	_plays("pale_bridge", 0, -1)


func test_medium_veterans_by_a_longer_route() -> void:
	_plays("bellfoundry", 0, 3)


func test_hard_scene_written_for_veterans() -> void:
	_plays("bellfoundry", 1, 0)


## A poorer enemy loses the first day, so the night and the second morning are fought too.
func test_hard_night_and_second_morning() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var director := db.rules.director
	for level in director.challenge_budget_percent.size():
		director.challenge_budget_percent[level] = maxi(
			1, director.challenge_budget_percent[level] * 3 / 10
		)
	db.rules.events.hard_enemy_gold = db.rules.events.hard_enemy_gold * 3 / 10
	var state := _morning(db, "salt_road", 1, 0)
	assert_eq(_fight(db, state, false), "", "day one")
	var raided := false
	for day in 2:
		assert_eq(state.phase, CampaignState.Phase.NIGHT)
		if CampaignBattle.raid_due(state):
			raided = true
			assert_eq(_fight(db, state, true), "", "night %d" % state.day)
		state.ransom()
		if not state.advance():
			fail("day %d did not come" % (state.day + 1))
			return
		StoryBot.prepare(db, state)
		assert_eq(_fight(db, state, false), "", "day %d" % state.day)
	assert_true(raided, "the Hard level brings a night raid")
