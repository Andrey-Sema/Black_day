extends TestCase

const Probe = preload("res://src/core/bench/sim_path_probe.gd")


func test_applied_window_and_failed_owner() -> void:
	var db := GameDB.load_default(20)
	var saved := StoryProfile.new()
	saved.completed.append(db.story.start)
	var state := saved.prepare(db, "ridge_pass")
	state.seed_value = 71
	assert_true(CampaignBattle.begin(state, false))
	var source := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, source)
	var runner := SimRunner.new(world, false)
	var use_cpp := NativeBridge.enabled and NativeBridge.available()
	assert_eq(runner.begin_assault(state, 904), use_cpp)
	runner.start(2)
	runner.collect()
	var before := Probe.sample(world)
	assert_true((Probe.verdict(before, before).sim_path as String) != Probe.CPP)
	runner.start(4)
	runner.collect()
	var after := Probe.sample(world)
	var result := Probe.verdict(before, after)
	assert_eq(result.sim_cpp_ticks, 4 if use_cpp else 0)
	assert_eq(result.sim_path == Probe.CPP, use_cpp)
	if not use_cpp:
		assert_eq(world.tick, 6)
		return
	assert_eq(world.cpp_ticks, 6)
	for key: String in ["generation", "owner", "world", "applied", "tick"]:
		var changed := after.duplicate()
		changed[key] += 1
		assert_true((Probe.verdict(before, changed).sim_path as String) != Probe.CPP)
		assert_eq(Probe.verdict(before, changed).sim_cpp_ticks, 0)
	# The orders of one pause are taken back (test_orders_taken_back.gd); a tick that breaks
	# without them stops the owner.
	runner.live.owner._native.call(&"fail_next", true)
	runner.start(2)
	runner.collect()
	assert_eq(world.cpp_ticks, 6)
	assert_eq(world.tick, 6)
	assert_eq(runner.last_tick_count, 0)
	assert_true(world.cpp_failed)
	var refused := Probe.sample(world)
	assert_eq(Probe.verdict(before, refused).sim_cpp_ticks, 4)
	assert_eq(Probe.verdict(before, refused).sim_path, Probe.MIXED)
	assert_eq(Probe.verdict(after, refused).sim_cpp_ticks, 0)
	assert_true((Probe.verdict(after, refused).sim_path as String) != Probe.CPP)
