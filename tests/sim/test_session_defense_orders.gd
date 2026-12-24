extends TestCase
## Real Raven Keep day one. Gameplay commands go through SimWorld's normal
## queue; the owner receives only the order and its arguments.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const GEN := 1001
const CMD = SiegeSession.Command


func _orders(gate: int) -> Array[SimCommand]:
	var archers := PackedInt32Array([5])
	return [
		SiegeCommand.create(2, SiegeCommand.Action.OPEN_GATE, gate),
		SiegeCommand.create(8, SiegeCommand.Action.LOWER_GRATE, gate),
		SiegeCommand.create(17, SiegeCommand.Action.CLOSE_GATE, gate),
		SiegeCommand.create(23, SiegeCommand.Action.RAISE_GRATE, gate),
		SiegeCommand.create(32, SiegeCommand.Action.MOUNT, 12, archers),
		MoveCommand.create(90, PackedInt32Array([2]), Vector2(760, 816)),
		SetFireModeCommand.create(301, archers, SimSquad.FireMode.HOLD_FIRE),
		SetFireModeCommand.create(835, archers, SimSquad.FireMode.VOLLEY),
		SetFireModeCommand.create(1625, archers, SimSquad.FireMode.AT_WILL)
	]


func _packets(gate: int) -> Dictionary:
	return {
		2: [CMD.OPEN, gate],
		8: [CMD.LOWER, gate],
		17: [CMD.CLOSE, gate],
		23: [CMD.RAISE, gate],
		32: [CMD.MOUNT, 5, 12, 0],
		90: [CMD.MOVE, 2, 760, 816],
		301: [CMD.HOLD_FIRE, 5],
		835: [CMD.VOLLEY, 5],
		1625: [CMD.FREE_FIRE, 5]
	}


func _rejected(owner: SiegeSession) -> void:
	var before := owner.snapshot()
	var count := DataConvert.to_int(owner.frame().commands)
	for bad: Array in [
		[CMD.MOUNT, 5, 12],
		[CMD.MOUNT, 5, 12, 1],
		[CMD.MOUNT, 0, 12, 0],
		[CMD.MOUNT, 5, -1, 0],
		[CMD.MOUNT, 5, 100000, 0],
		[CMD.OPEN, 100000],
		[CMD.VOLLEY, 2],
		[CMD.MOVE, 2, -10000, -10000],
		[CMD.MOVE, 13, 760, 816],
		[CMD.MOUNT, 13, 12, 0]
	]:
		assert_false(owner.step(PackedInt64Array(bad)))
		assert_true(before == owner.snapshot())
		assert_eq(DataConvert.to_int(owner.frame().commands), count)


func _milestones(w: SimWorld, gate: int) -> void:
	var archers := w.get_squad(5)
	var door := w.siege.fortress.segment(gate)
	match w.tick:
		2:
			assert_true(door.leaves_open and door.grate_raised)
		8:
			assert_true(door.leaves_open and not door.grate_raised)
		17:
			assert_false(door.leaves_open or door.grate_raised)
		23:
			assert_true(not door.leaves_open and door.grate_raised)
		128:
			assert_true(w.get_squad(2).anchor.x > 440.0)
		301:
			assert_eq(archers.fire_mode, SimSquad.FireMode.HOLD_FIRE)
		600:
			assert_eq(archers.wall_section, 12)
			assert_true(13 in archers.wall_modules)
		652:
			assert_eq(w.get_squad(20).target_squad_id, 5)
		686:
			assert_eq(w.commander.plan.kind, AttackPlan.Kind.SCREEN)
		800:
			assert_true(w.get_squad(2).anchor == Vector2(760, 816))
		900:
			assert_eq(archers.fire_mode, SimSquad.FireMode.VOLLEY)
			assert_eq(archers.members.size(), 5)
			for unit in archers.members:
				assert_eq(unit.cooldown_ticks, 19)
		1625:
			assert_eq(archers.fire_mode, SimSquad.FireMode.AT_WILL)
		2400:
			assert_eq(archers.wall_section, 12, "the squad stays on the wall")


func test_ordered_defense_through_settlement() -> void:
	var db := Lean.load_db()
	var story := StoryProfile.new()
	var other := StoryProfile.new()
	var state := story.prepare(db, "raven_keep")
	var target := other.prepare(db, "raven_keep")
	assert_true(CampaignBattle.begin(state, false))
	assert_true(CampaignBattle.begin(target, false))
	var day := Day.new()
	var admitted := day.begin(target, db, GEN)
	var sim := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	sim.native = null
	sim.grid.target_mirror = null
	sim.soldier_batch = null
	var gate := sim.siege.fortress.gate_index
	var orders := _orders(gate)
	var packets := _packets(gate)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Rejected real defense")
		return
	var owner := day.session
	var recorder := Recorder.new()
	for tick in range(1, sim.siege.assault_end + 1):
		if tick == 2 or tick == 686:
			_rejected(owner)
		if not orders.is_empty() and orders[0].tick == tick:
			assert_true(sim.queue_command(orders.pop_front() as SimCommand))
		sim.step()
		var packet := PackedInt64Array(packets.get(tick, []) as Array)
		if not owner.step(packet) or recorder.capture(sim, GEN) != owner.snapshot():
			fail("Ordered defense mismatch: tick %d" % tick)
			return
		_milestones(sim, gate)
		if sim.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(sim.tick, 6285)
	assert_true(orders.is_empty())
	assert_eq(DataConvert.to_int(owner.frame().commands), packets.size())
	assert_eq(sim.units.size(), 127)
	assert_eq(sim.supplies.kills, 166)
	assert_true(CampaignBattle.settle(state, sim))
	assert_true(day.settle(target, GEN))
	assert_eq(state.gold, 9306)
	assert_true(StoryCodec.encode(story) == StoryCodec.encode(other), "Day checkpoint differs")
