extends "res://tests/sim/defense_scene_case.gd"
const SIX := ["market", "smithy", "house", "tenement", "barracks", "infirmary"]
const Recorder = preload("res://src/core/siege_checked_state.gd")


func _ability(native: bool, old: PackedInt64Array) -> PackedInt64Array:
	await _open(native, "raven_keep", SIX)
	scene.ticker.paused = true
	var w := scene.world
	var sim := scene.runner
	if not native:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	var hero := w.get_squad(10)
	var before := scene.replay.commands.size()
	var at := w.tick + 1
	scene.selection.select_ids(PackedInt32Array([10]))
	scene.set("_pending_hero", true)
	await _frames(3)
	assert_eq(scene.replay.commands.size(), before + 1)
	assert_true(scene.replay.commands.back() is HeroCommand)
	sim.start(1)
	sim.collect()
	await _frames(1)
	assert_eq(w.tick, at)
	assert_false(w.cpp_failed)
	var rules := w.db.rules.heroes
	var elapsed := HeroProgress.cooldown(
		w.db.rules.progress, hero.hero_level, rules.ability_cooldown_ticks
	)
	assert_eq(hero.support_ready, at + DoctrineDrill.cooldown(w, hero, elapsed))
	assert_eq(hero.rally_until, at + rules.guard_ticks)
	var nearby := 0
	for ally in w.squads:
		if ally.id != hero.id and ally.team == 0 and ally.rally_until == at + rules.guard_ticks:
			nearby += 1
	assert_true(nearby > 0)
	scene.set("_pending_hero", true)
	await _frames(3)
	assert_eq(scene.replay.commands.size(), before + 1, "unready Rally must not be queued")
	sim.start(12)
	sim.collect()
	await _frames(1)
	var result := sim.live.owner.snapshot() if native else Recorder.new().capture(w, 1)
	result[1] = 1
	if native:
		assert_eq(w.cpp_ticks, w.tick)
		if result != old:
			for i in mini(result.size(), old.size()):
				if result[i] != old[i]:
					fail("Rally mismatch at column %d: %d / %d" % [i, old[i], result[i]])
					break
			if result.size() != old.size():
				fail("Rally size %d / %d" % [old.size(), result.size()])
		scene._save_battle()
		var save := BattleSave.read(BattleSave.story_path(PROFILE))
		if save == null:
			fail("Rally game checkpoint missing")
		else:
			var v := BattleSetup.from_replay(scene.db, save.replay)
			var next := SimRunner.new(v, false)
			assert_true(next.begin_defense(scene._campaign.state, sim.live.owner._generation))
			assert_true(
				next.live.restore(v, w.tick, BattleWitness.taken_orders(save.replay), save.checksum)
			)
			assert_eq(v.get_squad(10).support_ready, hero.support_ready)
			assert_eq(v.get_squad(10).rally_until, hero.rally_until)
	scene.queue_free()
	await frames(2)
	return result


func test_captain_rally_updates_live_support_and_replay() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	await _ability(true, await _ability(false, PackedInt64Array()))
