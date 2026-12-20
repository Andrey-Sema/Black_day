extends TestCase
## F9 names the simulation that actually ran, from the world's own counters: the launch flag
## or a loaded library alone never make a battle "cpp_core". Three cases: an ordinary battle,
## the active C++ core (and its stop), and a run without the native library.

const GEN := 6105


class Ridge:
	var state: CampaignState
	var replay: Replay
	var world: SimWorld


func _ridge(db: GameDB) -> Ridge:
	var saved := StoryProfile.new()
	saved.completed.append(db.story.start)
	var out := Ridge.new()
	out.state = saved.prepare(db, "ridge_pass")
	out.state.seed_value = 71
	assert_true(CampaignBattle.begin(out.state, false))
	out.replay = CampaignBattle.scenario(out.state, db)
	out.world = BattleSetup.from_replay(db, out.replay)
	return out


## Frames 50 ms apart, one job of four ticks each, read after collect() as the scene does.
## The clock ends in the recent past: F9 keeps only the last five minutes of the process,
## and a long test run is older than that.
func _drive(history: FrameHistory, runner: SimRunner, jobs: int) -> void:
	var span := jobs * 50_000 + 1_000_000
	var clock := Time.get_ticks_usec() - span - 1_000
	if clock < 1:
		OS.delay_usec(1 - clock)
		clock = 1
	history.observe(clock)
	history.observe_runner(runner)
	for i in jobs:
		runner.start(4)
		runner.collect()
		clock += 50_000
		history.observe(clock)
		history.observe_runner(runner)
	history.observe(clock + 1_000_000)


## Saves a real F9 report and returns its "simulation" section.
func _f9(db: GameDB, history: FrameHistory, world: SimWorld, replay: Replay) -> Dictionary:
	var review := BattleReview.new(db)
	review.frame_history = history
	var path := review.report(world, replay, GameOptions.new(), PackedStringArray(["manual"]))
	assert_false(path.is_empty())
	var data: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	var perf: Dictionary = data["performance"]
	assert_true(perf.has("simulation"))
	var route: Dictionary = perf.get("simulation", {})
	var timing: Dictionary = route.get("timing", {})
	# Simulation, hand-over and frame are separate numbers, never one "tick" figure.
	for key: String in ["simulation_ms_per_tick", "handover_ms_per_job", "frame_ms", "fps"]:
		assert_true(timing.has(key), key)
	assert_true(timing.has("frames_held_for_simulation"))
	return route


func _native() -> bool:
	return NativeBridge.enabled and NativeBridge.available()


func test_ordinary_battle_reports_native_modules_and_why_the_core_is_off() -> void:
	var db := GameDB.load_default(20)
	var ridge := _ridge(db)
	var world := ridge.world
	var runner := SimRunner.new(world, false)
	var history := FrameHistory.new()
	history.route.asked_assault = false
	_drive(history, runner, 5)
	var route := _f9(db, history, world, ridge.replay)
	assert_eq(route.get("mode"), SimRoute.MIXED if _native() else SimRoute.GDSCRIPT)
	assert_eq(DataConvert.to_int(route.get("cpp_ticks")), 0)
	assert_eq(DataConvert.to_int(route.get("ticks_observed")), 20)
	assert_eq(route.get("cpp_core_admitted"), false)
	assert_eq(route.get("cpp_core_status"), "not_running")
	assert_true(str(route.get("cpp_core_reason")).begins_with("not requested"))


func test_flag_alone_is_no_proof_outside_a_story_assault() -> void:
	var db := GameDB.load_default(20)
	var replay := BattleSetup.commander_replay(406, 1, 0)
	var world := BattleSetup.from_replay(db, replay)
	var history := FrameHistory.new()
	history.route.asked_assault = true
	_drive(history, SimRunner.new(world, false), 2)
	var route := _f9(db, history, world, replay)
	assert_true(str(route.get("mode")) != SimRoute.CPP)
	assert_eq(DataConvert.to_int(route.get("cpp_ticks")), 0)
	assert_eq(route.get("cpp_core_status"), "not_running")
	assert_true(str(route.get("cpp_core_reason")) != "")


func test_active_core_counts_its_ticks_and_reports_its_stop() -> void:
	var db := GameDB.load_default(20)
	var ridge := _ridge(db)
	var state := ridge.state
	var world := ridge.world
	var runner := SimRunner.new(world, false)
	var history := FrameHistory.new()
	history.route.asked_assault = true
	if not _native():
		assert_false(runner.begin_assault(state, GEN))
		_drive(history, runner, 1)
		var off := _f9(db, history, world, ridge.replay)
		assert_eq(off.get("mode"), SimRoute.GDSCRIPT)
		assert_eq(off.get("cpp_core_status"), "not_running")
		var why := "native code switched off (--no-native)"
		if NativeBridge.enabled:
			why = "native library not loaded (no library for this platform)"
		assert_eq(off.get("cpp_core_reason"), why)
		return
	assert_true(runner.begin_assault(state, GEN))
	_drive(history, runner, 5)
	var route := _f9(db, history, world, ridge.replay)
	assert_eq(route.get("mode"), SimRoute.CPP)
	assert_eq(DataConvert.to_int(route.get("cpp_ticks")), 20)
	assert_eq(DataConvert.to_int(route.get("ticks_observed")), 20)
	assert_eq(route.get("cpp_core_status"), "running")
	assert_false(route.has("cpp_core_reason"))
	var modules: Dictionary = route.get("modules", {})
	assert_eq(modules.get("soldiers"), SimPathProbe.CPP)
	# A stale generation stops the owner; the report carries its own reason, not a guess.
	world.cpp_generation += 1
	runner.start(1)
	runner.collect()
	history.observe_runner(runner)
	var stopped := _f9(db, history, world, ridge.replay)
	assert_eq(stopped.get("cpp_core_status"), "stopped")
	assert_false(runner.live.stopped.is_empty())
	assert_eq(stopped.get("cpp_core_reason"), runner.live.stopped)
	assert_eq(DataConvert.to_int(stopped.get("cpp_ticks")), 20)


func test_without_the_native_library_the_report_says_gdscript_and_why() -> void:
	var previous := NativeBridge.enabled
	NativeBridge.enabled = false
	var db := GameDB.load_default(20)
	var ridge := _ridge(db)
	var world := ridge.world
	var runner := SimRunner.new(world, false)
	var admitted := runner.begin_assault(ridge.state, GEN)
	var history := FrameHistory.new()
	history.route.asked_assault = true
	_drive(history, runner, 3)
	var route := _f9(db, history, world, ridge.replay)
	NativeBridge.enabled = previous
	assert_false(admitted)
	assert_eq(route.get("mode"), SimRoute.GDSCRIPT)
	assert_eq(DataConvert.to_int(route.get("cpp_ticks")), 0)
	assert_eq(DataConvert.to_int(route.get("ticks_observed")), 12)
	assert_eq(route.get("cpp_core_status"), "not_running")
	assert_eq(route.get("cpp_core_reason"), "native code switched off (--no-native)")
	var modules: Dictionary = route.get("modules", {})
	for key: String in ["separation", "soldiers", "target_search"]:
		assert_eq(modules.get(key), SimPathProbe.GDSCRIPT, key)


func test_simulation_and_handover_are_split_from_the_job_time() -> void:
	var history := FrameHistory.new()
	history.observe(0)
	history.observe_job(2, 9_000, PackedInt64Array([3_000, 4_000]))
	history.observe(1_000_000)
	var summary := history.snapshot(1_000_001)
	assert_eq(summary.get("sim_tick_ms"), 3.5)
	assert_eq(summary.get("tick_ms"), 4.5)
	var timing := BattleReview.timing(summary)
	assert_eq(timing.get("simulation_ms_per_tick"), 3.5)
	assert_eq(timing.get("frame_ms"), 1000.0)


## White Mill, the way the defense tests reach it: Raven Keep and Salt Road behind.
func _white_mill(db: GameDB) -> StoryProfile:
	var p := StoryProfile.new()
	p.completed.append("raven_keep")
	p.completed.append("salt_road")
	if p.prepare(db, "white_mill") == null:
		return null
	p = StoryCodec.decode(StoryCodec.encode(p), db)
	if p == null or not CampaignBattle.begin(p.battle, false):
		return null
	return p


func test_defense_has_its_own_flag_and_reports_the_core() -> void:
	var db := GameDB.load_default(20)
	var p := _white_mill(db)
	if p == null:
		fail("Could not prepare White Mill")
		return
	var replay := CampaignBattle.scenario(p.battle, db)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	var history := FrameHistory.new()
	# The assault flag alone does not ask for a defense owner.
	history.route.asked_assault = true
	history.route.asked_defense = not _native()
	if not _native():
		assert_false(runner.begin_defense(p.battle, GEN))
		_drive(history, runner, 1)
		var off := _f9(db, history, world, replay)
		assert_eq(off.get("battle"), "defense")
		assert_eq(off.get("mode"), SimRoute.GDSCRIPT)
		assert_eq(off.get("cpp_core_status"), "not_running")
		return
	var plain := FrameHistory.new()
	plain.route.asked_assault = true
	var other := BattleSetup.from_replay(db, replay)
	_drive(plain, SimRunner.new(other, false), 1)
	var refused := _f9(db, plain, other, replay)
	assert_eq(refused.get("battle"), "defense")
	assert_eq(
		refused.get("cpp_core_reason"),
		"not requested: the C++ core was not enabled (%s)" % SimRoute.DEFENSE_FLAG
	)
	history.route.asked_defense = true
	assert_true(runner.begin_defense(p.battle, GEN))
	_drive(history, runner, 5)
	var route := _f9(db, history, world, replay)
	assert_eq(route.get("battle"), "defense")
	assert_eq(route.get("mode"), SimRoute.CPP)
	assert_eq(DataConvert.to_int(route.get("cpp_ticks")), 20)
	assert_eq(route.get("cpp_core_status"), "running")


func test_a_measured_window_reports_the_core_and_why_it_is_off() -> void:
	# BenchRun takes these notes for the release check's report (cpp_core_* fields).
	var db := GameDB.load_default(20)
	var ridge := _ridge(db)
	var runner := SimRunner.new(ridge.world, false)
	runner.start(4)
	runner.collect()
	var route := SimRoute.started(runner)
	route.asked_assault = false
	route.requested = false
	for i in 3:
		runner.start(4)
		runner.collect()
	var notes := route.window_notes(runner)
	assert_eq(notes.get("cpp_core_requested"), false)
	assert_eq(notes.get("cpp_core_admitted"), false)
	assert_eq(notes.get("cpp_core_status"), "not_running")
	assert_true(str(notes.get("cpp_core_reason")).begins_with("not requested"))
	assert_eq(SimRoute.new().window_notes(null), {}, "nothing observed")
