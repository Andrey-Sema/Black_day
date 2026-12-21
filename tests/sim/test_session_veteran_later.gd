extends TestCase
## A veteran's later morning on the C++ owner (version 47): Pale Bridge's second day carries
## yesterday's intel, the enemy camp, an unarmed barn and a gate whose mechanism the traitors
## broke on day one (SiegeIncidents.gate_broken: the leaves stay open). Before, the day was
## refused at tick 0 (_day_camp: d.difficulty) and went to the GDScript path.
const FIXTURE := "res://tests/sim/fixtures/pale_bridge_d2_veteran.json"
## Bellfoundry's second morning: escalation 6 without barn gold. The owner rolls its officer
## but a later veteran morning has no officer contract, so none takes the field.
const BELL := "res://tests/sim/fixtures/bellfoundry_d2_veteran.json"
## Pale Bridge's second night: a veteran raid (NightRaid with a second front on another east
## lane: an escort and a flank rider or crossbowmen). Before, `_night: d.difficulty` refused it.
const RAID := "res://tests/sim/fixtures/pale_bridge_d2_veteran_raid.json"
const DefenseBot = preload("res://tools/act1_defense_bot.gd")
const Play = preload("res://tools/act1_play.gd")
const NIGHT := AssaultDirector.Oath.NIGHT_RAIDS


func test_pale_bridge_second_veteran_morning_runs_on_cpp() -> void:
	_play(FIXTURE)


func test_bellfoundry_second_veteran_morning_runs_on_cpp() -> void:
	_play(BELL)


func _play(path: String) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(path), db, false, true)
	if state == null:
		fail("%s must load" % path)
		return
	var broken := state.gate_broken
	DefenseBot.CampaignDay.prepare(db, state)
	# The bot mends the mechanism; a player who does not keeps the gate open (left_open).
	state.gate_broken = broken
	if not CampaignBattle.begin(state, false):
		fail("the campaign begins the day")
		return
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var d := w.commander
	assert_eq(d.camp_day, 2)
	assert_eq(d.difficulty, AssaultDirector.Difficulty.VETERAN)
	assert_true(d.intel != null, "yesterday's intel")
	var gate := w.siege.fortress.segments[w.siege.fortress.gate_index]
	if w.siege.incidents.gate_broken:
		assert_true(gate.hp == 0 or gate.passable(), "the broken gate stands open")
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, 1):
		fail("the owner admits the veteran morning: %s" % SimRoute.refusal(w, true))
		return
	var limit := w.siege.assault_end + 120 * SimWorld.TICK_RATE
	while runner.live.winner == SimWorld.NO_WINNER and w.tick < limit:
		runner.start(100)
		runner.collect()
		if runner.last_tick_count == 0 or not runner.live.stopped.is_empty() or w.cpp_failed:
			fail("the day stopped at %d: %s" % [w.tick, runner.live.stopped])
			return
	assert_true(runner.live.winner in [0, 1], "the veteran day has a C++ outcome")
	assert_eq(w.cpp_ticks, w.tick)
	assert_empty(w.validate())


func test_pale_bridge_veteran_raid_runs_on_cpp() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(RAID), db, false, true)
	if state == null:
		fail("Pale Bridge's second night must load")
		return
	assert_true(CampaignBattle.raid_due(state))
	if not CampaignBattle.begin(state, true):
		fail("the campaign begins the raid")
		return
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_eq(w.commander.difficulty, AssaultDirector.Difficulty.VETERAN)
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, 1):
		fail("the owner admits the veteran raid: %s" % SimRoute.refusal(w, true))
		return
	var lanes := {}
	var limit := w.siege.assault_end + 120 * SimWorld.TICK_RATE
	while runner.live.winner == SimWorld.NO_WINNER and w.tick < limit:
		runner.start(100)
		runner.collect()
		if runner.last_tick_count == 0 or not runner.live.stopped.is_empty() or w.cpp_failed:
			fail("the raid stopped at %d: %s" % [w.tick, runner.live.stopped])
			return
		if w.tick == 300:
			for squad in w.squads:
				if squad.team == 1 and not squad.members.is_empty():
					var lane := w.siege.fortress.section_at(squad.anchor.y)
					if lane != null:
						lanes[lane.index] = true
	assert_true(lanes.size() >= 2, "the raid comes at two lanes")
	assert_true(runner.live.winner in [0, 1], "the raid has a C++ outcome")
	assert_eq(w.cpp_ticks, w.tick)
	assert_empty(w.validate())


func test_bellfoundry_night_oath_schedules_the_first_owed_raid() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var story := Play.new(db)._story_from_predecessor("bellfoundry")
	var state := story.prepare(db, "bellfoundry")
	if state == null:
		fail("Bellfoundry's authored dawn must load")
		return
	assert_eq(state.day, 1)
	assert_eq(state.oaths, 0)
	StoryBot.prepare(db, state)
	if not _oath_outcome(db, state, false):
		return
	if state.phase != CampaignState.Phase.NIGHT:
		fail("the prepared first day must be held before the oath can schedule a raid")
		return
	var baseline := CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	if baseline == null:
		fail("the actual second phase must reopen from its signed checkpoint")
		return
	assert_eq(baseline.oaths, NIGHT, "the native receipt retains the campaign oath")
	baseline.oaths = 0
	assert_false(CampaignBattle.raid_due(baseline), "the first night is ordinarily quiet")
	assert_true(CampaignBattle.raid_due(state), "the same first night is owed with the oath")


func test_pale_bridge_second_veteran_day_with_night_oath() -> void:
	_oath_morning(FIXTURE)


func test_bellfoundry_second_veteran_day_with_night_oath() -> void:
	_oath_morning(BELL)


func _oath_morning(path: String) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(path), db, false, true)
	if state == null:
		fail("%s must load" % path)
		return
	var broken := state.gate_broken
	DefenseBot.CampaignDay.prepare(db, state)
	state.gate_broken = broken
	assert_eq(state.day, 2)
	_oath_outcome(db, state, false)


func test_pale_bridge_night_oath_replays_and_settles_existing_veteran_raid() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(RAID), db, false, true)
	if state == null:
		fail("Pale Bridge's authentic second night must load")
		return
	assert_true(CampaignBattle.raid_due(state), "the original even night is also owed")
	if _oath_outcome(db, state, true):
		assert_true(state.raided)
		assert_false(CampaignBattle.raid_due(state), "the same raid must not be owed again")


func _oath_outcome(db: GameDB, state: CampaignState, raid: bool) -> bool:
	assert_eq(state.oaths, 0)
	state.oaths = NIGHT
	var scene := Play.Scene.new()
	var result := Play.new(db)._battle(state, raid, scene)
	if not result.is_empty() and result != Play.LOST:
		fail("%s d%d oath=%d raid=%s: %s" % [state.story_id, state.day, state.oaths, raid, result])
		return false
	assert_eq(scene.battles, 1, "every tick ran on the C++ owner; replay/validate/receipt passed")
	assert_empty(state.audit())
	return true


func test_plain_veteran_day_does_not_admit_other_oaths() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var story := Play.new(db)._story_from_predecessor("bellfoundry")
	var state := story.prepare(db, "bellfoundry")
	if state == null:
		fail("Bellfoundry's authored dawn must load")
		return
	StoryBot.prepare(db, state)
	for mask: int in [0, NIGHT, 1, 3, 4, 5, 6, 7]:
		state.oaths = mask
		var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
		assert_eq(world.commander.difficulty, AssaultDirector.Difficulty.VETERAN)
		assert_eq(
			SiegeSession.Defense._veteran(world),
			mask == 0 or mask == NIGHT,
			"plain veteran daylight mask %d" % mask
		)
