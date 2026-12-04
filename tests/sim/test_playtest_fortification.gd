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
		var point := wall.face(wall.segments[label - 1], 0, 170.0)
		var used := PackedVector2Array()
		for i in 25:
			var destination := CampaignDeployment.field_post(wall, point, i, 25)
			assert_false(used.has(destination), "duplicate muster post on section %d" % label)
			assert_true(wall.bounds.has_point(destination))
			assert_true(destination.x < wall.x - wall.half_width)
			used.append(destination)
