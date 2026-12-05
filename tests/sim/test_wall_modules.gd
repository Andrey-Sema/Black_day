extends TestCase
## Static construction, reservation and breach checks. No time steps or siege simulation.

var _db: GameDB
var _world: SimWorld
var _siege: SiegeBattle
var _wall: SiegeFortress


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	var field := _db.siege.march_field()
	_world = SimWorld.new(_db, 881, field)
	_siege = SiegeBattle.new(_db.siege, field)
	_world.siege = _siege
	_wall = _siege.fortress


func _archers(at: Vector2) -> SimSquad:
	return _world.spawn_squad(&"archer", 0, at, Vector2.RIGHT)


func test_eight_archers_take_four_slots_in_each_module_without_stack() -> void:
	var first := _archers(Vector2(650.0, 430.0))
	var second := _archers(Vector2(650.0, 700.0))
	var wanted := _wall.segments[1]
	assert_eq(first.members.size(), 8)
	assert_true(_siege.mount(_world, first, wanted))
	assert_eq(first.wall_modules.size(), 2)
	for index in first.wall_modules:
		assert_eq(_siege.works.rampart_capacity(_wall.segment(index)), 4)
		assert_eq(_siege.works.defenders_on(_world, index), 4)
	assert_false(_siege.mount(_world, second, wanted))
	assert_false(
		WallTowerWorks.blocker(_siege, first.wall_modules[1], &"arrow", _world).is_empty(),
		"the secondary four defenders also block construction"
	)
	var plan := WallPlaces.plan(_world, second, wanted.index)
	assert_true(not plan.is_empty() and _siege.mount(_world, second, _wall.segment(plan[0])))
	_assert_clear_between(first, second)
	_assert_two_by_two(first)
	_assert_two_by_two(second)
	assert_empty(_world.validate())


func test_damaged_pair_drops_all_members_when_the_secondary_wall_falls() -> void:
	var squad := _archers(Vector2(600.0, 420.0))
	assert_true(_siege.mount(_world, squad, _wall.segments[1]))
	var secondary := _wall.segment(squad.wall_modules[1])
	_siege.damage_wall(_world, secondary, secondary.hp)
	assert_eq(secondary.hp, 0)
	assert_eq(squad.wall_section, -1)
	assert_true(squad.wall_modules.is_empty())
	for soldier in squad.members:
		assert_true(_wall.courtyard_bounds().has_point(soldier.pos))
		assert_false(soldier.rampart_slot.is_finite())
		assert_eq(soldier.z, 0.0)
	assert_empty(_world.validate())


func test_gate_breach_and_tower_are_never_a_second_module() -> void:
	var squad := _archers(Vector2(500.0, 680.0))
	var gate := _wall.segment(_wall.gate_index)
	var primary := _wall.segment(gate.index - 1)
	_wall.segment(primary.index - 1).hp = 0
	assert_true(WallPlaces.plan(_world, squad, primary.index, false).is_empty())
	_wall.segment(primary.index - 1).hp = 50
	_wall.segment(primary.index - 1).tower_profile = &"arrow"
	assert_true(WallPlaces.plan(_world, squad, primary.index, false).is_empty())
	assert_false(_siege.mount(_world, squad, gate))
	assert_false(_siege.mount(_world, squad, primary))


func test_rear_and_side_slots_follow_their_axes_and_corners_do_not_overlap() -> void:
	var front := _archers(Vector2(650.0, 230.0))
	assert_true(_siege.mount(_world, front, _wall.segments[0]))
	var north := _archers(Vector2(600.0, 470.0))
	var top_index := _wall.segments.size() + _wall.ring.side_pieces - 1
	var plan := WallPlaces.plan(_world, north, top_index)
	assert_true(not plan.is_empty() and _siege.mount(_world, north, _wall.segment(plan[0])))
	assert_eq(north.facing, Vector2.UP)
	_assert_two_by_two(north)
	_assert_clear_between(front, north)
	var rear := _archers(Vector2(500.0, 700.0))
	var index := _wall.segments.size() + _wall.ring.side_pieces + 1
	assert_true(_siege.mount(_world, rear, _wall.segment(index)))
	assert_eq(rear.facing, Vector2.LEFT)
	_assert_two_by_two(rear)
	assert_empty(_world.validate())


func test_an_empty_captured_module_can_be_explicitly_retaken() -> void:
	var squad := _archers(Vector2(700.0, 420.0))
	var captured := _wall.segments[1]
	captured.captured = true
	assert_true(_siege.mount(_world, squad, captured))
	WallGarrison.capture(_world, _siege)
	assert_false(captured.captured)
	assert_empty(_world.validate())


func test_depleted_squad_still_reserves_two_sections() -> void:
	var squad := _world.spawn_squad(&"archer", 0, Vector2(700.0, 430.0), Vector2.RIGHT, 4)
	assert_eq(squad.members.size(), 4)
	assert_true(_siege.mount(_world, squad, _wall.segments[1]))
	assert_eq(squad.wall_modules.size(), 2)
	for index in squad.wall_modules:
		assert_eq(_siege.works.defenders_on(_world, index), 2)
		assert_false(WallTowerWorks.blocker(_siege, index, &"arrow", _world).is_empty())
	assert_empty(_world.validate())


func _assert_two_by_two(squad: SimSquad) -> void:
	for i in squad.members.size():
		for j in range(i + 1, squad.members.size()):
			assert_true(
				(
					squad.members[i].pos.distance_to(squad.members[j].pos)
					>= WallPlaces.CORNER_CLEARANCE
				)
			)
	for id in squad.wall_modules:
		var module := _wall.segment(id)
		assert_eq(module.band.y - module.band.x, 64.0)
		var positions: Array[Vector2] = []
		var rows: Dictionary[float, int] = {}
		var files: Dictionary[float, int] = {}
		var outer := _wall.outward(module)
		var center := _wall.center(module)
		for member in squad.members:
			if not WallPlaces.within_module(_wall, module, member.pos):
				continue
			var delta := member.pos - center
			var row := delta.dot(outer)
			var file := delta.dot(outer.orthogonal())
			assert_eq(absf(row), 16.0)
			assert_eq(absf(file), 16.0)
			rows[row] = rows.get(row, 0) + 1
			files[file] = files.get(file, 0) + 1
			for other in positions:
				assert_true(member.pos.distance_to(other) >= WallPlaces.CORNER_CLEARANCE)
			positions.append(member.pos)
		assert_eq(positions.size(), 4)
		assert_eq(rows, {-16.0: 2, 16.0: 2})
		assert_eq(files, {-16.0: 2, 16.0: 2})


func _assert_clear_between(first: SimSquad, second: SimSquad) -> void:
	for a in first.members:
		for b in second.members:
			assert_true(a.pos.distance_to(b.pos) >= a.def.radius + b.def.radius)


func test_wall_order_walks_a_formation_without_teleporting_and_reserves_its_corridor() -> void:
	var squad := _archers(Vector2(650.0, 400.0))
	var waiting := _archers(Vector2(650.0, 730.0))
	assert_true(_siege.mount(_world, squad, _wall.segments[0], 0, PackedInt32Array([0, 1])))
	var anchor := squad.anchor
	var start := squad.members[0].pos
	var order := SiegeCommand.create(1, SiegeCommand.Action.MOUNT, 2, [squad.id])
	assert_eq(order.validate(_world), "")
	order.apply(_world)
	assert_true(SiegeOrders.prepare(_world, squad))
	assert_true(squad.anchor != anchor and squad.wall_section == 0)
	assert_true(squad.wall_walk_path.has(2) and squad.wall_walk_path.has(3))
	assert_true(squad.members[0].pos.distance_to(start) < 16.0)
	assert_false(_siege.mount(_world, waiting, _wall.segments[2]))
	assert_empty(_world.validate())
	for i in 512:
		if squad.wall_walk_path.is_empty():
			break
		SquadAI.update(_world, squad)
	assert_eq(squad.wall_section, 2)
	assert_eq(squad.wall_modules, PackedInt32Array([2, 3]))
	assert_eq(_siege.works.defenders_on(_world, 2), 4)
	assert_eq(_siege.works.defenders_on(_world, 3), 4)
	_assert_two_by_two(squad)
	assert_true(_siege.mount(_world, waiting, _wall.segments[0]))
	assert_empty(_world.validate())


func test_broken_corridor_cannot_be_crossed_or_reserved_after_breach() -> void:
	var squad := _archers(Vector2(650.0, 400.0))
	assert_true(_siege.mount(_world, squad, _wall.segments[0], 0, PackedInt32Array([0, 1])))
	assert_false(
		WallPlaces.begin_walk(_world, squad, _wall.segments[_wall.gate_index + 1]),
		"gate blocks the walk"
	)
	assert_true(WallPlaces.begin_walk(_world, squad, _wall.segments[2]))
	var wall_in_front := _wall.segments[3]
	var hp := squad.members[0].hp
	_siege.damage_wall(_world, wall_in_front, wall_in_front.hp)
	assert_true(squad.wall_walk_path.is_empty())
	assert_eq(squad.wall_section, -1)
	assert_eq(squad.members[0].hp, hp, "impending breach was still empty")
	assert_empty(_world.validate())
