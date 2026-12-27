extends TestCase
## Refusals belong to an individual admission, even when the owner is never called.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const GENERATION := 82700


func test_invalid_admissions_do_not_report_an_older_attempt() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := StoryProfile.new().prepare(db, db.story.start)
	SiegeRefusal.clear()
	SiegeRefusal.no("an unrelated previous admission")
	assert_false(Day.new().begin(state, db, GENERATION))
	assert_eq(SiegeRefusal.text(), "admission: the campaign is in another phase")
	assert_true(CampaignBattle.begin(state, false))
	assert_false(Day.new().begin(state, db, 0))
	assert_eq(SiegeRefusal.text(), "admission: invalid generation 0")


func test_late_defense_term_names_the_actual_rejected_state() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := StoryProfile.new().prepare(db, db.story.start)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_false(SiegeSession.Defense.configuration(world, true).is_empty())
	world.commander.next_wave = 2
	SiegeRefusal.clear()
	assert_true(SiegeSession.Defense.configuration(world, true).is_empty())
	assert_eq(SiegeRefusal.text(), "day: commander.next_wave = 2, expected 1")


func test_campaign_report_excludes_an_unrelated_native_refusal() -> void:
	if not ClassDB.class_exists(&"NativeSiegeSession"):
		return
	var kernel: Object = ClassDB.instantiate(&"NativeSiegeSession")
	assert_false(DataConvert.to_bool(kernel.call(&"field_walls", PackedFloat64Array())))
	assert_true("native_siege_session.cpp" in SiegeRefusal.native())
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := StoryProfile.new().prepare(db, db.story.start)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_false(Day.new().begin(state, db, 0))
	var reason := SiegeRefusal.text()
	var line := CampaignTrace.battle_line(world, state, reason, 1000)
	assert_true("C++ REFUSED: admission: invalid generation 0" in line, line)
	assert_false("native_siege_session.cpp" in line, line)


func test_native_bootstrap_is_named_and_the_next_launch_starts_clean() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var rows := [[&"militia", 0, Vector2(190, 190)], [&"militia", 1, Vector2(2150, 160)]]
	assert_true(SiegeSession.start(db, 71, GENERATION, rows, 0) == null)
	assert_eq(SiegeRefusal.text(), "native bootstrap: rejected the initial battle packet")
	assert_true(SiegeSession.start(db, 71, GENERATION + 1, rows, 400) != null)
	assert_eq(SiegeRefusal.text(), "no reason noted")


func test_defense_start_rejects_missing_world_or_siege_without_dereferencing_it() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 71, BattleSetup.FIELD)
	assert_true(SiegeSession.start_defense(null, GENERATION) == null)
	assert_true("day: missing world" in SiegeRefusal.text(), SiegeRefusal.text())
	assert_true(SiegeSession.start_defense(world, GENERATION + 1) == null)
	assert_true("day: missing siege" in SiegeRefusal.text(), SiegeRefusal.text())
