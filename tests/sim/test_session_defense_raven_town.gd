extends "res://tests/sim/defense_scene_case.gd"
## Legal purchases only. The reference and owner see the same authored placement order.

const Town = SiegeSession.Defense.Town
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const GEN := 62431
const SIX: Array[String] = ["market", "smithy", "house", "tenement", "barracks", "infirmary"]


func _prepare(db: GameDB, count: int, workers: int) -> StoryProfile:
	var profile := StoryProfile.new()
	var state := profile.prepare(db, "raven_keep")
	for i in count:
		assert_eq(state.build(db, SIX[i]), "")
	for i in workers:
		assert_eq(CampaignSmithy.crew(state, 1), "")
	return StoryCodec.decode(StoryCodec.encode(profile), db)


func _cap(maximum: int) -> bool:
	var kernel := SiegeSession._open()
	if (
		kernel == null
		or not kernel.has_method(&"courtyard_buildings_version")
		or kernel.call(&"courtyard_buildings_version") != Town.VERSION
	):
		return false
	return (
		maximum == 1
		or (
			kernel.has_method(&"courtyard_buildings_max_sites")
			and kernel.call(&"courtyard_buildings_max_sites") == maximum
		)
	)


func test_raven_market_and_full_town_compared_for_first_waves() -> void:
	if OS.get_cmdline_user_args().has("--require-courtyard") and not _cap(6):
		fail("Rebuild the owner with courtyard version 1 and six sites")
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for pair: Vector2i in [Vector2i(1, 0), Vector2i(6, 0), Vector2i(6, 1), Vector2i(6, 2)]:
		var story := _prepare(db, pair.x, pair.y)
		assert_true(CampaignBattle.begin(story.battle, false))
		var w := BattleSetup.from_replay(db, CampaignBattle.scenario(story.battle, db))
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
		assert_eq(w.commander.oaths, AssaultDirector.Oath.NIGHT_RAIDS)
		assert_eq(w.supplies.armor, 2 if pair.y == 2 else 0)
		assert_true(Town.fits(w))
		assert_false(Day.new().begin(story.battle, db, GEN, w))
		var trial := Day.new()
		var admitted := trial.begin(story.battle, db, GEN)
		assert_eq(admitted, _cap(pair.x), "native courtyard admission")
		if not admitted:
			continue
		var recorder := Recorder.new()
		for tick in 41:
			assert_eq(w.tick, tick)
			if recorder.capture(w, GEN) != trial.session.snapshot():
				fail("Town %s differs at tick %d" % [pair, tick])
				break
			if tick < 40:
				w.step()
				assert_true(trial.session.step())


func test_partial_upgrade_and_duplicate_rows_do_not_grant_town_admission() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var partial := _prepare(db, 2, 0)
	assert_true(CampaignBattle.begin(partial.battle, false))
	assert_false(Day.new().begin(partial.battle, db, GEN))
	var upgraded := _prepare(db, 1, 0)
	# The wire format is only base-level, so even an otherwise valid plot cannot opt in.
	upgraded.battle.buildings["market"] = 2
	assert_true(CampaignBattle.begin(upgraded.battle, false))
	assert_false(Day.new().begin(upgraded.battle, db, GEN))
	var profile := _prepare(db, 6, 0)
	assert_true(CampaignBattle.begin(profile.battle, false))
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(profile.battle, db))
	var yard := w.siege.works.buildings
	var first_site := yard[0].point
	yard[0].point = yard[1].point
	assert_false(Town.fits(w))
	yard[0].point = first_site
	assert_true(Town.fits(w))
	assert_eq(w.tick, 0)


func test_courtyard_projection_validates_complete_rows_before_mutation() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := _prepare(db, 6, 2)
	assert_true(CampaignBattle.begin(profile.battle, false))
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(profile.battle, db))
	var yard := w.siege.works.buildings
	var frame := {
		"yard_hp": PackedInt64Array([150, 160, 160, 160, 160, 160]),
		"disabled_sites": PackedInt64Array([4])
	}
	assert_false(Town.project(w, frame))
	assert_eq(yard[0].hp, 160)
	frame.disabled_sites = PackedInt64Array([0, 0])
	assert_false(Town.project(w, frame))
	assert_eq(yard[0].hp, 160)
	frame.disabled_sites = PackedInt64Array([1, 3])
	assert_true(Town.project(w, frame))
	assert_eq(yard[0].hp, 150)
	assert_eq(w.siege.incidents.sabotaged, PackedStringArray(["tenement", "infirmary"]))
	assert_true(Town.project(w, frame))
	assert_eq(w.siege.incidents.sabotaged.size(), 2)


func _buy_in_story(purchases: Array[String], workers: int) -> void:
	scene = (load(SCENE) as PackedScene).instantiate() as BattleSession
	scene.experimental_defense = true
	scene._hud.menu.allow_quit = false
	tree.root.add_child(scene)
	await _frames(3)
	scene._hud.menu.hide()
	scene._story.open = true
	scene._story.profile = StoryProfile.new()
	scene._story.profile.name = PROFILE
	scene._story.options.challenge = 0
	scene._story.options.oaths = 0
	scene._story.dirty = true
	await _frames(2)
	scene._hud.story._select("raven_keep")
	scene._hud.story._deploy.pressed.emit()
	await _frames(3)
	assert_true(scene.runner.live == null)
	scene.ticker.paused = true
	for key in purchases:
		scene._campaign.receive("build", key)
		await _frames(2)
		assert_eq(scene._campaign.state.building_count(key), 1)
	for i in workers:
		scene._campaign.receive("smithy_crew", "1")
		await _frames(2)
	await _advance()


func test_real_purchase_battle_save_and_resume() -> void:
	var market: Array[String] = ["market"]
	for sites: Array[String] in [market, SIX]:
		await _buy_in_story(sites, 2 if sites.size() == 6 else 0)
		var native := _cap(sites.size())
		assert_eq(scene.runner.live != null, native)
		assert_eq(scene.world.siege.works.buildings.size(), sites.size())
		scene.runner.start(40 if native else 1)
		scene.runner.collect()
		await _frames(2)
		var tick := scene.world.tick
		scene._save_battle()
		var path := BattleSave.story_path(PROFILE)
		var save := BattleSave.read(path)
		if save == null:
			fail("The actual campaign save was not written")
		else:
			assert_eq(save.checksum.begins_with(BattleSave.Proof.DEFENSE_DOMAIN), native)
			assert_true(scene._load_battle(path, true))
			await _frames(3)
			assert_eq(scene.runner.live != null, native)
			assert_eq(scene.world.tick, tick)
			assert_eq(scene.world.cpp_ticks, tick if native else 0)
			assert_eq(scene.world.siege.works.buildings.size(), sites.size())
		scene.queue_free()
		await frames(3)
