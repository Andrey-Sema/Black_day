extends TestCase
## Actual Cinder Yard second morning: only the northern gate is made attractive.
## Track the same column from the northern field into the yard (not any invader).
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Mornings = preload("res://tests/sim/test_session_defense_day2.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const GENERATION := 97151


func test_the_north_column_uses_the_open_gate_without_a_ram() -> void:
	_north_gate(true)


func test_the_north_column_buys_only_its_one_ram_for_a_weak_gate() -> void:
	_north_gate(false)


func _north_gate(open: bool) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var mornings := Mornings.new()
	var story: StoryProfile = mornings._second_morning(Lean.load_db(), "cinder_yard")
	assert_empty(mornings.failures)
	if story == null:
		fail("second morning unavailable")
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := story.battle
	StoryBot.prepare(db, state)
	var deck := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var gate := _gate(deck)
	if gate == null:
		fail("Cinder Yard has no northern gate")
		return
	var gate_id := gate.index
	if not open:
		var health: Array = state.fort["perimeter"]
		health[gate_id - deck.siege.fortress.segments.size()] = 300
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, GENERATION):
		fail("native owner refused: " + SiegeRefusal.text() + " / " + SiegeRefusal.native())
		return
	gate = _gate(world)
	var whole := gate.hp
	_tick(runner, 20)
	if open:
		var order := SiegeCommand.create(world.tick + 1, SiegeCommand.Action.OPEN_GATE, gate_id)
		assert_true(runner.queue_command(order), runner.refusal)
		replay.record(order)
		_tick(runner, 20)
		assert_true(gate.passable())
	var column: Array[SimSquad] = []
	while world.tick < 1600 and _tick(runner, 10):
		if world.commander.waves < 2:
			continue
		column = _northern(world)
		if not column.is_empty():
			break
	if column.is_empty():
		fail("the second wave did not send a northern column")
		return
	var rams := 0
	var fortress := world.siege.fortress
	var ring := fortress.ring
	for engine in world.siege.machines:
		var part := fortress.segment(engine.target_section)
		if (
			engine.profile.id == &"ram"
			and part != null
			and part.index >= fortress.segments.size()
			and ring.run_of(part) == SiegeRing.TOP
		):
			rams += 1
			assert_eq(engine.target_section, gate_id, "the ram should face the weak gate")
	assert_eq(rams, 0 if open else 1, "northern rams from the same purse")
	var entry := ring.center(gate)
	var inside := false
	while world.tick < 4200 and _tick(runner, 10):
		for squad in column:
			inside = (
				inside
				or (
					squad.is_alive()
					and ring.yard.has_point(squad.anchor)
					and squad.anchor.distance_to(entry) < 320.0
				)
			)
		if inside:
			break
	assert_true(inside, "no northern squad entered the courtyard")
	assert_eq(gate.hp, whole if open else 0)
	assert_eq(world.cpp_ticks, world.tick)
	assert_eq(runner.live.stopped, "")
	assert_false(world.cpp_failed)
	assert_empty(world.validate())
	assert_eq(Verify.verify(state, replay, world, GENERATION + 1), "")


func _gate(world: SimWorld) -> SiegeSegment:
	var fort := world.siege.fortress
	for gate in fort.side_gates:
		if fort.ring.run_of(gate) == SiegeRing.TOP:
			return gate
	return null


func _northern(world: SimWorld) -> Array[SimSquad]:
	var yard := world.siege.fortress.ring.yard
	var result: Array[SimSquad] = []
	for squad in world.squads:
		if (
			squad.team == 1
			and squad.is_alive()
			and squad.anchor.y < yard.position.y
			and squad.anchor.x > yard.position.x
			and squad.anchor.x < yard.end.x
		):
			result.append(squad)
	return result


func _tick(runner: SimRunner, count: int) -> bool:
	runner.start(count)
	runner.collect()
	return runner.live.stopped.is_empty() and runner.live.winner == SimWorld.NO_WINNER
