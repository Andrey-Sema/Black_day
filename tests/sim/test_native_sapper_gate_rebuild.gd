extends TestCase
## The same legally earned D2 dawn as the storeless Town test, with three gates
## naturally lost. Work is done by the paid, surviving sapper at the broken rear
## gate, not through a debug repair or fixtured gold/HP.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const FIXTURE := "res://tests/sim/fixtures/raven_keep_d2_earned_storeless.json"
const Play = preload("res://tools/act1_play.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const A = SiegeCommand.Action
const Orders = preload("res://src/core/siege_live_orders.gd")
const GEN := 48822
const GATE := 60
const SAPPER := 9


func _morning(db: GameDB, forge: bool, crew: bool) -> CampaignState:
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(FIXTURE), db, false, true)
	assert_true(state != null and state.verified, CampaignCodec.trouble)
	if state == null:
		return null
	assert_eq(state.day, 2)
	assert_eq(state.phase, CampaignState.Phase.MORNING)
	assert_eq(state.building_count("smithy"), 0)
	assert_eq(state.gold, 12193)
	var gold := state.gold
	var reserve := state.reserve
	if forge:
		var price := state.building_price("smithy")
		assert_eq(state.build(db, "smithy"), "")
		gold -= price
	if crew:
		assert_eq(CampaignSmithy.crew(state, 1), "")
		reserve -= 1
	assert_eq(state.gold, gold)
	assert_eq(state.reserve, reserve)
	assert_eq(CampaignSmithy.staffed(state), forge and crew)
	var preview := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wall := preview.siege.fortress
	var gate := wall.segment(GATE)
	assert_eq(gate.hp, 0)
	var point := WallGarrison.foot(wall, gate, db.get_unit(&"sapper").radius + 4.0)
	assert_eq(CampaignDeployment.post_line(state, db, PackedInt32Array([SAPPER]), point, point), "")
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	assert_true(state != null and state.verified, CampaignCodec.trouble)
	if state != null:
		assert_empty(state.audit())
		assert_true(CampaignBattle.begin(state, false))
	return state


func _begin(state: CampaignState, db: GameDB, native: bool) -> Array:
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(w, false)
	if native:
		assert_true(runner.begin_defense(state, GEN), SiegeRefusal.text())
		if runner.live == null:
			return []
	else:
		w.native = null
		w.soldier_batch = null
		w.grid.target_mirror = null
	var wall := w.siege.fortress
	var gate := wall.segment(GATE)
	var sapper := w.get_squad(w.supplies.deployment[SAPPER])
	assert_true(gate.gate)
	assert_eq(gate.hp, 0)
	assert_true(gate.passable())
	assert_false(wall.occupied(gate, w.units))
	assert_eq(sapper.def.id, &"sapper")
	assert_eq(sapper.anchor, Vector2(-384, 608))
	assert_true(sapper.anchor.distance_to(WallGarrison.foot(wall, gate, sapper.def.radius + 4)) < 6)
	return [runner, replay, sapper.id]


func _queue(runner: SimRunner, replay: Replay, order: SimCommand) -> bool:
	var accepted := runner.queue_command(order)
	assert_true(accepted, runner.refusal)
	if accepted:
		replay.record(order)
	return accepted


func _step(runner: SimRunner, ticks: int) -> void:
	runner.start(ticks)
	runner.collect()


func _raw_repair(runner: SimRunner, target: int, id: int) -> bool:
	var owner := runner.live.owner
	return DataConvert.to_bool(
		owner._native.call(
			&"accepts",
			owner._generation,
			runner.world.tick + 1,
			PackedInt64Array([Orders.SAPPER_REPAIR, id, target, 0])
		)
	)


func _repair_order(runner: SimRunner, target: int, id: int) -> SiegeCommand:
	return SiegeCommand.create(runner.world.tick + 1, A.REPAIR, target, PackedInt32Array([id]))


func _repair(db: GameDB, native: bool) -> void:
	var state := _morning(db, true, true)
	if state == null:
		return
	var data := _begin(state, db, native)
	if data.is_empty():
		return
	var runner: SimRunner = data[0]
	var replay: Replay = data[1]
	var sapper: int = data[2]
	var w := runner.world
	var gate := w.siege.fortress.segment(GATE)
	var gold := state.gold
	var metal := state.metal
	var reserve := state.reserve
	var order := _repair_order(runner, GATE, sapper)
	assert_eq(order.validate(w), "")
	if native:
		var snapshot := runner.live.owner.snapshot()
		assert_false(_raw_repair(runner, -1, sapper))
		assert_false(_raw_repair(runner, GATE, w.supplies.deployment[10]))
		assert_eq(runner.live.owner.snapshot(), snapshot)
		assert_true(_raw_repair(runner, GATE, sapper))
	if not _queue(runner, replay, order):
		return
	# Repeating the same request must not add another crew or repair charge.
	var duplicate := _repair_order(runner, GATE, sapper)
	if runner.queue_command(duplicate):
		replay.record(duplicate)
	_step(runner, 1)
	assert_eq(w.tick, 1)
	assert_eq(gate.hp, 34)
	assert_false(gate.leaves_open)
	assert_true(gate.grate_raised)
	assert_false(gate.passable())
	assert_eq(state.gold, gold)
	assert_eq(state.metal, metal)
	assert_eq(state.reserve, reserve)
	if not native:
		return
	assert_eq(w.cpp_ticks, 1)
	_gate_operations(runner, replay, sapper)
	assert_eq(Verify.verify(state, replay, w, GEN + 1), "")
	assert_eq(
		Play.new(db)._run(runner, w.siege.assault_end + Play.SLACK_TICKS, null, null, null), ""
	)
	assert_eq(w.cpp_ticks, w.tick)
	assert_eq(runner.live.dropped, 0)
	assert_eq(Verify.verify(state, replay, w, GEN + 2), "")
	assert_true(runner.live.settle(state, w))
	assert_true(state.verified)
	assert_empty(state.audit())
	print("Sapper gate rebuild: native t", w.tick, ", owner ", w.get_winner())


func _gate_operations(runner: SimRunner, replay: Replay, sapper: int) -> void:
	var w := runner.world
	var wall := w.siege.fortress
	var gate := wall.segment(GATE)
	for operation: int in [A.OPEN_GATE, A.LOWER_GRATE, A.RAISE_GRATE, A.CLOSE_GATE, A.OPEN_GATE]:
		var cmd := SiegeCommand.create(w.tick + 1, operation, GATE)
		if not _queue(runner, replay, cmd):
			return
		_step(runner, 1)
		print(
			"Rebuilt gate action ",
			operation,
			" tick=",
			w.tick,
			" leaves=",
			gate.leaves_open,
			" grate=",
			gate.grate_raised,
			" passable=",
			gate.passable()
		)
		assert_eq(gate.passable(), operation in [A.OPEN_GATE, A.RAISE_GRATE])
	var unit := w.get_squad(sapper)
	var inside := unit.anchor
	var outside := wall.center(gate) - Vector2(120.0, 0)
	if _queue(runner, replay, MoveCommand.create(w.tick + 1, PackedInt32Array([sapper]), outside)):
		_step(runner, 160)
		print("Rebuilt gate passage from ", inside, " to ", unit.anchor, " target ", outside)
		assert_true(unit.anchor.distance_to(outside) < 40)


func test_actual_broken_gate_rebuild_matches_script_and_native() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	_repair(db, false)
	_repair(db, true)


func test_no_working_forge_cannot_rebuild_a_broken_gate() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	for forge: bool in [false, true]:
		var state := _morning(db, forge, false)
		if state == null:
			return
		var data := _begin(state, db, true)
		if data.is_empty():
			return
		var runner: SimRunner = data[0]
		var sapper: int = data[2]
		var w := runner.world
		var gate := w.siege.fortress.segment(GATE)
		var snapshot := runner.live.owner.snapshot()
		assert_false(_raw_repair(runner, GATE, sapper))
		var order := _repair_order(runner, GATE, sapper)
		assert_eq(order.validate(w), CampaignSmithy.GATE_LOCK)
		assert_false(runner.queue_command(order))
		assert_eq(runner.live.owner.snapshot(), snapshot)
		_step(runner, 1)
		assert_eq(gate.hp, 0)
		assert_true(gate.passable())
		assert_eq(w.cpp_ticks, 1)


func test_repair_waits_until_the_actual_gate_passage_is_empty() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var state := _morning(db, true, true)
	if state == null:
		return
	var data := _begin(state, db, true)
	if data.is_empty():
		return
	var runner: SimRunner = data[0]
	var replay: Replay = data[1]
	var sapper: int = data[2]
	var w := runner.world
	var wall := w.siege.fortress
	var gate := wall.segment(GATE)
	var center := wall.center(gate)
	var hero := PackedInt32Array([w.supplies.deployment[10]])
	var gold := state.gold
	if not _queue(runner, replay, MoveCommand.create(1, hero, center)):
		return
	for i in 320:
		_step(runner, 1)
		if wall.occupied(gate, w.units):
			break
	assert_true(wall.occupied(gate, w.units))
	if not _queue(runner, replay, _repair_order(runner, GATE, sapper)):
		return
	_step(runner, 42)  # two complete repair periods with the hero inside
	assert_true(wall.occupied(gate, w.units))
	assert_eq(gate.hp, 0)
	assert_true(gate.passable())
	var depart := MoveCommand.create(w.tick + 1, hero, center - Vector2(140, 0))
	if not _queue(runner, replay, depart):
		return
	for i in 100:
		_step(runner, 1)
		if gate.hp > 0:
			break
	assert_false(wall.occupied(gate, w.units))
	assert_eq(gate.hp, 34)
	assert_false(gate.passable())
	assert_eq(state.gold, gold)
	assert_eq(w.cpp_ticks, w.tick)
	assert_eq(Verify.verify(state, replay, w, GEN + 1), "")
	print("Occupied ruin stayed at HP0 until the hero cleared the passage; repair t", w.tick)


## A complete existing typed Town packet, rather than the new storeless
## authoring fact. This second real dawn also has the primary gate incident.
func test_primary_gate_with_existing_work_packet_clears_broken_incident() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	for native: bool in [false, true]:
		_primary_gate(db, native)


func _primary_gate(db: GameDB, native: bool) -> void:
	var file := "res://tests/sim/fixtures/raven_keep_d3_morning.json"
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(file), db, false, true)
	assert_true(state != null and state.verified, CampaignCodec.trouble)
	if state == null:
		return
	assert_eq(state.day, 3)
	assert_eq(state.gold, 2441)
	assert_eq(state.reserve, 12)
	assert_true(state.gate_broken)
	assert_eq(state.build(db, "smithy"), "")
	assert_eq(CampaignSmithy.crew(state, 1), "")
	assert_eq(state.build(db, "quarry"), "")
	assert_eq(Settlement.crew(state, 1), "")
	assert_eq(Settlement.quarry_workers(state), 1)
	assert_eq(state.hire(db, &"sapper"), "")
	assert_eq(state.gold, 1591)
	assert_eq(state.reserve, 10)
	var newcomer := DataConvert.to_int(state.roster[-1]["id"])
	assert_eq(newcomer, 25)
	var preview := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wall := preview.siege.fortress
	var section := wall.segment(wall.gate_index)
	assert_eq(section.index, 9)
	assert_eq(section.hp, 0)
	var point := WallGarrison.foot(wall, section, db.get_unit(&"sapper").radius + 4.0)
	assert_eq(
		CampaignDeployment.post_line(state, db, PackedInt32Array([newcomer]), point, point), ""
	)
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	assert_true(state != null and state.verified, CampaignCodec.trouble)
	if state == null:
		return
	assert_empty(state.audit())
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	assert_eq(w.supplies.typed_storeless_town, 0)
	assert_true(w.siege.incidents.gate_broken)
	assert_eq(w.siege.quarry_workers, 1)
	var runner := SimRunner.new(w, false)
	if native:
		assert_true(runner.begin_defense(state, GEN), SiegeRefusal.text())
		if runner.live == null:
			return
	else:
		w.native = null
		w.soldier_batch = null
		w.grid.target_mirror = null
	var gate := w.siege.fortress.segment(w.siege.fortress.gate_index)
	var sapper := w.supplies.deployment[newcomer] as int
	if not _queue(runner, replay, _repair_order(runner, gate.index, sapper)):
		return
	_step(runner, 1)
	assert_eq(gate.hp, 34)
	assert_false(gate.passable())
	assert_true(gate.grate_raised)
	assert_false(w.siege.incidents.gate_broken)
	if native:
		assert_eq(w.cpp_ticks, 1)
		assert_eq(Verify.verify(state, replay, w, GEN + 1), "")
