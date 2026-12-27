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
	var kernel: Object = ClassDB.instantiate(&"NativeSiegeSession")
	assert_false(DataConvert.to_bool(kernel.call(&"field_walls", PackedFloat64Array())))
	var raw := SiegeRefusal.native().split(" < ", false)
	assert_true(not raw.is_empty())
	var previous := raw[-1] if not raw.is_empty() else "missing native refusal"
	assert_false(previous.is_empty())
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var rows := [[&"militia", 0, Vector2(190, 190)], [&"militia", 1, Vector2(2150, 160)]]
	assert_true(SiegeSession.start(db, 71, GENERATION, rows, 0) == null)
	var reason := SiegeRefusal.text()
	assert_true(reason.begins_with("native bootstrap: rejected the initial battle packet"), reason)
	assert_false(previous in reason, reason)
	if ClassDB.class_has_method(&"NativeSiegeSession", &"admission_trace_begin"):
		assert_true("native_siege_session.cpp:" in reason, reason)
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


func test_native_capture_is_empty_until_this_call_refuses() -> void:
	if (
		not ClassDB.class_exists(&"NativeSiegeSession")
		or not ClassDB.class_has_method(&"NativeSiegeSession", &"admission_trace_begin")
	):
		return
	var kernel: Object = ClassDB.instantiate(&"NativeSiegeSession")
	assert_false(DataConvert.to_bool(kernel.call(&"field_walls", PackedFloat64Array())))
	assert_false(SiegeRefusal.native().is_empty())
	var capture := SiegeRefusal.capture_native()
	assert_true(capture > 0)
	assert_eq(SiegeRefusal.capture_native(), 0, "a nested reader cannot steal the outer trace")
	var worker := Thread.new()
	var error := worker.start(Callable(kernel, &"field_walls").bind(PackedFloat64Array()))
	assert_eq(error, OK)
	if error == OK:
		assert_eq(worker.wait_to_finish(), false, "another thread recorded a real refusal")
	assert_eq(SiegeRefusal.finish_native(capture), "")
	var previous := capture
	capture = SiegeRefusal.capture_native()
	assert_true(capture > 0 and capture != previous)
	assert_eq(SiegeRefusal.finish_native(previous), "", "an old ticket cannot close this capture")
	for i in 12:
		assert_false(DataConvert.to_bool(kernel.call(&"field_walls", PackedFloat64Array())))
	var trace := SiegeRefusal.finish_native(capture)
	assert_true("native_siege_session.cpp:" in trace)
	assert_eq(trace.get_slice_count(" < "), 8, "only the last eight causal checks are kept")
	assert_eq(SiegeRefusal.finish_native(capture), "", "finishing again cannot replay a refusal")
