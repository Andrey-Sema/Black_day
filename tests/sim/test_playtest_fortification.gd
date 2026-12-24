extends TestCase
## Fortification regressions reported during the 0.20 playtest: actual stairs, collision,
## joined walls, long formations and the cycle of a rebuilt gate.

const ACTION := SiegeCommand.Action

var _db: GameDB
var _world: SimWorld
var _siege: SiegeBattle
var _wall: SiegeFortress


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_world = SimWorld.new(_db, 77, BattleSetup.FIELD)
	_siege = SiegeBattle.new(_db.siege, BattleSetup.FIELD)
	_world.siege = _siege
	_wall = _siege.fortress


func _spawn(kind: StringName, point: Vector2, team: int = 0) -> SimSquad:
	return _world.spawn_squad(kind, team, point, Vector2.RIGHT if team == 0 else Vector2.LEFT)


func _run(ticks: int) -> void:
	for i in ticks:
		_world.step()


func test_reconstructed_gate_clears_mechanism_failure_and_can_break_again() -> void:
	var gate := _wall.segments[_wall.gate_index]
	_siege.incidents = SiegeIncidents.new(_db.rules.events, {"gate_broken": true})
	_siege.incidents.install(_world)
	assert_true(gate.passable(), "traitors open it")
	_siege.damage_wall(_world, gate, gate.hp)
	assert_eq(gate.gate_state(), SiegeSegment.GateState.BROKEN)
	_siege.repair_wall(_world, gate, 100)
	assert_eq(gate.gate_state(), SiegeSegment.GateState.SHUT)
	assert_false(_siege.incidents.gate_broken)
	_siege.set_gate(_world, ACTION.OPEN_GATE)
	assert_true(gate.passable())
	_siege.set_gate(_world, ACTION.CLOSE_GATE)
	assert_false(gate.passable())
	_siege.damage_wall(_world, gate, gate.hp)
	assert_eq(gate.gate_state(), SiegeSegment.GateState.BROKEN)


func test_all_closed_sections_block_cavalry_including_section_eight() -> void:
	var wall := SiegeFortress.new(_db.siege, _db.siege.march_field())
	for section in wall.segments:
		for kind: StringName in [&"pikeman", &"scout_rider", &"gendarme"]:
			var radius := _db.get_unit(kind).radius
			var inside := wall.face(section, 0, 80.0)
			var outside := wall.face(section, 1, 80.0)
			assert_true(wall.ground_step(inside, outside, radius).x < wall.x)
			assert_true(wall.ground_step(outside, inside, radius).x > wall.x)


func test_dismount_lands_inside_and_avoids_occupied_formation() -> void:
	var section := _wall.segments[1]
	var point := _wall.face(section, 0, 55.0)
	var left := _world.spawn_squad(&"archer", 0, point, Vector2.RIGHT, 4)
	var right := _world.spawn_squad(&"archer", 0, point + Vector2(-200.0, 0.0), Vector2.RIGHT, 4)
	assert_true(_siege.mount(_world, left, section))
	assert_true(_siege.mount(_world, right, section))
	_siege.dismount(_world, left, 0)
	_siege.dismount(_world, right, 0)
	for a in left.members:
		assert_true(a.pos.x + a.def.radius < _wall.x - _wall.half_width)
		for b in right.members:
			assert_true(a.pos.distance_to(b.pos) >= a.def.radius + b.def.radius)


func test_order_moves_grounded_swordsmen_clear_after_coming_off_the_wall() -> void:
	var section := _wall.segments[1]
	_spawn(&"militia", Vector2(2400, section.center()), 1)
	var sword := _spawn(&"swordsman", _wall.face(section, 0, 110.0))
	assert_true(_siege.mount(_world, sword, section))
	var at := _wall.face(section, 0, 185.0)
	assert_true(_world.queue_command(MoveCommand.create(1, [sword.id], at)))
	_run(220)
	assert_eq(sword.wall_section, -1)
	assert_true(sword.anchor.distance_to(at) < 10.0, str(sword.anchor))
	for member in sword.members:
		assert_eq(member.z, 0.0)
		assert_false(member.rampart_slot.is_finite())
		assert_true(member.pos.x < _wall.x - _wall.half_width)


func test_a_ground_move_onto_the_masonry_keeps_swordsmen_on_their_side() -> void:
	var section := _wall.segments[1]
	_spawn(&"militia", Vector2(2400, section.center()), 1)
	var sword := _spawn(&"swordsman", _wall.face(section, 0, 120.0))
	var lip := Vector2(_wall.x + 3.0, section.center())
	assert_true(_world.queue_command(MoveCommand.create(1, [sword.id], lip)))
	_run(220)
	var inner_edge := _wall.x - _wall.half_width - sword.def.radius
	assert_true(sword.anchor.x < inner_edge - 1.0, "leave a margin for the formation")
	assert_true(sword.anchor.x > inner_edge - 8.0, "move to the safe edge, not away from the wall")
	assert_eq(sword.order, SimSquad.Order.NONE)
	assert_false(_siege.warning_log.has("A squad cannot get through the wall: open the gate"))
	var courtyard := _wall.face(section, 0, 185.0)
	assert_true(_world.queue_command(MoveCommand.create(_world.tick + 1, [sword.id], courtyard)))
	_run(220)
	assert_true(sword.anchor.distance_to(courtyard) < 10.0, str(sword.anchor))


func test_swordsmen_walk_around_the_inner_end_of_a_joined_wall() -> void:
	var section := _wall.segments[1]
	_spawn(&"militia", Vector2(2400, section.center()), 1)
	var junction := _siege.works.snap(_wall.face(section, 0, 75.0), true)
	assert_true(_siege.works.build_wall(junction, true) != null)
	var start := _wall.face(section, 0, 22.0) + Vector2.UP * 49.0
	var sword := _spawn(&"swordsman", start)
	var at := start + Vector2.DOWN * 98.0
	assert_true(_world.queue_command(MoveCommand.create(1, [sword.id], at)))
	_run(480)
	assert_true(sword.anchor.distance_to(at) < 10.0, str(sword.anchor))
	for member in sword.members:
		assert_true(member.pos.x + member.def.radius <= _wall.x - _wall.half_width)


func test_packed_posts_on_twelve_and_thirteen_do_not_stack_at_map_edge() -> void:
	var wall := SiegeFortress.new(_db.siege, _db.siege.march_field())
	for label: int in [12, 13]:
		var index := label * SiegeFortress.FRONT_MODULES_PER_LANE - 1
		var point := wall.face(wall.segments[index], 0, 170.0)
		var boxes: Array[Rect2] = []
		for i in 25:
			boxes.append(Rect2(-60.0, -40.0, 70.0, 80.0))
		var field := CampaignDeployment.deployment_space(wall, point)
		var posts := PostBlocks.arrange(field, boxes, [], point, Vector2.RIGHT)
		var used: Array[Rect2] = []
		for post in posts:
			var block := Rect2(boxes[0].position + post, boxes[0].size)
			for other in used:
				assert_false(other.intersects(block), "stacked posts on section %d" % label)
			assert_true(wall.bounds.encloses(block))
			assert_true(block.end.x < wall.x - wall.half_width)
			used.append(block)


func test_gate_opening_matches_the_arch_but_a_destroyed_gate_opens_the_section() -> void:
	_march_world()
	var gate := _wall.segments[_wall.gate_index]
	var radius := _db.get_unit(&"gendarme").radius
	var extent := _wall.half_width + radius
	assert_true(_world.queue_command(SiegeCommand.create(1, ACTION.OPEN_GATE)))
	_run(1)
	for side: float in [-1.0, 1.0]:
		for flank: float in [-1.0, 1.0]:
			var start := _wall.center(gate) + Vector2(side * 140.0, flank * 36.0)
			var finish := start - Vector2(side * 280.0, 0.0)
			assert_eq(_wall.ground_step(start, finish, radius).x, _wall.x + side * extent)
			assert_true(_wall.blocks_line(start, finish, 0.0))
			var straight := Vector2(0.0, flank * 36.0)
			assert_eq(
				_wall.ground_step(start - straight, finish - straight, radius), finish - straight
			)
			assert_false(_wall.blocks_line(start - straight, finish - straight, 0.0))
	# The 64 px gate module no longer contains y=36. Test a cavalry-sized
	# body that fits the broken module, but not the intact arch's narrower opening.
	var clearance := ((gate.band.y - gate.band.x) * 0.5 + _wall.gate_half_opening) * 0.5
	var flank_start := _wall.center(gate) + Vector2(-140.0, clearance - radius)
	var flank_finish := flank_start + Vector2(280.0, 0.0)
	assert_eq(_wall.ground_step(flank_start, flank_finish, radius).x, _wall.x - extent)
	_siege.damage_wall(_world, gate, gate.hp)
	assert_eq(_wall.ground_step(flank_start, flank_finish, radius), flank_finish)


func test_cavalry_orders_respect_the_bands_next_to_section_eight() -> void:
	_march_world()
	var sections := _wall.segments
	# Probe the same physical place as the original section 8 report, not its retired ID.
	var legacy_side := 7 * SiegeFortress.FRONT_MODULES_PER_LANE
	for kind: StringName in [&"scout_rider", &"gendarme"]:
		for side: float in [-1.0, 1.0]:
			for index in range(legacy_side - 1, legacy_side + 3):
				var center := sections[index].center()
				_ride_across_frontage(kind, side, center, 0.0, 0)
			for seam: float in [sections[legacy_side].band.x, sections[legacy_side + 1].band.y]:
				_ride_across_frontage(kind, side, seam, -35.0, 0)
				_ride_across_frontage(kind, side, seam, 35.0, 0)


func test_cavalry_orders_cross_only_the_open_neighbour_of_section_eight() -> void:
	# The same order aimed across Section 8 succeeds via an actual opening on either side.
	_march_world()
	var legacy_side := 7 * SiegeFortress.FRONT_MODULES_PER_LANE
	var center := _wall.segments[legacy_side + 1].center()
	var right_gate := _wall.segments.size() - _wall.gate_index
	for label: int in [legacy_side + 1, right_gate]:
		for side: float in [-1.0, 1.0]:
			_ride_across_frontage(&"scout_rider", side, center, 35.0, label)


func _ride_across_frontage(
	kind: StringName, side: float, line: float, diagonal: float, open_label: int
) -> void:
	_march_world()
	var opening := _wall.segment(open_label - 1)
	var through_gate := opening != null and opening.gate
	if through_gate:
		assert_true(_world.queue_command(SiegeCommand.create(1, ACTION.OPEN_GATE, opening.index)))
	elif opening != null:
		_siege.damage_wall(_world, opening, opening.hp)
	var start := Vector2(_wall.x + side * 180.0, line - diagonal)
	var goal := Vector2(_wall.x - side * 180.0, line + diagonal)
	var team := int(side > 0.0 and open_label == 0)
	_world.attacker_controlled = team == 1
	var rider := _spawn(kind, start, team)
	assert_true(_world.queue_command(MoveCommand.create(1, [rider.id], goal)))
	var route := "%s from %s to %s, opening %d" % [kind, start, goal, open_label]
	# Eight horses fit only one abreast in the intact arch. Breaches keep the original limit.
	var time_limit := 360 if through_gate else 220
	for tick in time_limit:
		_world.step()
		if not _legal_crossing(rider.prev_anchor, rider.anchor, rider.def.radius, open_label):
			fail("anchor crossed closed masonry: " + route)
			return
		for member in rider.members:
			if not _legal_crossing(member.prev_pos, member.pos, member.def.radius, open_label):
				fail("member crossed closed masonry: " + route)
				return
	assert_true(rider.anchor.distance_to(start) > 100.0, "order moved the squad: " + route)
	if open_label > 0:
		assert_true(rider.anchor.distance_to(goal) < 10.0, "ride via the opening: " + route)
		for member in rider.members:
			assert_true(_wall.side(member.pos) == -side, "all riders got through: " + route)


func _legal_crossing(before: Vector2, after: Vector2, radius: float, open_label: int) -> bool:
	if _wall.side(before) == _wall.side(after):
		return true
	var crossing := _wall.crossing_y(before, after)
	var section := _wall.section_at(crossing)
	return section.index + 1 == open_label and _wall.passage_contains(section, crossing, radius)


func test_cavalry_goes_around_both_pieces_of_the_joint_at_section_eight() -> void:
	for side: float in [-1.0, 1.0]:
		_ride_around_joint(side)


func _ride_around_joint(side: float) -> void:
	_march_world()
	var section := _wall.segments[7 * SiegeFortress.FRONT_MODULES_PER_LANE]
	var depth := _siege.catalog.number("field_wall_length")
	var outward := Vector2(side, 0.0)
	var face := _wall.center(section) + outward * _wall.half_width
	var joint := face + outward * depth * 0.5
	for offset: float in [4.0, depth - 4.0]:
		var command := SiegeCommand.create(
			_world.tick + 1, ACTION.BUILD_WALL, -1, [], SiegeCommand.WALL_ACROSS
		)
		command.point = joint + outward * offset
		assert_true(_world.queue_command(command))
		_run(1)
	var works := _siege.works
	assert_eq(works.walls.size(), 2)
	if works.walls.size() != 2:
		return
	var first := works.wall_rect(works.walls[0])
	var second := works.wall_rect(works.walls[1])
	assert_near(first.get_center().x, joint.x, 0.01)
	assert_near(second.get_center().x, joint.x + side * depth, 0.01)
	var start := face + outward * 44.0 + Vector2.UP * 80.0
	var goal := start + outward * 42.0 + Vector2.DOWN * 160.0
	var squad := _spawn(&"scout_rider", start)
	assert_true(_world.queue_command(MoveCommand.create(_world.tick + 1, [squad.id], goal)))
	for tick in 360:
		_world.step()
		for unit in squad.members:
			if (
				first.has_point(unit.pos)
				or second.has_point(unit.pos)
				or _wall.side(unit.pos) != side
			):
				fail("rider entered masonry at the joint: %s" % unit.pos)
				return
	assert_true(squad.anchor.distance_to(goal) < 10.0, "the squad rode around the far end")


func _march_world() -> void:
	var bounds := _db.siege.march_field()
	_world = SimWorld.new(_db, 77, bounds)
	_siege = SiegeBattle.new(_db.siege, bounds)
	_world.siege = _siege
	_wall = _siege.fortress
	_spawn(&"militia", Vector2(150.0, 40.0)).stance = SimSquad.Stance.HOLD_GROUND
	_spawn(&"militia", Vector2(3300.0, 1500.0), 1).stance = SimSquad.Stance.HOLD_GROUND
