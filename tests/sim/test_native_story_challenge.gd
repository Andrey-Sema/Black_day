extends TestCase
## Published Story choices change the purse and time, not the native authority.
const DefenseBot = preload("res://tools/act1_defense_bot.gd")
const NativeReplay = preload("res://tools/act1_defense_replay.gd")
const Town = preload("res://src/sim/siege/siege_session_town.gd")

const LINDEN_D5 := "res://tests/sim/fixtures/linden_gate_d5_ledger_earned.json"
const FLANK_KINDS := {3: &"rondashier", 4: &"crossbowman"}


func test_paid_story_raven_admits_and_replays_after_first_wave() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	db.rules.director.siege_seconds = 0  # timed by the older term (test_siege_clock has the new one)
	var plain := StoryProfile.new().prepare(db, db.story.start)
	var story := StoryProfile.new().prepare(db, db.story.start)
	story.challenge = -1
	DefenseBot.CampaignDay.prepare(db, plain)
	DefenseBot.CampaignDay.prepare(db, story)
	var state := CampaignCodec.decode(CampaignCodec.encode(story), db, false, true)
	if (
		state == null
		or not CampaignBattle.begin(plain, false)
		or not CampaignBattle.begin(state, false)
	):
		fail("Both signed paid mornings must launch")
		return
	var baseline := BattleSetup.from_replay(db, CampaignBattle.scenario(plain, db))
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	assert_false(world.siege.works.buildings.is_empty())
	assert_eq(world.commander.difficulty, AssaultDirector.Difficulty.RECRUIT)
	assert_eq(world.commander.oaths, baseline.commander.oaths)
	assert_eq(world.commander.wave_count, baseline.commander.wave_count)
	assert_true(world.commander.budget < baseline.commander.budget)
	assert_true(world.siege.assault_end < baseline.siege.assault_end)
	assert_true(Town.challenge_fits(state, world))
	state.challenge = 1
	assert_false(Town.challenge_fits(state, world), "Unsupported Hard stays closed")
	state.challenge = -1
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, 17110):
		fail("The prepared Story campaign must admit its first native wave")
		return
	var target := world.commander.next_wave + 2
	while world.tick < target and runner.live.stopped.is_empty():
		runner.start(mini(80, target - world.tick))
		runner.collect()
		if runner.last_tick_count <= 0:
			break
	assert_eq(world.tick, target)
	assert_eq(world.cpp_ticks, target)
	var enemy_deployed := world.squads.any(func(s: SimSquad) -> bool: return s.team == 1)
	assert_true(enemy_deployed, "The native owner must deploy enemies")
	assert_empty(world.validate())
	assert_eq(NativeReplay.verify(state, replay, world, 17111), "")


func test_raven_two_fronts_does_not_mint_an_unaffordable_pack() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := StoryProfile.new().prepare(db, db.story.start)
	state.enemy_tactics = 1  # Case 6's unchanged Adaptive option.
	state.oaths |= AssaultDirector.Oath.DOUBLE_FRONT
	DefenseBot.CampaignDay.prepare(db, state)
	_compare_first_two_front_wave(db, state, 3, 0)


func test_linden_late_recruit_pays_for_two_squads_on_the_alternate_front() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(LINDEN_D5), db, false, true)
	if state == null:
		fail("The exact earned Linden dawn must load")
		return
	assert_eq(state.day, 5)
	assert_eq(state.oaths, 0)
	assert_eq(state.enemy_tactics, 0)
	# Only the documented option varies; the earned stocks, roster and walls remain.
	state.oaths |= AssaultDirector.Oath.DOUBLE_FRONT
	_compare_first_two_front_wave(db, state, 1, 2)


func _compare_first_two_front_wave(
	db: GameDB, state: CampaignState, mask: int, paid_count: int
) -> void:
	assert_empty(state.audit())
	if not CampaignBattle.begin(state, false):
		fail("The legal prepared defense should start")
		return
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var reference := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	var oracle := SimRunner.new(reference, false)
	assert_eq(world.commander.oaths, mask)
	if not runner.begin_defense(state, 17113):
		fail("The supported Recruit oath combination must admit")
		return
	var trace: PackedInt64Array = runner.live.owner.frame().get("first_wave", PackedInt64Array())
	var at := world.commander.next_wave + 1
	oracle.start(at)
	oracle.collect()
	runner.start(at)
	runner.collect()
	assert_true(runner.live.stopped.is_empty(), runner.live.stopped)
	assert_eq(world.cpp_ticks, at)
	assert_eq(world.commander.waves, 1)
	assert_eq(world.commander.main_section, reference.commander.main_section)
	assert_eq(world.commander.spent, reference.commander.spent)
	var expected := _oracle_flank(reference)
	var actual := _trace_flank(world, trace)
	assert_eq(expected.size(), paid_count, "The oracle must buy exactly the funded pack")
	assert_eq(actual.size(), paid_count, "The authoritative plan must retain the same pack")
	for squad in expected:
		_check_spawn(world, squad, actual)
	assert_empty(world.validate())
	assert_eq(NativeReplay.verify(state, replay, world, 17114), "")


func _is_secondary(fort: SiegeFortress, main: int, lane: int) -> bool:
	return (
		lane >= 0
		and lane < fort.segments.size()
		and lane != main
		and not fort.west_section(lane)
		and (
			absf(fort.segments[lane].center() - fort.segments[main].center())
			>= AssaultDirector.MIN_FRONT_SEPARATION
		)
	)


func _oracle_flank(world: SimWorld) -> Array[SimSquad]:
	var result: Array[SimSquad] = []
	var main := world.commander.main_section
	for s in world.squads:
		if (
			s.team == 1
			and s.def.id in FLANK_KINDS.values()
			and _is_secondary(world.siege.fortress, main, s.assault_lane)
		):
			result.append(s)
	return result


func _trace_flank(world: SimWorld, trace: PackedInt64Array) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if trace.size() < 11 or trace[9] < 0 or 10 + trace[9] >= trace.size():
		fail("Missing or malformed authoritative first-wave trace")
		return result
	var cursor := 10 + trace[9]
	if trace[cursor] < 0:
		fail("Invalid authoritative tent count")
		return result
	cursor += 1 + 3 * trace[cursor]
	if cursor > trace.size() or (trace.size() - cursor) % 8 != 0:
		fail("Malformed authoritative first-wave entries")
		return result
	var main := world.commander.main_section
	assert_eq(trace[3], main)
	for i in range(cursor, trace.size(), 8):
		var lane := int(trace[i + 2])
		var kind := int(trace[i + 1])
		if trace[i] != 0 or not FLANK_KINDS.has(kind):
			continue
		if not _is_secondary(world.siege.fortress, main, lane):
			continue
		var point := Vector2(_f64(trace[i + 3]), _f64(trace[i + 4]))
		result.append({"kind": FLANK_KINDS[kind], "lane": lane, "point": point})
	return result


func _f64(bits: int) -> float:
	var bytes := PackedByteArray()
	bytes.resize(8)
	bytes.encode_s64(0, bits)
	return bytes.decode_double(0)


func _check_spawn(world: SimWorld, oracle: SimSquad, trace: Array[Dictionary]) -> void:
	assert_eq(oracle.formation, FormationDef.Kind.TIGHT)
	# Ordinary presentation does not carry assault_lane. Verify authoritative route
	# and the actual born cohort, not a made-up lane value on the display mirror.
	for row in trace:
		if row.kind != oracle.def.id or row.lane != oracle.assault_lane:
			continue
		var point: Vector2 = row.point
		assert_true(point.distance_to(oracle.anchor) <= 30.0, "Paired flank spawn position")
		for squad in world.squads:
			if squad.team != 1 or squad.def.id != oracle.def.id:
				continue
			if squad.anchor.distance_to(point) <= 30.0:
				assert_eq(squad.members.size(), oracle.members.size())
				return
		fail("The listed paid cohort did not enter at its native plan position")
		return
	fail("No authoritative route for the funded oracle cohort")
