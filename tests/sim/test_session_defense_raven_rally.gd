extends "res://tests/sim/defense_scene_case.gd"
## Actual story selection panel, worker, and story save slot for the player captain.
const Recorder = preload("res://src/core/siege_checked_state.gd")
const RALLY := SiegeSession.Command.HERO_RALLY
const CAPTAIN := 10


class UnknownRally:
	extends RefCounted

	func captain_rally_version() -> int:
		return 1


func test_owner_without_rally_must_refuse_the_opening_before_tick_one() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := StoryProfile.new().prepare(db, "raven_keep")
	assert_true(CampaignBattle.begin(state, false))
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	for stub: RefCounted in [RefCounted.new(), UnknownRally.new()]:
		assert_false(SiegeSession.Care.configure_rally(w, stub, true))
		assert_true(SiegeSession.Care.configure_rally(w, stub, false))
	assert_eq(w.tick, 0)
	assert_eq(w.get_squad(CAPTAIN).support_ready, 0)


func test_captain_rally_uses_the_hud_and_survives_resume() -> void:
	assert_eq(SiegeSession.Command.SQUAD_BATCH, 30)
	assert_eq(RALLY, 32)
	assert_eq(SiegeDisplayEvent.HERO_RALLIED, 22)
	var kernel := SiegeSession._open()
	var capable: bool = (
		kernel != null
		and kernel.has_method(&"captain_rally_version")
		and kernel.call(&"captain_rally_version") == 2
	)
	if OS.get_cmdline_user_args().has("--require-rally") and not capable:
		assert_true(false, "Rebuild the owner: captain_rally_version() == 2 required")
		return
	# Raven reserve, ordinary defense with its own barn trailer, and an expedition.
	for mission: String in ["raven_keep", "salt_road", "ridge_pass", "ash_citadel", "iron_pass"]:
		var baseline := await _exercise(mission, false, false)
		var actual := await _exercise(mission, true, capable)
		assert_true(baseline == actual, mission + " differs from the reference at tick 13")


func _exercise(mission: String, request: bool, native: bool) -> PackedInt64Array:
	await _open(request, mission, request)
	var w := scene.world
	var sim := scene.runner
	var hero: SimSquad
	var nonhero: SimSquad
	var team := 1 if mission == "ridge_pass" else 0
	assert_eq(w.assault_player != null, team == 1)
	for squad in w.squads:
		if squad.team == team and squad.def.id == &"captain":
			hero = squad
		elif squad.team == team and nonhero == null:
			nonhero = squad
	if hero == null or nonhero == null:
		assert_true(false, mission + " did not deploy the expected player roster")
		scene.queue_free()
		await frames(3)
		return PackedInt64Array()
	var id := hero.id
	if mission == "raven_keep":
		assert_eq(w.rng_seed, 1026)
		assert_eq(id, CAPTAIN)
	assert_eq(sim.live != null, native, mission + " chose the wrong solver before combat")
	if sim.live != null:
		var packet_errors := [[RALLY, 0], [RALLY, nonhero.id], [RALLY, id, 1, 1]]
		for squad in w.squads:
			if squad.team != team:
				packet_errors.append([RALLY, squad.id])
				break
		_refuse(sim.live.owner, packet_errors)
		var owner := sim.live.owner
		assert_false(
			owner._native.call(&"configure_captain_rally", id, 1, 1, 1.0),
			"published owners cannot be reconfigured"
		)
	elif not request:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	var ready := 1 + HeroCommand.cooldown_ticks(w, hero)
	var rules := w.db.rules.heroes
	var allies: Array[int] = []
	for s in w.squads:
		if s.team == hero.team and s.anchor.distance_to(hero.anchor) <= rules.reach:
			if s.wall_section == hero.wall_section:
				allies.append(s.id)
	assert_true(id in allies)
	if mission == "raven_keep":
		assert_true(allies.size() > 1 and allies.size() < w.squads.size())
	scene.selection.select_ids(PackedInt32Array([id]))
	await _frames(2)
	var button := scene._hud.panel._hero
	assert_true(button.visible and not button.disabled)
	var before := scene.replay.commands.size()
	button.pressed.emit()
	await _frames(2)
	assert_eq(scene.replay.commands.size(), before + 1)
	if scene.replay.commands.size() > before:
		assert_true(scene.replay.commands.back() is HeroCommand)
	sim.start(1)
	sim.collect()
	await _frames(2)
	assert_eq(w.tick, 1)
	assert_eq(hero.support_ready, ready)
	for s in w.squads:
		assert_eq(s.rally_until, 1 + rules.guard_ticks if s.id in allies else 0)
	assert_true(button.disabled)
	if sim.live != null:
		_refuse(sim.live.owner, [[RALLY, id]])
	button.pressed.emit()  # also reject a stale signal from the unready button
	await _frames(2)
	assert_eq(scene.replay.commands.size(), before + 1)
	sim.start(12)
	sim.collect()
	await _frames(1)
	assert_false(w.cpp_failed)
	var result := sim.live.owner.snapshot() if sim.live != null else Recorder.new().capture(w, 1)
	result[1] = 1
	if sim.live != null:
		assert_eq(w.cpp_ticks, 13)
		assert_eq(sim.live.owner.frame().commands, 1)
		scene._save_battle()
		assert_true(scene._load_battle(BattleSave.story_path(PROFILE), true))
		await _frames(2)
		assert_true(scene.runner.live != null)
		assert_eq(scene.world.cpp_ticks, 13)
		var restored := scene.world.get_squad(id)
		assert_eq(restored.support_ready, ready)
		assert_eq(restored.rally_until, hero.rally_until)
	scene.queue_free()
	await frames(3)
	return result


func _refuse(owner: SiegeSession, packets: Array) -> void:
	var before := owner.snapshot()
	for packet: Array in packets:
		assert_false(owner.step(PackedInt64Array(packet)))
		assert_true(owner.snapshot() == before)
