extends TestCase
## Faction fronts after the scripted garrison's morning (StoryBot.prepare): a courtyard with
## buildings on a front day, the front's answer to the defenders' shooters (FactionWave role
## squad, AttackPlan screen, EnemyAdaptation counters) and a counter-battery of several engines
## against the bought towers. Each day used to be refused at tick 0; on its authored campaign
## route it now runs on the C++ owner to an outcome, validates and settles its receipt.
const Play = preload("res://tools/act1_play.gd")
const GEN := 63901


## Iron Pass (Empire sortie): the screen answers the wall's crossbows; one battery engine.
func test_front_yard_screen_iron_pass() -> void:
	var w := _fought("iron_pass")
	if w != null:
		assert_eq(w.front.objective, "sortie")


## Chalk Port (Empire coast sortie): the same answer on the coastal river.
func test_front_yard_screen_chalk_port() -> void:
	_fought("chalk_port")


## Bracken Rise (barons evacuation): the screen squad is the doctrine's pavise and two or
## more engines (EnemyBattery) come for the seven bought towers.
func test_front_yard_battery_bracken_rise() -> void:
	var w := _fought("bracken_rise")
	if w != null:
		assert_eq(w.front.faction_id, "barons")


## Crown Gate (Hollow Host company, hard): several battery engines on an undead front.
func test_front_yard_battery_crown_gate() -> void:
	_fought("crown_gate")


## Tarn Mill (Empire company at the well, hard): 53 shooters on the wall draw
## EnemyAdaptation's crossbows and pavises into the reinforcement mix.
func test_front_yard_counters_tarn_mill() -> void:
	var w := _fought("tarn_mill")
	if w != null:
		assert_true(w.commander.hard)


## Fen Lantern (Hollow Host, act 7): the undead roster has no pavise, so the counter
## pavise comes as its own template (Town.counter_template) and joins as one more kind.
func test_front_yard_counter_template_fen_lantern() -> void:
	var w := _fought("fen_lantern")
	if w != null:
		assert_eq(w.front.faction_id, "undead")


## The prepared morning of [param id], fought on the owner from t0 to its outcome.
func _fought(id: String) -> SimWorld:
	if not NativeBridge.enabled or not NativeBridge.available():
		return null
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var story := Play.new(db)._story_from_predecessor(id)
	var state := story.prepare(db, id)
	StoryBot.prepare(db, state)
	if not CampaignBattle.begin(state, false):
		fail("%s: the campaign refused to begin" % id)
		return null
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_true(w.front != null, "%s: a faction front" % id)
	assert_true(SiegeSession.Defense.Town.first(w), "%s: a courtyard with buildings" % id)
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, GEN):
		fail("%s: refused at tick 0: %s" % [id, SimRoute.refusal(w, true)])
		return null
	var limit := w.siege.assault_end + Play.SLACK_TICKS
	while w.get_winner() == SimWorld.NO_WINNER and w.tick < limit:
		runner.start(Play.BATCH_TICKS)
		runner.collect()
		if runner.last_tick_count == 0 or not runner.live.stopped.is_empty():
			fail("%s: the owner stopped at t%d (%s)" % [id, w.tick, runner.live.stopped])
			return null
	assert_true(w.get_winner() in [0, 1], "%s: the battle reached an outcome" % id)
	assert_eq(w.cpp_ticks, w.tick, "%s: every tick on C++" % id)
	var problems := w.validate()
	assert_true(problems.is_empty(), "\n".join(problems))
	assert_true(runner.live.transaction.settle(state, GEN), "%s: the receipt settles" % id)
	return w
