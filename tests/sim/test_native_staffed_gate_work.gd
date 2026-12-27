extends TestCase
## Authority and archive controls for the optional staffed-side-gate work contract.
const FixtureRules = preload("res://tests/sim/test_native_side_gate_interlock.gd")
const Orders = preload("res://src/core/siege_live_orders.gd")
const GEN := 178459
const GATE := 89


class Day:
	var db: GameDB
	var state: CampaignState
	var sapper: int


# gdlint: disable=max-returns
func _begin(crew: bool) -> Day:
	var setup := Day.new()
	setup.db = FixtureRules._fixture(7, true)
	var state := StoryProfile.new().prepare(setup.db, FixtureRules.SCENE)
	if state == null:
		fail("The fixed defense did not prepare")
		return null
	for name: String in ["house", "market", "smithy"]:
		if not state.build(setup.db, name).is_empty():
			fail("Fixed paid building refused: " + name)
			return null
	if crew and not CampaignSmithy.crew(state, 1).is_empty():
		fail("Fixed forge crew refused")
		return null
	assert_eq(CampaignSmithy.staffed(state), crew)
	assert_eq(Settlement.quarry_workers(state), 0)
	var fort := CampaignFort.saved_battle(setup.db, state.fort).fortress
	var gate := fort.segment(GATE)
	assert_eq(fort.outward(gate), Vector2.DOWN)
	(state.fort["perimeter"] as Array)[GATE - fort.segments.size()] = 0
	setup.sapper = DataConvert.to_int(state.roster[1]["id"])
	var foot := WallGarrison.foot(fort, gate, 15.0).round()
	assert_eq(CampaignDeployment.post_line(state, setup.db, [setup.sapper], foot, foot), "")
	assert_empty(state.audit())
	if not CampaignBattle.begin(state, false):
		fail("Fixed daylight refused")
		return null
	setup.state = state
	return setup


func test_unmarked_active_archive_keeps_its_workless_owner() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var setup := _begin(true)
	if setup == null:
		return
	# Model the optional field having been absent in an already-started save.
	setup.state.battle_staffed_gate_work = false
	var saved := CampaignCodec.encode(setup.state)
	var decoded := CampaignCodec.decode(saved, setup.db, true, true)
	if decoded == null:
		fail(CampaignCodec.trouble)
		return
	assert_eq(CampaignCodec.encode(decoded), saved)
	assert_false(decoded.battle_staffed_gate_work)
	var replay := CampaignBattle.scenario(decoded, setup.db)
	assert_false((replay.setup["campaign"] as Dictionary).has(BattleSupplies.STAFFED_GATE_WORK))
	var w := BattleSetup.from_replay(setup.db, replay)
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(decoded, GEN):
		fail(SiegeRefusal.text())
		return
	var id := DataConvert.to_int(w.supplies.deployment.get(setup.sapper, -1))
	var repair := SiegeCommand.create(1, SiegeCommand.Action.REPAIR, GATE, [id])
	assert_eq(repair.validate(w), "", "the valid GDScript action is unchanged")
	_assert_native_refusal(runner, id)


func test_unstaffed_day_cannot_claim_the_signed_work_flag() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var setup := _begin(false)
	if setup == null:
		return
	assert_false(setup.state.battle_staffed_gate_work)
	var replay := CampaignBattle.scenario(setup.state, setup.db)
	var w := BattleSetup.from_replay(setup.db, replay)
	var r := SimRunner.new(w, false)
	if not r.begin_defense(setup.state, GEN):
		fail(SiegeRefusal.text())
		return
	var id := DataConvert.to_int(w.supplies.deployment.get(setup.sapper, -1))
	_assert_native_refusal(r, id)
	# A structurally signed, but unsupported authoring claim does not read.
	setup.state.battle_staffed_gate_work = true
	var made := CampaignCodec.encode(setup.state)
	assert_true(CampaignCodec.decode(made, setup.db, true, true) == null)
	assert_true(CampaignCodec.trouble.contains("staffed gate work"))


func test_replay_marker_must_match_the_started_campaign() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var setup := _begin(true)
	if setup == null:
		return
	assert_true(setup.state.battle_staffed_gate_work)
	var saved := CampaignCodec.encode(setup.state)
	var restored := CampaignCodec.decode(saved, setup.db, true, true)
	if restored == null:
		fail(CampaignCodec.trouble)
		return
	assert_true(restored.battle_staffed_gate_work)
	for absent: bool in [true, false]:
		var replay := CampaignBattle.scenario(restored, setup.db)
		var stocks: Dictionary = replay.setup["campaign"]
		assert_eq(stocks.get(BattleSupplies.STAFFED_GATE_WORK), true)
		if absent:
			stocks.erase(BattleSupplies.STAFFED_GATE_WORK)
		else:
			stocks[BattleSupplies.STAFFED_GATE_WORK] = false
		var w := BattleSetup.from_replay(setup.db, replay)
		var r := SimRunner.new(w, false)
		assert_false(r.begin_defense(restored, GEN))
		assert_true(SiegeRefusal.text().contains("authored format"))
		assert_eq(w.cpp_generation, 0)
		assert_true(r.live == null)


func _assert_native_refusal(r: SimRunner, id: int) -> void:
	var owner := r.live.owner
	var saved := owner.snapshot()
	var accepted := DataConvert.to_bool(
		owner._native.call(
			&"accepts", owner._generation, 1, PackedInt64Array([Orders.SAPPER_REPAIR, id, GATE, 0])
		)
	)
	assert_false(accepted, "the C++ owner may not rebuild a workless ruin")
	assert_eq(owner.snapshot(), saved)
	r.start(1)
	r.collect()
	assert_eq(r.world.tick, 1)
	assert_eq(r.world.cpp_ticks, 1)
	assert_eq(r.world.siege.fortress.segment(GATE).hp, 0)
