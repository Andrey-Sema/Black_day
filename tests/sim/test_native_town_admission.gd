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


## A rank or a boon lets the player hire any of these: none may refuse the battle.
func test_every_squad_the_player_can_hire_is_admitted() -> void:
	if not NativeBridge.enabled:
		return
	for id: StringName in db.units:
		var def := db.get_unit(id)
		if not def.is_player_offer():
			continue
		var state := _campaign()
		state.reinforce(def)
		assert_true(_begin(state), String(id))
	_play(3)


func test_a_grenade_hurts_everyone_near_where_it_lands() -> void:
	if not NativeBridge.enabled:
		return
	var fallen := PackedInt32Array()
	for damage: int in [0, 400]:
		db.rules.magic.grenade_splash_damage = damage
		db.rules.magic.grenade_splash_radius = 90.0
		var state := _campaign()
		state.roster.clear()
		for i in 8:
			state.reinforce(db.get_unit(&"grenadier"))
			CampaignDeployment.post(
				state,
				db,
				PackedInt32Array([DataConvert.to_int(state.roster[i]["id"])]),
				Vector2.ZERO,
				4 + i * 2
			)
		if not _begin(state):
			fail("grenadiers on the wall were refused")
			return
		for turn in 12:
			_play(100)
		fallen.append(runner.world.supplies.kills)
	assert_true(fallen[1] > fallen[0], "splash fells more: %s" % str(fallen))


## The top of a general's career: quicker orders and a wider aura.
func test_a_general_of_the_highest_level_fights_on() -> void:
	if not NativeBridge.enabled:
		return
	var led := PackedInt32Array()
	for xp: int in [0, HeroProgress.MAX_XP]:
		var state := _campaign()
		for row in state.roster:
			if str(row["kind"]) == "captain":
				row["xp"] = xp
		assert_true(_begin(state), "a general with %d experience" % xp)
		_play(40)
		var hero: SimSquad
		for squad in runner.world.squads:
			if squad.def.id == &"captain":
				hero = squad
		assert_true(hero != null)
		led.append(hero.hero_level)
	assert_eq(led, PackedInt32Array([1, HeroProgress.MAX_LEVEL]))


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
