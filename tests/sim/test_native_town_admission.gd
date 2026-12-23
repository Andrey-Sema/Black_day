extends TestCase
## Whatever the player builds and hires in Act 1, the battle runs on the C++ core. A test
## campaign with two tenements was refused, and with it every order of the test mode
## (playtest 0.34.0); the quarry, the tiltyard and the mercenary camp refused it too.

const CHAPTER: String = "raven_keep"
const SITES: Array[String] = ["quarry", "tiltyard", "mercenary_camp"]

var db: GameDB
var runner: SimRunner


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_two_buildings_of_a_kind_saboteurs_know_are_admitted() -> void:
	if not NativeBridge.enabled:
		return
	var state := _campaign()
	for kind: String in ["house", "house", "house", "tenement", "tenement"]:
		assert_eq(state.build(db, kind), "")
	assert_true(_begin(state), "two tenements")
	_play(2)
	var order := TestCommand.create(3, TestCommand.Kind.STRIKE, 5000, TestCommand.Front.NORTH)
	assert_true(runner.queue_command(order), "the attack button of the test mode")
	_play(3)
	assert_true(runner.world.units.any(func(u: SimUnit) -> bool: return u.team == 1))


func test_every_building_is_admitted() -> void:
	if not NativeBridge.enabled:
		return
	for kind in SITES:
		var state := _campaign()
		assert_eq(state.build(db, kind), "")
		assert_true(_begin(state), kind)
	var town := _campaign()
	for turn in 3:
		for kind: String in CampaignBuildings.DEFAULT_PLOTS:
			town.build(db, kind)
	assert_true(town.buildings.size() > 12)
	town.bow_school_stage = BowSchool.STAGES
	assert_true(_begin(town), "the whole town")
	_play(60)


func test_every_mercenary_company_is_admitted() -> void:
	if not NativeBridge.enabled:
		return
	for kind: StringName in db.units:
		var def := db.get_unit(kind)
		if not def.has_tag(&"mercenary"):
			continue
		var state := _campaign()
		state.build(db, "mercenary_camp")
		assert_eq(state.hire(db, kind), "", String(kind))
		assert_true(_begin(state), String(kind))
		_play(3)


func test_quarry_workers_mend_the_walls_in_battle() -> void:
	if not NativeBridge.enabled:
		return
	var gained := PackedInt32Array()
	for crew: int in [0, 6]:
		var state := _campaign()
		state.build(db, "quarry")
		state.quarry_crew = crew
		state.fort = CampaignBuildings.ready_fort(state, db)
		var walls: Array = state.fort["walls"]
		walls[2] = 100
		assert_true(_begin(state), "a crew of %d" % crew)
		assert_eq(runner.world.siege.quarry_workers, crew)
		var before := runner.world.siege.fortress.segment(2).hp
		_play(SiegeQuarry.PERIOD * 2)
		gained.append(runner.world.siege.fortress.segment(2).hp - before)
	assert_eq(gained[0], 0, "nobody works")
	var share := roundi(
		(
			db.rules.settlement.quarry_wall_per_minute
			* SiegeQuarry.PERIOD
			/ (60.0 * SimWorld.TICK_RATE)
		)
	)
	assert_eq(gained[1], share * 6 * 2, "six men, two shares each")


func _campaign() -> CampaignState:
	var state := TrialPowers.open_scene(db, CHAPTER, StoryFlow.TRIAL_PROFILE).battle
	CampaignLedger.mark_trial(state)
	state.earn(CampaignLedger.TRIAL_REASON, 50000)
	return state


func _begin(state: CampaignState) -> bool:
	if not NativeBridge.enabled:
		return false
	if not CampaignBattle.begin(state, false):
		return false
	runner = SimRunner.new(BattleSetup.from_replay(db, CampaignBattle.scenario(state, db)), false)
	return runner.begin_defense(state, 7301)


func _play(ticks: int) -> void:
	var due := runner.world.tick + ticks
	while runner.world.tick < due and runner.live.stopped.is_empty():
		runner.start(1)
		runner.collect()
	assert_eq(runner.live.stopped, "")
	assert_empty(runner.world.validate())
