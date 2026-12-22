extends "res://tests/sim/defense_scene_case.gd"
## Legal morning purchases only. No edited campaign or in-flight migration.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const GEN := 62431
const SIX: Array[String] = ["market", "smithy", "house", "tenement", "barracks", "infirmary"]


func _morning(db: GameDB, n: int, workers: int) -> StoryProfile:
	var story := StoryProfile.new()
	var state := story.prepare(db, "raven_keep")
	for i in n:
		assert_eq(state.build(db, SIX[i]), "")
	for i in workers:
		assert_eq(CampaignSmithy.crew(state, 1), "")
	return StoryCodec.decode(StoryCodec.encode(story), db)


func test_fresh_day_admission_and_armor() -> void:
	var db := Lean.load_db()
	# Any fresh courtyard is admitted (two sites without a crew included), not only one or six.
	for pair: Vector2i in [
		Vector2i(1, 0), Vector2i(2, 0), Vector2i(6, 0), Vector2i(6, 1), Vector2i(6, 2)
	]:
		var story := _morning(db, pair.x, pair.y)
		assert_true(CampaignBattle.begin(story.battle, false))
		var w := BattleSetup.from_replay(db, CampaignBattle.scenario(story.battle, db))
		assert_eq(w.squads.size(), 12)
		assert_eq(w.commander.oaths, AssaultDirector.Oath.NIGHT_RAIDS)
		assert_eq(w.supplies.armor, 2 if pair.y == 2 else 0)
		assert_true(SiegeSession.Defense.Town.fits(w))
		assert_false(Day.new().begin(story.battle, db, GEN, w))
		var trial := Day.new()
		var available := NativeBridge.enabled and NativeBridge.available()
		assert_eq(trial.begin(story.battle, db, GEN), available)
		if available:
			for tick in 40:
				w.step()
				assert_true(trial.session.step())
				assert_true(Recorder.new().capture(w, GEN) == trial.session.snapshot())
		w.supplies.armor = 1
		assert_false(SiegeSession.Defense.Town.fits(w))


func test_armored_town_to_settlement() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.load_db()
	var story := _morning(db, 6, 2)
	var other := StoryCodec.decode(StoryCodec.encode(story), db)
	assert_true(CampaignBattle.begin(story.battle, false))
	assert_true(CampaignBattle.begin(other.battle, false))
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(other.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var trial := Day.new()
	if not trial.begin(story.battle, db, GEN):
		fail("Raven town refused")
		return
	var rec := Recorder.new()
	assert_true(rec.capture(w, GEN) == trial.session.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not trial.session.step() or rec.capture(w, GEN) != trial.session.snapshot():
			fail("Raven town mismatch at tick %d" % tick)
			return
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 6285)
	assert_true(CampaignBattle.settle(other.battle, w))
	assert_true(trial.settle(story.battle, GEN))
	assert_false(trial.settle(story.battle, GEN))
	assert_true(StoryCodec.encode(story) == StoryCodec.encode(other))


func test_raven_town_real_scene() -> void:
	await _open(true, "raven_keep", SIX)
	assert_eq(scene.world.supplies.armor, 2)
	assert_eq(scene.world.siege.works.buildings.size(), 6)
	await _campaign_checkpoint("Raven town", 6285, 1400)
	scene.queue_free()
	await frames(3)


func test_no_opt_in_keeps_the_courtyard_on_the_reference() -> void:
	await _open(false, "raven_keep", SIX)
	assert_eq(scene.world.supplies.armor, 2)
	assert_true(scene.runner.live == null)
	assert_eq(scene.world.cpp_generation, 0)
	scene.queue_free()
	await frames(3)


func test_native_and_reference_town_saves_keep_their_route() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	for use_native: bool in [false, true]:
		await _open(use_native, "raven_keep", SIX)
		var tick := 1200 if use_native else 1
		scene.runner.start(tick)
		scene._save_battle()
		await _frames(3)
		var path := BattleSave.story_path(PROFILE)
		var save := BattleSave.read(path)
		if save == null:
			fail("Raven town save missing")
			scene.queue_free()
			return
		assert_eq(save.checksum.begins_with(BattleSave.Proof.DEFENSE_DOMAIN), use_native)
		scene.experimental_defense = true
		assert_true(scene._load_battle(path, true))
		await _frames(3)
		assert_eq(scene.runner.live != null, use_native)
		assert_eq(scene.world.cpp_ticks, tick if use_native else 0)
		assert_eq(scene.world.tick, tick)
		assert_eq(scene.world.supplies.armor, 2)
		if use_native:
			assert_eq(BattleSave.Proof.claim(scene.world), save.checksum)
		scene.queue_free()
		await frames(3)


func test_town_rejects_duplicate_sites_and_unpriced_disablement() -> void:
	var db := Lean.load_db()
	var story := _morning(db, 6, 2)
	assert_true(CampaignBattle.begin(story.battle, false))
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(story.battle, db))
	const TOWN = SiegeSession.Defense.Town
	var sites := w.siege.works.buildings
	var initial := sites[0].point
	sites[0].point = sites[1].point
	assert_false(TOWN.fits(w))
	sites[0].point = initial
	assert_true(TOWN.fits(w))
	var full_yard := TOWN.first(w)
	assert_true(full_yard)
	var row := {
		"yard_hp": PackedInt64Array([150, 160, 160, 160, 160, 160]),
		"disabled_sites": PackedInt64Array([4])
	}
	assert_false(TOWN.project(w, row, full_yard))
	assert_eq(sites[0].hp, 160)
	row.disabled_sites = PackedInt64Array([0, 0])
	assert_false(TOWN.project(w, row, full_yard))
	row.disabled_sites = PackedInt64Array([1, 3])
	assert_true(TOWN.project(w, row, full_yard))
	assert_eq(sites[0].hp, 150)
	assert_eq(w.siege.incidents.sabotaged, PackedStringArray(["tenement", "infirmary"]))
	assert_true(TOWN.project(w, row, full_yard))
	row.disabled_sites = PackedInt64Array([3, 1])
	assert_false(TOWN.project(w, row, full_yard))
