extends TestCase
## The daytime C++ director must get a real column in by the SOUTH gate. The existing
## two-side tests accept either side, which can hide a southern-only failure.

const Fronts = preload("res://tests/sim/test_side_fronts.gd")
const TARGET_HP: int = 300


func _wear_south_gate(db: GameDB, state: CampaignState) -> void:
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wall := world.siege.fortress
	var hp: Array = state.fort["perimeter"]
	for gate in wall.side_gates:
		if CastleSides.of_section(wall, gate.index) == CastleSides.SOUTH:
			hp[wall.ring.pieces.find(gate)] = TARGET_HP
			return
	fail("no south gate")


func _wait_for_column(battle: Fronts.Battle) -> Array[SimSquad]:
	while battle.arrived < 0 and battle.world.tick < 1200 and not battle.over():
		battle.run(20)
	assert_true(battle.arrived >= 0, "the side column never arrived")
	var column: Array[SimSquad] = []
	var wall := battle.world.siege.fortress
	for squad in battle.world.squads:
		if squad.team != 1 or squad.members.is_empty():
			continue
		var side := CastleSides.of_field(wall, squad.anchor)
		assert_true(side != CastleSides.NORTH, "a northern column arrived instead")
		if side == CastleSides.SOUTH:
			column.append(squad)
	assert_true(column.size() >= 3, "the southern column is missing infantry")
	return column


func _enters(battle: Fronts.Battle, column: Array[SimSquad], section: SiegeSegment) -> bool:
	var ring := battle.world.siege.fortress.ring
	var yard := ring.yard
	var entry := ring.center(section)
	for i in 170:
		if battle.over():
			break
		battle.run(20)
		for squad in column:
			if (
				squad.is_alive()
				and squad.wall_section < 0
				and yard.has_point(squad.anchor)
				and squad.anchor.distance_to(entry) <= 140.0
			):
				return true
	return false


func _start(fronts: Fronts, open: bool, without_ram: bool = false) -> Fronts.Battle:
	var rule := func(db: GameDB) -> void:
		if without_ram:
			db.rules.director.side_front_rams = 0
	var battle := fronts._second_day("cinder_yard", rule, _wear_south_gate)
	var gate := fronts._side_gate(battle, false)
	assert_true(gate != null)
	if open:
		battle.run(20)
		assert_true(fronts._order_gate(battle, gate, SiegeCommand.Action.OPEN_GATE))
		assert_true(gate.passable())
	return battle


func test_the_south_column_rams_the_weak_gate_once_per_purse() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var fronts := Fronts.new()
	var battle := _start(fronts, false)
	var gate := fronts._side_gate(battle, false)
	var column := _wait_for_column(battle)
	var engines := fronts._heavy(battle)
	assert_eq(engines.size(), 1, "the shipped rule buys at most one ram for a side column")
	for engine in engines:
		assert_eq(engine.profile.id, &"ram")
		assert_eq(engine.target_section, gate.index)
		assert_true(engine.pos.y > battle.world.siege.fortress.ring.yard.end.y)
	assert_true(_enters(battle, column, gate), "none of the southern squads got in")
	assert_eq(gate.hp, 0)
	_native_invariants(battle, fronts)


func test_the_south_column_walks_through_the_open_gate() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var fronts := Fronts.new()
	var battle := _start(fronts, true)
	var gate := fronts._side_gate(battle, false)
	var column := _wait_for_column(battle)
	assert_true(fronts._heavy(battle).is_empty(), "an open gate needs no ram")
	assert_true(_enters(battle, column, gate), "none of the southern squads got in")
	assert_eq(gate.hp, TARGET_HP)
	_native_invariants(battle, fronts)


func test_zero_side_rams_uses_a_ladder_beside_the_south_gate() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var fronts := Fronts.new()
	var battle := _start(fronts, false, true)
	var gate := fronts._side_gate(battle, false)
	var column := _wait_for_column(battle)
	assert_true(fronts._heavy(battle).is_empty(), "zero rams also applies to the gate opener")
	var ladder := battle.ladder()
	assert_true(ladder != null and ladder.profile.id == &"ladder")
	if ladder != null:
		assert_true(ladder.target_section != gate.index)
		assert_eq(
			CastleSides.of_section(battle.world.siege.fortress, ladder.target_section),
			CastleSides.SOUTH
		)
		var entry := battle.world.siege.fortress.segment(ladder.target_section)
		assert_true(_enters(battle, column, entry), "none of the southern squads got in")
	_native_invariants(battle, fronts)


func _native_invariants(battle: Fronts.Battle, fronts: Fronts) -> void:
	assert_eq(battle.runner.live.stopped, "")
	assert_eq(battle.world.cpp_ticks, battle.world.tick)
	assert_false(battle.world.cpp_failed)
	assert_empty(battle.world.validate())
	assert_empty(fronts.failures)
