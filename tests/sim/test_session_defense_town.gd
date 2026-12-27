extends TestCase
## A second legal morning path: crew the forge, repair the gate and enter
## defense with three destructible buildings. The paired replay uses no C++.
const Lean = preload("res://tests/sim/lean_enemy.gd")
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
		var duration := 3192 if raid else 6285
		for i in duration:
			if not trial.session.step():
				return null
		if not trial.settle(state, generation):
			return null
	if not state.advance() or state.day != 2:
		return null
	return story


func _buy(db: GameDB, state: CampaignState, mixed: bool) -> void:
	assert_eq(state.gold, 13588)
	assert_false(CampaignSmithy.staffed(state))
	assert_eq(state.build(db, "house"), "")
	assert_eq(state.reserve, 6)
	assert_eq(state.build(db, "smithy"), "")
	assert_eq(state.build(db, "market"), "")
	assert_eq(state.gold, 13093)
	assert_eq(CampaignSmithy.crew(state, 1), "")
	assert_eq(state.reserve, 5)
	assert_true(CampaignSmithy.staffed(state))
	CampaignFort.repair_all(state, db)
	assert_eq(state.gold, 9600)
	for i in 4:
		var kind := &"militia" if mixed and i < 2 else &"archer"
		assert_eq(state.hire(db, kind), "")
	assert_eq(state.gold, 9040 if mixed else 8880)
	assert_true(CampaignBattle.begin(state, false))


func test_repair_gate_market_sabotage_and_courtyard_damage() -> void:
	_defend(false)


func test_militia_keeps_saboteurs_from_the_yard() -> void:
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
	var db := Lean.load_db()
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
	assert_eq(sim.tick, 3937 if ordered else (4314 if mixed else 3933))
	assert_eq(day.session.frame().commands, 6 if ordered else 0)
	assert_true(orders.is_empty())
	if ordered:
		assert_eq(sim.supplies.kills, 141)
	assert_eq(sim.get_winner(), 1)
	if not mixed:
		assert_eq(sim.supplies.kills, 150)
	var receipt: Dictionary = day.session._native.call(&"receipt", generation, sim.tick)
	# The breach reaches the smithy in every variant (a wreck is left standing after the gate and
	# fire orders); the house and the market stand.
	var wreck := 28 if ordered else 0
	assert_true((receipt.yard as PackedInt64Array) == PackedInt64Array([-1, 160, 1, wreck, 0, 160]))
	assert_eq(receipt.kills, sim.supplies.kills)
	assert_eq(sim.siege.works.buildings[1].hp, wreck)
	assert_eq(sim.siege.works.buildings[2].hp, 160)
	# What the saboteurs spoil in each variant: with militia in the garrison, nothing, unless
	# the gate and fire orders are given too.
	var spoiled := PackedStringArray(["smithy"] if ordered else ["market"])
	var ids := PackedInt64Array([1] if ordered else [0])
	if mixed and not ordered:
		spoiled.clear()
		ids.clear()
	assert_eq(sim.siege.incidents.sabotaged, spoiled)
	assert_eq(receipt.sabotage as PackedInt64Array, ids)
	assert_true(CampaignBattle.settle(other.battle, sim))
	assert_true(day.settle(campaign.battle, generation))
	assert_false(day.settle(campaign.battle, generation))
	assert_eq(campaign.battle.gold, 9040 if mixed else 8880)
	# Defeat ends the day before _carry_incidents: no fabricated next-day penalty.
	assert_true(campaign.battle.idle_buildings.is_empty())
	assert_true(
		StoryCodec.encode(campaign) == StoryCodec.encode(other), "Gate or damage ledger differs"
	)
