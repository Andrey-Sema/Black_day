extends TestCase
## A legal synthetic encounter with authored rules, no stock mission IDs or balance numbers.

const Proof = preload("res://src/core/siege_proof.gd")
const MISSION := "written_fixture"
const GENERATION := 99211
const CLOCK := 60
const SAVED_AT := 24

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	var day := {
		"day": 1,
		"clock": CLOCK,
		"vanguard": 0,
		"crowd": 100,
		"marches": [{"at": 55, "from": "east", "kind": "militia", "men": 4}],
	}
	var mission := {
		"id": MISSION,
		"name": "Written encounter test fixture",
		"act": 1,
		"castle": 6,
		"at": [0, 1],
		"next": [],
		"party": ["swordsman", "archer"],
		"seed": 76191,
		"difficulty": 0,
		"oaths": 0,
		"budget": 1000,
		"seconds": 120,
		"days": 1,
		"palette": 1,
		"reward": "powder",
		"relic": "",
		"scene": [{"speaker": "captain", "line": "Test fixture."}],
		"calendar": [day],
	}
	db.story = StoryCatalog.parse(
		FileAccess.get_file_as_string(StoryCatalog.PATH), db, JSON.stringify({"entries": [mission]})
	)
	assert_empty(db.story.errors)


func test_same_seed_different_legal_written_defense_is_refused_before_first_tick() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var state := _prepare()
	if state == null:
		return
	var original := CampaignBattle.scenario(state, db)
	var reference := _start(state, original, GENERATION)
	if reference == null:
		return
	assert_eq(reference.world.siege.assault_end, CLOCK * SimWorld.TICK_RATE)
	var before := CampaignCodec.encode(state)
	for change: String in ["clock", "goal", "marches", "omitted"]:
		var other := CampaignBattle.scenario(state, db)
		var setup: Dictionary = other.setup["campaign"]
		var script: Dictionary = setup[ScriptedBattle.KEY]
		match change:
			"clock":
				setup["clock"] = CLOCK + 1
			"goal":
				script["goal"] = "rout"
			"marches":
				script["marches"] = [[55, "north", "militia", 1]]
			"omitted":
				setup.erase(ScriptedBattle.KEY)
		assert_eq(other.rng_seed, original.rng_seed)
		var world := BattleSetup.from_replay(db, other)
		assert_false(world.has_meta(ScriptedBattle.INVALID), change)
		var runner := SimRunner.new(world, false)
		assert_false(runner.begin_defense(state, GENERATION + 1), change)
		assert_true(SiegeRefusal.text().contains("written battle"), change)
		assert_eq(world.tick, 0)
		assert_eq(world.cpp_generation, 0, change)
	assert_eq(CampaignCodec.encode(state), before)


func test_written_receipt_uses_launched_objective_not_edited_calendar() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var original := _prepare()
	var changed := _prepare()
	if original == null or changed == null:
		return
	var a := _start(original, CampaignBattle.scenario(original, db), GENERATION)
	var b := _start(changed, CampaignBattle.scenario(changed, db), GENERATION + 1)
	if a == null or b == null or not _finish(a) or not _finish(b):
		return
	assert_eq(a.world.tick, CLOCK * SimWorld.TICK_RATE)
	assert_eq(a.world.tick, b.world.tick)
	assert_eq(a.world.checksum(), b.world.checksum())
	# The active battle has already won a hold. A future calendar row now asks for a rout.
	var other := _terms()
	other["goal"] = "rout"
	other["clock"] = CLOCK + 10
	db.story.nodes[MISSION]["calendar"] = [other]
	SceneCalendar.bind(changed, db.story)
	assert_true(SceneCalendar.errand(changed))
	assert_true(_settle(original, a))
	assert_true(_settle(changed, b))
	assert_eq(original.scene_end, "held")
	assert_eq(changed.scene_end, "held")
	assert_eq(changed.phase, CampaignState.Phase.VICTORY)
	assert_true(
		CampaignCodec.encode(original) == CampaignCodec.encode(changed),
		"the changed goal does not alter the signed campaign result"
	)
	assert_empty(changed.audit())
	var once := CampaignCodec.encode(changed)
	assert_false(b.live.settle(changed, b.world), "the same receipt cannot apply twice")
	assert_eq(CampaignCodec.encode(changed), once)


func test_unchanged_written_battle_round_trips_signed_continue_and_exact_proof() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var state := _prepare()
	if state == null:
		return
	var replay := CampaignBattle.scenario(state, db)
	var runner := _start(state, replay, GENERATION)
	if runner == null:
		return
	runner.start(SAVED_AT)
	runner.collect()
	assert_eq(runner.world.cpp_ticks, SAVED_AT)
	var path := "user://written-encounter-test-save.json"
	assert_eq(BattleSave.write(runner.world, replay, 2, CampaignCodec.encode(state), "", path), OK)
	var save := BattleSave.read(path)
	BattleSave.remove(path)
	if save == null:
		fail("the signed fixture must reopen")
		return
	var restored := CampaignCodec.decode(save.campaign, db, true)
	if restored == null:
		fail("the signed campaign must reopen")
		return
	var resume := _start(restored, save.replay, GENERATION + 1)
	if resume == null:
		return
	assert_true(resume.live.restore(resume.world, save.tick, save.replay.commands, save.checksum))
	assert_eq(Proof.claim(resume.world), Proof.claim(runner.world))
	assert_eq(resume.world.cpp_ticks, SAVED_AT)
	assert_true(resume.live.stopped.is_empty())


func _prepare() -> CampaignState:
	var state := StoryProfile.new().prepare(db, MISSION)
	if state == null or not CampaignBattle.begin(state, false):
		fail("the validated fixture must start via the campaign")
		return null
	return state


func _start(state: CampaignState, replay: Replay, generation: int) -> SimRunner:
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, generation):
		fail("the C++ owner must start: %s" % SimRoute.refusal(world, true))
		return null
	return runner


func _terms() -> Dictionary:
	var calendar: Array = db.story.nodes[MISSION]["calendar"]
	return (calendar[0] as Dictionary).duplicate(true)


func _finish(runner: SimRunner) -> bool:
	var end := CLOCK * SimWorld.TICK_RATE
	while runner.world.tick < end and runner.live.winner == SimWorld.NO_WINNER:
		runner.start(mini(100, end - runner.world.tick))
		runner.collect()
		if runner.last_tick_count == 0 or not runner.live.stopped.is_empty():
			fail("native tick failed: %s" % runner.live.stopped)
			return false
	assert_eq(runner.live.winner, 0, "the keep holds")
	assert_eq(runner.world.cpp_ticks, runner.world.tick)
	return runner.live.winner == 0


func _settle(state: CampaignState, runner: SimRunner) -> bool:
	var campaign := CampaignFlow.new()
	campaign.db = db
	campaign.state = state
	return campaign.process(runner.world, null, runner.live)
