extends TestCase
## Raven Keep: lead a wounded rider out of the arch before turning behind a tower.
var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func _field() -> SimWorld:
	var world := SimWorld.new(db, 1300, db.siege.march_field(true, true))
	world.army_balance = true
	world.siege_tuning = true
	world.siege = SiegeBattle.new(db.siege, world.bounds)
	world.morale = BattleMorale.new()
	return world


func _gates(world: SimWorld) -> Array[SiegeSegment]:
	var wall := world.siege.fortress
	var gates: Array[SiegeSegment] = []
	for segment in wall.segments + wall.ring.rear_sections():
		if segment.gate:
			gates.append(segment)
	assert_eq(gates.size(), 4)
	return gates


func _hurt(world: SimWorld, squad: SimSquad) -> SimUnit:
	var unit := squad.members[0]
	unit.hp = unit.max_hp / 4
	world.morale.assess(world, squad)
	assert_true(unit.withdrawing)
	return unit


func test_an_injured_general_reaches_the_move_point_instead_of_a_phantom_rear_rank() -> void:
	var world := _field()
	var gate := _gates(world)[0]
	assert_eq(gate.index, 9)
	gate.leaves_open = true
	var tower := world.siege.works.build_tower(Vector2(999.534, 348.912), &"crossbow")
	assert_true(tower != null)
	if tower == null:
		return
	var captain := world.spawn_squad(&"captain", 0, Vector2(1055.994, 607.69), Vector2.LEFT)
	var rider := _hurt(world, captain)
	var hp := rider.hp
	var foe := world.spawn_squad(&"militia", 1, Vector2(2450, 700), Vector2.LEFT)
	foe.stance = SimSquad.Stance.HOLD_GROUND
	var ally := world.spawn_squad(&"swordsman", 0, Vector2(998, 608), Vector2.RIGHT)
	ally.stance = SimSquad.Stance.HOLD_GROUND
	var point := Vector2(1044.005, 290.865)
	var ids := PackedInt32Array([captain.id])
	assert_true(world.queue_command(MoveCommand.create(1, ids, Vector2(863.91, 843.50))))
	assert_true(world.queue_command(MoveCommand.create(52, ids, point)))
	var block := world.siege.works.tower_rect(tower).grow(rider.def.radius)
	var speed := rider.def.speed / SimWorld.TICK_RATE
	for tick in 330:
		var before := rider.pos
		world.step()
		assert_true(before.distance_to(rider.pos) <= speed + 0.01)
		assert_false(block.has_point(rider.pos))
	assert_true(rider.pos.distance_to(point) < 1.0, str(rider.pos))
	assert_eq(captain.order, SimSquad.Order.NONE)
	assert_eq(rider.hp, hp)
	assert_true(rider.withdrawing, "moving does not cure a wound")
	assert_empty(world.validate())


func test_a_wounded_soldier_does_not_stop_eight_pixels_short_of_an_exit() -> void:
	var world := _field()
	var wall := world.siege.fortress
	for gate in _gates(world):
		gate.leaves_open = true
		for side in 2:
			var origin := wall.center(gate)
			var squad := world.spawn_squad(&"swordsman", side, origin, Vector2.RIGHT)
			var soldier := _hurt(world, squad)
			soldier.pos = origin
			world.grid.move(soldier)
			var goal := wall.face(gate, side, 94.0) + Vector2(0, 70)
			for i in 240:
				if Movement.move_towards(world, soldier, goal, 8.0, 0.9):
					break
			assert_near(
				soldier.pos.distance_to(goal), 8.0, 0.001, "exit %d side %d" % [gate.index, side]
			)
		gate.leaves_open = false


func test_a_shut_gate_or_lowered_grate_still_blocks_a_withdrawing_rider() -> void:
	var world := _field()
	var wall := world.siege.fortress
	for gate in _gates(world):
		for grate: bool in [true, false]:
			gate.grate_raised = grate
			gate.leaves_open = not grate
			var source := wall.face(gate, 0, 50.0)
			var goal := wall.face(gate, 1, 55.0)
			var rider := _hurt(world, world.spawn_squad(&"captain", 0, source, Vector2.RIGHT))
			for i in 48:
				Movement.move_towards(world, rider, goal, 8.0, 0.9)
			assert_true(rider.pos.distance_to(goal) > wall.half_width * 2)
			assert_false(gate.passable())


func test_old_recordings_retain_their_gate_stop_and_new_ones_round_trip() -> void:
	var replay := BattleSetup.commander_replay(1300, 0, 0)
	var restored := BattleSetup.from_replay(db, Replay.from_json(replay.to_json()))
	assert_true(restored.morale.wounded_routes)
	replay.setup.erase(BattleMorale.WOUNDED_ROUTES)
	var old := BattleSetup.from_replay(db, replay)
	assert_false(old.morale.wounded_routes)
	var gate := old.siege.fortress.segments[old.siege.fortress.gate_index]
	gate.leaves_open = true
	var origin := old.siege.fortress.center(gate)
	var rider := _hurt(old, old.spawn_squad(&"captain", 0, origin, Vector2.RIGHT))
	var goal := origin - Vector2(180, 120)
	for i in 60:
		Movement.move_towards(old, rider, goal, 8.0, 0.9)
	assert_true(rider.pos.distance_to(goal) > 100)
	assert_near(old.siege.unit_goal(rider, goal).distance_to(rider.pos), 8.0)


func test_a_retreating_general_can_turn_after_the_gate_on_both_fronts() -> void:
	for west: int in [0, 2]:
		var world := _field()
		var wall := world.siege.fortress
		var gate := _gates(world)[west]
		gate.leaves_open = true
		var foe := world.spawn_squad(&"militia", 1, Vector2(2450, 700), Vector2.LEFT)
		foe.stance = SimSquad.Stance.HOLD_GROUND
		var start := wall.face(gate, 1, 98.0)
		var goal := wall.face(gate, 0, 135.0) + Vector2(0, 170)
		var captain := world.spawn_squad(&"captain", 0, start, Vector2.RIGHT)
		var rider := _hurt(world, captain)
		assert_true(
			world.queue_command(RetreatCommand.create(1, PackedInt32Array([captain.id]), goal))
		)
		for i in 260:
			world.step()
		assert_true(rider.pos.distance_to(goal) < 1.0, str([gate.index, rider.pos, goal]))
		assert_empty(world.validate())


func test_a_healthy_general_keeps_a_manual_target_across_an_open_gate() -> void:
	var world := _field()
	var wall := world.siege.fortress
	var gate := _gates(world)[0]
	gate.leaves_open = true
	var captain := world.spawn_squad(&"captain", 0, wall.face(gate, 0, 105.0), Vector2.RIGHT)
	var foe := world.spawn_squad(&"militia", 1, wall.face(gate, 1, 130.0), Vector2.LEFT)
	foe.stance = SimSquad.Stance.HOLD_GROUND
	var target := foe.members[0]
	var hp := target.hp
	assert_true(
		world.queue_command(AttackCommand.create(1, PackedInt32Array([captain.id]), foe.id))
	)
	var struck := false
	for i in 205:
		world.step()
		for unit in foe.members:
			if unit.hp < hp:
				struck = true
		if struck or foe.members.size() < foe.initial_members:
			break
	assert_true(struck or foe.members.size() < foe.initial_members)
	assert_true(captain.anchor.x > wall.x)
