extends TestCase

const Invariants = preload("res://tools/act1_invariants.gd")
const PROBE = Invariants.NativeProbe


class Sample:
	var campaign: CampaignState
	var world: SimWorld


func _first_raven(prepared: bool = false) -> Sample:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var story := StoryProfile.new()
	var campaign := story.prepare(db, "raven_keep")
	if campaign == null:
		fail("the authored Raven Keep campaign must prepare")
		return null
	if prepared:
		var opening_gold := campaign.gold
		StoryBot.prepare(db, campaign)
		assert_true(campaign.gold < opening_gold, "the real morning bot must spend gold")
		assert_empty(campaign.audit())
	if not CampaignBattle.begin(campaign, false):
		fail("the authored first daylight battle must start")
		return null
	var sample := Sample.new()
	sample.campaign = campaign
	sample.world = BattleSetup.from_replay(db, CampaignBattle.scenario(campaign, db))
	return sample


func test_raven_invariants_observe_consecutive_real_native_ticks() -> void:
	_check_raven_native(false)


func test_raven_morning_invariants_observe_consecutive_real_native_ticks() -> void:
	_check_raven_native(true)


func _check_raven_native(prepared: bool) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var sample := _first_raven(prepared)
	if sample == null:
		return
	var runner := SimRunner.new(sample.world, false)
	if not runner.begin_defense(sample.campaign, 44416):
		fail("the authored Raven Keep battle was not admitted")
		return
	var probe := PROBE.new()
	assert_empty(probe.begin(runner, sample.campaign))
	for _index in 8:
		runner.start(1)
		runner.collect()
		assert_empty(probe.tick())
	assert_eq(sample.world.tick, 8)
	assert_eq(sample.world.cpp_ticks, 8)
	assert_eq(sample.world.cpp_generation, 44416)
	assert_false(sample.world.cpp_failed)


func test_wall_and_water_overlap_ignore_passages_and_elevated_bodies() -> void:
	var sample := _first_raven()
	if sample == null:
		return
	var world := sample.world
	var fort := world.siege.fortress
	var gate := fort.segments[fort.gate_index]
	var body := SimUnit.new(-1, world.db.get_unit(&"archer"), 0, fort.center(gate))
	gate.leaves_open = false
	assert_true(PROBE.ground_overlap(world, body).contains("front curtain"))
	gate.leaves_open = true
	gate.grate_raised = true
	assert_eq(PROBE.ground_overlap(world, body), "", "the middle of an open arch is legal")
	gate.hp = 0
	assert_eq(PROBE.ground_overlap(world, body), "", "a breach is not solid masonry")
	world.siege = null  # separate water geometry fixture without adjacent masonry
	world.water = FrontWater.new(world.bounds)
	world.water.add_band(1000.0, 1050.0, 1000.0, 100.0)
	body.pos = Vector2(1025.0, 800.0)
	assert_eq(PROBE.ground_overlap(world, body), "overlaps blocked water")
	body.pos.y = 1000.0
	assert_eq(PROBE.ground_overlap(world, body), "", "a ford is not blocked water")
	body.pos.y = 800.0
	body.z = 20.0
	body.rampart_slot = body.pos
	assert_eq(PROBE.ground_overlap(world, body), "", "an elevated garrison is not on the ground")


func test_stuck_watch_requires_sustained_explicit_unengaged_travel() -> void:
	var sample := _first_raven()
	if sample == null:
		return
	var world := sample.world
	var squad := world.get_squad(1)
	squad.autonomous_guard = false
	squad.order = SimSquad.Order.MOVE
	squad.mode = SimSquad.Mode.ADVANCE
	squad.wall_section = -1
	squad.order_point = squad.anchor + Vector2.LEFT * 120.0
	var probe := PROBE.new(3)
	for tick in range(1, 4):
		world.tick = tick
		assert_empty(probe.travel_issues(world))
	world.tick = 4
	assert_eq(probe.travel_issues(world).size(), 1)
	squad.members[0].engaged_ticks = 2
	world.tick = 5
	assert_empty(probe.travel_issues(world), "melee engagement interrupts the watch")
	squad.members[0].engaged_ticks = 0
	squad.mode = SimSquad.Mode.HOLD
	world.tick = 6
	assert_empty(probe.travel_issues(world), "a waiting formation has no active travel")
	squad.mode = SimSquad.Mode.ADVANCE
	for tick in range(7, 13):
		world.tick = tick
		squad.anchor += Vector2.LEFT * SquadAI.STALL_PROGRESS
		assert_empty(probe.travel_issues(world), "ordinary advance is not a stuck order")


func test_health_ledger_and_opening_checks_detect_concrete_not_assumed_errors() -> void:
	var sample := _first_raven()
	if sample == null:
		return
	var campaign := sample.campaign
	var world := sample.world
	campaign.earn("treasury", 16)
	campaign.pay("hire", 8)
	assert_empty(campaign.audit())
	campaign.gold += 1
	assert_false(campaign.audit().is_empty(), "real ledger must catch an unrecorded credit")
	world.units[0].hp = -1
	assert_false(world.validate().is_empty(), "project validator catches negative actor HP")
	world.siege.keep.hp = -1
	assert_true("keep has negative HP" in PROBE._extra_health(world.siege))
	assert_eq(PROBE.opening_outcome(world, {"tick": 0, "winner": SimWorld.NO_WINNER}), "")
	assert_true(PROBE.opening_outcome(world, {"tick": 0, "winner": 0}).contains("before the first"))
	world.tick = 1
	assert_eq(
		PROBE.opening_outcome(world, {"tick": 0, "winner": 0}),
		"",
		"an actual first tick can decide a fight"
	)
