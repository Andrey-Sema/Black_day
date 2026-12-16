extends TestCase
## A second legal morning path: crew the forge, repair the gate and enter
## defense with three destructible buildings. The paired replay uses no C++.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const GEN := 12043


# Use the same first day and raid checked against GDScript in the first
# defense suite, not a fabricated economy, edited save or a second ruleset.
func _morning(db: GameDB) -> StoryProfile:
	var story := StoryProfile.new()
	var state := story.prepare(db, "raven_keep")
	for raid: bool in [false, true]:
		var trial := Day.new()
		var generation := GEN + int(raid)
		if not CampaignBattle.begin(state, raid) or not trial.begin(state, db, generation):
			return null
		var duration := 3257 if raid else 6285
		for i in duration:
			if not trial.session.step():
				return null
		if not trial.settle(state, generation):
			return null
	if not state.advance() or state.day != 2:
		return null
	return story


func _buy(db: GameDB, state: CampaignState, mixed: bool) -> void:
	assert_eq(state.gold, 5621)
	assert_false(CampaignSmithy.staffed(state))
	assert_eq(state.build(db, "house"), "")
	assert_eq(state.reserve, 6)
	assert_eq(state.build(db, "smithy"), "")
	assert_eq(state.build(db, "market"), "")
	assert_eq(state.gold, 5126)
	assert_eq(CampaignSmithy.crew(state, 1), "")
	assert_eq(state.reserve, 5)
	assert_true(CampaignSmithy.staffed(state))
	CampaignFort.repair_all(state, db)
	assert_eq(state.gold, 1535)
	for i in 4:
		var kind := &"militia" if mixed and i < 2 else &"archer"
		assert_eq(state.hire(db, kind), "")
	assert_eq(state.gold, 975 if mixed else 815)
	assert_true(CampaignBattle.begin(state, false))


func test_repair_gate_and_carry_courtyard_damage() -> void:
	_defend(false)


func test_market_sabotage_under_normal_rules() -> void:
	_defend(true)


func test_staffed_gate_orders_before_fighting_in_the_courtyard() -> void:
	_defend(true, true)


func _orders(gate: int) -> Array[SimCommand]:
	var archers := PackedInt32Array([15])
	return [
		SiegeCommand.create(2, SiegeCommand.Action.OPEN_GATE, gate),
		SiegeCommand.create(8, SiegeCommand.Action.LOWER_GRATE, gate),
		SiegeCommand.create(17, SiegeCommand.Action.CLOSE_GATE, gate),
		SiegeCommand.create(23, SiegeCommand.Action.RAISE_GRATE, gate),
		SetFireModeCommand.create(390, archers, SimSquad.FireMode.HOLD_FIRE),
		SetFireModeCommand.create(500, archers, SimSquad.FireMode.AT_WILL)
	]


func _packets(gate: int) -> Dictionary:
	const C = SiegeSession.Command
	return {
		2: [C.OPEN, gate],
		8: [C.LOWER, gate],
		17: [C.CLOSE, gate],
		23: [C.RAISE, gate],
		390: [C.HOLD_FIRE, 15],
		500: [C.FREE_FIRE, 15]
	}


func _defend(mixed: bool, ordered := false) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var campaign := _morning(db)
	if campaign == null:
		fail("Could not reach the genuine second morning")
		return
	var other := StoryCodec.decode(StoryCodec.encode(campaign), db)
	if other == null:
		fail("Invalid morning checkpoint")
		return
	_buy(db, campaign.battle, mixed)
	_buy(db, other.battle, mixed)
	var sim := BattleSetup.from_replay(db, CampaignBattle.scenario(other.battle, db))
	sim.native = null
	sim.soldier_batch = null
	sim.grid.target_mirror = null
	assert_true(sim.validate().is_empty())
	assert_true(sim.supplies.smithy_working)
	assert_eq(sim.siege.fortress.segment(9).hp, 1190)
	assert_eq(sim.siege.fortress.segment(44).hp, 850)
	assert_eq(sim.siege.works.buildings.size(), 3)
	var day := Day.new()
	var generation := GEN + 2 + int(mixed)
	if not day.begin(campaign.battle, db, generation):
		fail("Staffed gate repair rejected")
		return
	var recorder := Recorder.new()
	assert_true(day.session.snapshot() == recorder.capture(sim, generation))
	var orders: Array[SimCommand] = []
	if ordered:
		orders = _orders(sim.siege.fortress.gate_index)
	var packets := _packets(sim.siege.fortress.gate_index) if ordered else {}
	for tick in range(1, sim.siege.assault_end + 1):
		var packet := PackedInt64Array()
		if packets.has(tick):
			assert_true(sim.queue_command(orders.pop_front() as SimCommand))
			packet = PackedInt64Array(packets[tick] as Array)
		sim.step()
		if (
			not day.session.step(packet)
			or recorder.capture(sim, generation) != day.session.snapshot()
		):
			fail("Town mismatch tick %d" % tick)
			return
		if tick == 1000 and not mixed:
			assert_eq(sim.siege.fortress.segment(9).hp, 542)
		if sim.get_winner() >= 0:
			break
	assert_eq(sim.tick, 3076 if ordered else (3053 if mixed else 3248))
	assert_eq(day.session.frame().commands, 6 if ordered else 0)
	assert_true(orders.is_empty())
	if ordered:
		assert_eq(sim.supplies.kills, 58)
	assert_eq(sim.get_winner(), 1)
	if not mixed:
		assert_eq(sim.supplies.kills, 70)
	var receipt: Dictionary = day.session._native.call(&"receipt", generation, sim.tick)
	var market_hp := 0 if ordered else 40
	assert_true(
		(receipt.yard as PackedInt64Array) == PackedInt64Array([-1, 160, 1, 0, 0, market_hp])
	)
	assert_eq(receipt.kills, sim.supplies.kills)
	assert_eq(sim.siege.works.buildings[1].hp, 0)
	assert_eq(sim.siege.works.buildings[2].hp, market_hp)
	if mixed and not ordered:
		assert_true(sim.siege.incidents.sabotaged == PackedStringArray(["market"]))
		assert_true((receipt.sabotage as PackedInt64Array) == PackedInt64Array([0]))
	else:
		assert_true(sim.siege.incidents.sabotaged.is_empty())
		assert_true((receipt.sabotage as PackedInt64Array).is_empty())
	assert_true(CampaignBattle.settle(other.battle, sim))
	assert_true(day.settle(campaign.battle, generation))
	assert_false(day.settle(campaign.battle, generation))
	assert_eq(campaign.battle.gold, 975 if mixed else 815)
	# Defeat ends the day before _carry_incidents: no fabricated next-day penalty.
	assert_true(campaign.battle.idle_buildings.is_empty())
	assert_true(
		StoryCodec.encode(campaign) == StoryCodec.encode(other), "Gate or damage ledger differs"
	)



func test_real_second_morning_clinic_imports_shared_west_posts() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var story := _morning(db)
	assert_true(story != null, "normal first assault and raid lead to a real morning")
	if story == null:
		return
	var state := story.battle
	assert_eq(state.day, 2)
	assert_eq(state.build(db, "infirmary"), "")
	assert_eq(state.build(db, "infirmary"), "")
	assert_eq(state.hire(db, &"archer"), "")
	assert_eq(state.hire(db, &"archer"), "")
	var preview := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wall := preview.siege.fortress
	var empty: Dictionary[int, int] = {}
	var target := -1
	for part in wall.ring.rear_sections():
		if RangedWallSlots.plan(wall, part.index, 8, empty, false).size() == 8:
			if RangedWallSlots.plan(wall, part.index, 16, empty).size() == 16:
				target = part.index
				break
	assert_true(target >= 0)
	if target < 0:
		return
	for i in range(state.roster.size() - 2, state.roster.size()):
		var id := DataConvert.to_int(state.roster[i]["id"])
		var point := wall.center(wall.segment(target))
		assert_eq(CampaignDeployment.post(state, db, [id], point, target), "")
	assert_true(CampaignBattle.begin(state, false))
	var trial := Day.new()
	var ready := trial.begin(state, db, GEN + 9)
	assert_true(ready, "a real day two courtyard with only the clinic can import")
	if not ready:
		return
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_eq(world.siege.incidents.buildings, PackedStringArray(["infirmary"]))
	assert_eq(world.siege.works.buildings.size(), 1)
	var recorder := Recorder.new()
	for tick in 81:
		if tick:
			world.step()
			if not trial.session.step():
				fail("Clinic owner refused tick %d" % tick)
				return
		if trial.session.snapshot() != recorder.capture(world, GEN + 9):
			fail("Clinic day two mismatch at tick %d" % tick)
			return
