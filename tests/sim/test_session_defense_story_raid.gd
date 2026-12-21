extends TestCase
## A story raid on an even night comes without the night-raid oath (CampaignBattle.raid_due):
## Salt Road's night after a held second day. The owner used to refuse it at tick 0 because
## the raid admission asked for exactly that oath; the oath only schedules raids.
const Play = preload("res://tools/act1_play.gd")
const FIXTURE := "res://tests/sim/fixtures/salt_road_d2_night.json"

const DefenseBot = preload("res://tools/act1_defense_bot.gd")
const NIGHT := AssaultDirector.Oath.NIGHT_RAIDS
const SALT := "salt_road"
const TEST_GEN := 62481


# Capture the normal bridge's own packed header. Direct owner negatives below
# must not pass just because GDScript already rejects these oath choices.
class DefensePacket:
	extends RefCounted
	var args: Array = []

	func bootstrap(...values: Array) -> bool:
		args = values.duplicate()
		return false


func test_salt_road_second_night_raid_runs_on_cpp_to_an_outcome() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(FIXTURE), db, false, true)
	if state == null:
		fail("Salt Road's second night checkpoint must load")
		return
	assert_eq(state.oaths & AssaultDirector.Oath.NIGHT_RAIDS, 0, "a story raid, not the oath's")
	assert_true(CampaignBattle.raid_due(state))
	var scene := Play.Scene.new()
	var result := Play.new(db)._battle(state, true, scene)
	assert_true(result.is_empty() or result == Play.LOST, "the raid has a C++ outcome: %s" % result)
	assert_eq(scene.battles, 1, "the owner played, replayed and settled the raid")


func _salt_dawn(db: GameDB) -> CampaignState:
	var story := Play.new(db)._story_from_predecessor(SALT)
	var state := story.prepare(db, SALT)
	if state != null:
		DefenseBot.CampaignDay.prepare(db, state)
	return state


func _recruit_header(world: SimWorld, day: int, oath: int) -> void:
	assert_eq(world.commander.camp_day, day)
	assert_eq(world.commander.difficulty, AssaultDirector.Difficulty.RECRUIT)
	assert_true(world.opening == null, "the Salt escort belongs to its last day")
	var header := SiegeSession.Defense.encode(world)
	var mode := (
		2 + (SiegeSession.Defense.Town.YARD_MODE if SiegeSession.Defense.Town.first(world) else 0)
	)
	assert_eq(header.slice(0, 5), PackedFloat64Array([mode, day, 0, oath, 0]))


func test_salt_night_oath_preserves_daylight_and_schedules_the_raid() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var ordinary := _salt_dawn(db)
	if ordinary == null:
		fail("the authored Salt Road morning must load")
		return
	var oath := CampaignCodec.decode(CampaignCodec.encode(ordinary), db)
	if oath == null:
		fail("the ordinary prepared dawn must reopen")
		return
	oath.oaths = NIGHT
	var play := Play.new(db)
	var usual := Play.Scene.new()
	var sworn := Play.Scene.new()
	for state: CampaignState in [ordinary, oath]:
		var daylight := CampaignBattle.scenario(state, db)
		assert_eq(daylight.rng_seed, 1337)
		_recruit_header(BattleSetup.from_replay(db, daylight), 1, state.oaths)
		var counts := usual if state == ordinary else sworn
		var result := play._battle(state, false, counts)
		if not result.is_empty():
			fail("Salt d1 oath=%d did not hold natively: %s" % [state.oaths, result])
			return
		assert_eq(counts.battles, 1, "the day replayed and settled on C++")
		assert_eq(state.phase, CampaignState.Phase.NIGHT)
		assert_true(state.audit().is_empty())
	assert_false(CampaignBattle.raid_due(ordinary), "an odd night without the oath")
	assert_true(CampaignBattle.raid_due(oath), "the same odd night is owed with the oath")
	if CampaignBattle.raid_due(oath):
		var raid := play._battle(oath, true, sworn)
		assert_true(
			raid.is_empty() or raid == Play.LOST, "the owed raid has a C++ outcome: " + raid
		)
		assert_eq(sworn.battles, 2, "the C++ raid replayed and settled its battle")
		assert_true(oath.raided)
		assert_false(CampaignBattle.raid_due(oath), "do not schedule the same raid twice")
		assert_true(oath.audit().is_empty())

	_check_second_morning(db, ordinary)


func _check_second_morning(db: GameDB, ordinary: CampaignState) -> void:
	# Compare admission from one genuinely earned *same* second morning.
	# The oath's real night above can win or lose without fabricating a d2 result.
	if not ordinary.advance():
		fail("the real held no-oath d1 did not advance")
		return
	assert_eq(ordinary.day, 2)
	DefenseBot.CampaignDay.prepare(db, ordinary)
	var dawn := CampaignCodec.encode(ordinary)
	for mask: int in [0, NIGHT]:
		var state := CampaignCodec.decode(dawn, db)
		if state == null:
			fail("the earned second morning did not reopen")
			return
		# Vary only this documented option on the replayed test input.
		state.oaths = mask
		if not CampaignBattle.begin(state, false):
			fail("the earned second morning did not start")
			return
		var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
		_recruit_header(world, 2, mask)
		var runner := SimRunner.new(world, false)
		if not runner.begin_defense(state, TEST_GEN + mask):
			fail("Salt d2 oath=%d was refused before C++ tick 1" % mask)
			return
		runner.start(100)
		runner.collect()
		assert_eq(world.tick, 100)
		assert_eq(world.cpp_ticks, world.tick)
		assert_eq(world.cpp_generation, TEST_GEN + mask)
		assert_false(world.cpp_failed)
		assert_true(world.validate().is_empty())


func test_salt_recruit_packet_rejects_unrelated_oath_bits() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _salt_dawn(db)
	if state == null or not CampaignBattle.begin(state, false):
		fail("the plain Salt defense must begin")
		return
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var setup := SiegeSession.Defense.configuration(world, true)
	var sample := SiegeSession.Ring.fresh(db, world.rng_seed, world.army_balance, setup)
	if setup.is_empty() or sample == null:
		fail("the authentic plain defense must produce a native plan")
		return
	sample.attacker_controlled = false
	sample.siege_tuning = world.siege_tuning
	sample.castle_balance = world.castle_balance
	sample.siege.tower_rate = world.siege.tower_rate
	var data := SiegeSession.Roster.capture(world, sample)
	if data.is_empty():
		fail("the authentic defense roster must serialize")
		return
	data["wave_templates"] = preload("res://src/sim/siege/siege_session_director.gd").roster(
		world, sample, data.roster as Array
	)
	var capture := DefensePacket.new()
	SiegeSession._launch(capture, sample, TEST_GEN, world.siege.assault_end, setup, data, world)
	if capture.args.size() != 15:
		fail("the authentic native bootstrap was not reached")
		return
	for mask: int in [0, NIGHT, 1, 3, 4, 5, 6, 7, 8]:
		var args := capture.args.duplicate()
		var defense := (args[-1] as PackedFloat64Array).duplicate()
		defense[3] = mask
		args[-1] = defense
		var owner := SiegeSession._open()
		if owner == null:
			fail("no matching C++ owner")
			return
		var admitted := DataConvert.to_bool(owner.callv(&"bootstrap", args))
		assert_eq(admitted, mask == 0 or mask == NIGHT, "mode-2 oath mask %d" % mask)
