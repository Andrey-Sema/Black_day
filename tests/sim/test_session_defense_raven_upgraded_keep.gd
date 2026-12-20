extends TestCase
## The signed third morning is the original campaign, not a world built by changing its tick.

const MORNING_FIXTURE := "res://tests/sim/fixtures/raven_keep_d3_morning.json"
const Play = preload("res://tools/act1_play.gd")
const Assist = preload("res://tools/act1_bot_assist.gd")
const Checked = preload("res://src/core/siege_checked_state.gd")
const Proof = preload("res://src/core/siege_proof.gd")


func _morning(db: GameDB) -> CampaignState:
	return CampaignCodec.decode(FileAccess.get_file_as_string(MORNING_FIXTURE), db)


func test_raven_third_day_assist_upgrades_damaged_keep_and_reaches_a_native_outcome() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _morning(db)
	if state == null:
		fail("The signed third morning must load")
		return
	assert_eq(state.day, 3)
	assert_eq(DataConvert.to_int(state.fort["keep_hp"]), 109)
	assert_eq(state.building_count("castle"), 0)
	Play.DefenseBot.CampaignDay.prepare(db, state)
	var report := Assist.reinforce(db, state)
	assert_eq(report.get("castle", 0), 2, "The ordinary campaign purchases must add both ranks")
	assert_eq(DataConvert.to_int(state.fort["keep_hp"]), 1059)
	assert_eq(state.building_count("castle"), 2)
	assert_empty(state.audit())
	var player := Play.new(db)
	var result := Play.Scene.new()
	var failed := player._battle(state, false, result)
	assert_true(
		failed.is_empty() or failed == Play.LOST,
		"The upgraded keep must validate, replay and settle; instead: %s" % failed
	)
	assert_eq(result.battles, 1)
	assert_true(state.phase in [CampaignState.Phase.NIGHT, CampaignState.Phase.DEFEAT])


func test_upgraded_garrison_and_rank_two_events_come_from_the_owner() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _morning(db)
	if state == null:
		fail("The signed third morning must load")
		return
	var rank := 0
	while rank < 2:
		assert_true(
			state.build(db, "castle").is_empty(), "Pay for the next rank through the campaign"
		)
		rank += 1
	# Fixed odds are a small focused test of the existing rule. The full-day test
	# separately uses the unmodified catalogue and its actual result.
	db.rules.events.corruption_chance = 10000
	db.rules.events.vassal_chance = 0
	assert_true(CampaignBattle.begin(state, false))
	var source := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, source)
	assert_eq(world.siege.keep.level, 2)
	assert_eq(world.siege.keep.hp, 1059)
	assert_eq(world.siege.keep.max_hp, SiegeKeep.capacity(db.siege, 2))
	assert_eq(world.get_squad(1).def.id, KeepDefense.GUARD)
	assert_true(world.get_squad(1).autonomous_guard)
	assert_eq(world.get_squad(2).def.id, &"swordsman")
	var runner := SimRunner.new(world, false)
	var generation := 98138
	if not runner.begin_defense(state, generation):
		fail("The level-II garrison and event contract must be admitted")
		return
	assert_eq(runner.live.owner.snapshot(), Checked.new().capture(world, generation))
	var first := db.rules.events.corruption_period_ticks
	for expected: int in [first - 1, first, first * 2]:
		while world.tick < expected and runner.live.stopped.is_empty():
			runner.start(mini(64, expected - world.tick))
			runner.collect()
			if runner.last_tick_count == 0:
				break
		if not runner.live.stopped.is_empty():
			fail(runner.live.stopped)
			return
		assert_eq(world.cpp_ticks, expected)
		assert_eq(world.siege.castle_events.record.gold_day, 0 if expected < first else state.day)
		assert_empty(world.validate())
	var gained := world.siege.castle_events.corruption_gold
	assert_true(gained >= db.rules.events.corruption_gold_min)
	assert_true(gained <= db.rules.events.corruption_gold_max)
	var checksum := Proof.claim(world)
	assert_false(checksum.is_empty())
	var replay := SimRunner.new(BattleSetup.from_replay(db, source), false)
	if not replay.begin_defense(state, generation + 1):
		fail("The event battle must also start on a new owner")
		return
	assert_true(replay.live.restore(replay.world, world.tick, [], checksum))
	assert_eq(replay.world.siege.castle_events.corruption_gold, gained)
