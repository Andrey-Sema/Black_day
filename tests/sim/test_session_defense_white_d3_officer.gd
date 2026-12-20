extends TestCase
## A real White Mill morning after the campaign tool's reinforced second day and night raid.
const Bots = preload("res://tools/act1_defense_bot.gd")
const Player = preload("res://tools/act1_play.gd")
const DefenseReplay = preload("res://tools/act1_defense_replay.gd")
const Director = preload("res://src/sim/siege/siege_session_director.gd")
const CHECKPOINT := "res://tests/sim/fixtures/white_mill_d3_officer_morning.json"
const DRILL_SLOT := 0
const SHIELD_SLOT := 4
const DRILL_DEFINITION := 14
const SHIELD_DEFINITION := 16


func _morning(db: GameDB) -> CampaignState:
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(CHECKPOINT), db, false, true)
	if (
		state == null
		or state.story_id != "white_mill"
		or state.day != 3
		or not state.audit().is_empty()
	):
		fail("The signed, assisted White Mill checkpoint must be a valid third morning")
		return null
	Bots.CampaignDay.prepare(db, state)
	if not CampaignBattle.begin(state, false):
		fail("The White Mill third morning must start as an ordinary daylight battle")
		return null
	return state


func test_white_third_day_deploys_the_rolled_shield_captain_on_cpp() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _morning(db)
	if state == null:
		return
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	const GENERATION := 58023
	assert_true(Director.typed_barn_officer(world))
	if not runner.begin_defense(state, GENERATION):
		fail("The real third morning must admit the native officer roll")
		return
	runner.start(1)
	runner.collect()
	var frame := runner.live._feed.state()
	assert_true(runner.live.stopped.is_empty(), runner.live.stopped)
	assert_eq(world.cpp_ticks, 1)
	assert_eq(frame.get("single_captain_kind"), 2)
	assert_eq(frame.get("shield_planned", false), true)
	var captain := world.get_squad(DataConvert.to_int(frame.get("captain_id", -1), -1))
	var escort := world.get_squad(DataConvert.to_int(frame.get("escort_id", -1), -1))
	if captain == null or escort == null:
		fail("The first native wave must field its rolled officer and paid escort")
		return
	assert_eq(captain.def.id, &"shield_captain")
	assert_eq(captain.team, 1)
	assert_eq(captain.escort_id, escort.id)
	assert_eq(escort.def.id, &"swordsman")
	assert_eq(escort.team, 1)
	assert_true(
		world.commander.spent >= captain.def.cost_gold + escort.def.cost_gold,
		"The wave purse must cover both units"
	)
	assert_empty(world.validate())
	var player := Player.new(db)
	var limit := world.siege.assault_end + Player.SLACK_TICKS
	var result := player._run(runner, limit, null, Bots.new(replay), Bots.CampaignDay.new(replay))
	assert_true(result.is_empty(), result)
	if not result.is_empty():
		return
	assert_true(world.get_winner() in [0, 1])
	assert_eq(world.cpp_ticks, world.tick)
	assert_empty(world.validate())
	var replay_error := DefenseReplay.verify(state, replay, world, GENERATION + 1)
	assert_true(replay_error.is_empty(), replay_error)
	assert_true(runner.live.settle(state, world))


func _reject_alias(
	db: GameDB, state: CampaignState, field: int, alias: int, reason: String
) -> void:
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var works := SiegeSession.Defense.configuration(world, true)
	var templates := SiegeSession.Ring.fresh(db, world.rng_seed, world.army_balance, works)
	if templates == null:
		fail("Could not build the White Mill native templates")
		return
	templates.attacker_controlled = false
	templates.siege_tuning = world.siege_tuning
	templates.castle_balance = world.castle_balance
	var roster := SiegeSession.Roster.capture(world, templates)
	if roster.is_empty():
		fail("Could not capture the White Mill native roster")
		return
	var extra := Director.roster(world, templates, roster.roster as Array)
	var start := extra.size() - Director.OFFICER_FIELDS
	if start < 0:
		fail("Missing native officer bindings")
		return
	assert_true(extra[start + field] != extra[start + alias])
	extra[start + field] = extra[start + alias]
	roster["wave_templates"] = extra
	var native := SiegeSession._open()
	var battle := SiegeSession._launch(
		native, templates, 58027, world.siege.assault_end, works, roster, world
	)
	assert_true(battle == null, reason)
	assert_eq(world.tick, 0)
	assert_empty(world.validate())


func test_white_native_officer_roster_refuses_aliased_roles() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _morning(db)
	if state == null:
		return
	_reject_alias(db, state, SHIELD_SLOT, DRILL_SLOT, "Officer slots must be unique")
	_reject_alias(
		db, state, SHIELD_DEFINITION, DRILL_DEFINITION, "Officer definitions must be unique"
	)
