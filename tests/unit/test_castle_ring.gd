extends TestCase
## Static geometry, direct commands and one impact each. No simulated siege.

const RADIUS: float = 12.0

var _db: GameDB
var _world: SimWorld
var _siege: SiegeBattle
var _wall: SiegeFortress


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	var bounds := _db.siege.march_field()
	_world = SimWorld.new(_db, 52, bounds)
	_siege = SiegeBattle.new(_db.siege, bounds)
	_world.siege = _siege
	_wall = _siege.fortress


func test_keep_inside_four_uniform_corners_and_four_distinct_gates() -> void:
	var ring := _wall.ring
	assert_true(ring.courtyard.has_point(_siege.keep.point))
	var gates: PackedInt32Array = []
	for section in _wall.segments + ring.pieces:
		if section.gate:
			gates.append(section.index)
			assert_eq(_wall.segment(section.index), section)
	assert_eq(gates.size(), 4)
	assert_eq(ring.corners.size(), 4)
	for run: int in [SiegeRing.TOP, SiegeRing.BOTTOM]:
		var count := 0
		for piece in ring.pieces:
			if ring.run_of(piece) == run:
				count += 1
				assert_near(ring.rect(piece).size.y, _wall.half_width * 2.0, 0.01)
				assert_near(ring.rect(piece).size.x, ring.module_span, 0.01)
		assert_eq(count, roundi(_db.siege.number("march_side_modules")))
	for front in _wall.segments:
		assert_near(front.band.y - front.band.x, ring.module_span, 0.01)
	for piece in ring.pieces:
		assert_near(piece.band.y - piece.band.x, ring.module_span, 0.01)


func test_big_ring_modules_are_half_of_an_authored_wall_span() -> void:
	var authored := roundi(_db.siege.number("march_sections"))
	var width := _db.siege.number("section_depth") * 0.5
	assert_eq(_wall.segments.size(), authored * 2)
	assert_near(_wall.ring.module_span, width, 0.01)
	assert_eq(_wall.segments[_wall.gate_index].gate_state(), SiegeSegment.GateState.SHUT)
	var original := SiegeFortress.new(_db.siege, _db.siege.march_field(), true)
	assert_eq(original.bounds, _wall.bounds)
	assert_eq(original.segments.size(), authored)
	assert_near(original.ring.module_span, width * 2.0, 0.01)


## The castle's size is data: a deeper and taller one keeps the front wall, whole modules, a
## court half as large again and gates that let a soldier through on both sides.
func test_a_larger_castle_is_only_numbers() -> void:
	var small := _wall.ring.courtyard.get_area()
	_db.siege.rules["march_sections"] = 17.0
	_db.siege.rules["march_side_modules"] = 24.0
	_db.siege.rules["march_rear"] = 512.0
	for field: Rect2 in [_db.siege.march_field(), _db.siege.march_field(true, true)]:
		var wall := SiegeFortress.new(_db.siege, field)
		assert_near(wall.x, _wall.x, 0.01)
		assert_eq(wall.segments.size(), 34)
		assert_eq(wall.ring.pieces.size(), 24 * 2 + 34)
		assert_near(wall.ring.module_span, 64.0, 0.01)
		assert_true(wall.ring.courtyard.get_area() > small * 1.5)
		assert_true(wall.ring.rear_x - wall.half_width > field.position.x)
		for gate in wall.gates:
			assert_true(field.has_point(wall.center(gate)))
			gate.hp = 0
			var step := Vector2(120.0, 0.0)
			var at := wall.center(gate)
			assert_eq(wall.ground_step(at - step, at + step, RADIUS), at + step)


func test_both_side_walls_and_rear_block_until_breached() -> void:
	for run: int in [SiegeRing.TOP, SiegeRing.REAR, SiegeRing.BOTTOM]:
		var section := _piece(run, false)
		var center := _wall.center(section)
		var axis := Vector2.RIGHT if run == SiegeRing.REAR else Vector2.DOWN
		var from := center - axis * 100.0
		var to := center + axis * 100.0
		assert_true(_wall.blocks_line(from, to, 0.0))
		assert_false(_wall.blocks_line(from, to, _wall.height))
		assert_false(_wall.ground_step(from, to, RADIUS).is_equal_approx(to))
		_siege.damage_wall(_world, section, section.hp)
		assert_eq(_wall.ground_step(from, to, RADIUS), to)
		assert_false(_wall.blocks_line(from, to, 0.0))


func test_back_gate_opens_only_the_arch_and_routes_a_ground_order() -> void:
	var gate := _piece(SiegeRing.REAR, true)
	var from := _wall.center(gate) - Vector2(115.0, 0.0)
	var to := from + Vector2(250.0, 0.0)
	assert_true(_wall.blocks_line(from, to, 0.0))
	_siege.set_gate(_world, SiegeCommand.Action.OPEN_GATE, gate.index)
	assert_true(gate.passable())
	assert_eq(_wall.ground_step(from, to, RADIUS), to)
	var shoulder := Vector2(0.0, 31.0)
	assert_true(_wall.blocks_line(from + shoulder, to + shoulder, 0.0))
	assert_false(_wall.ground_step(from + shoulder, to + shoulder, RADIUS).is_equal_approx(to))
	assert_false(_wall.ground_goal(from + shoulder, to + shoulder, RADIUS).is_equal_approx(to))
	_siege.set_gate(_world, SiegeCommand.Action.CLOSE_GATE, gate.index)
	assert_false(gate.passable())


func test_back_wall_stops_a_low_bolt_and_can_be_hit_by_artillery() -> void:
	var section := _piece(SiegeRing.REAR, false)
	var at := _wall.center(section)
	var origin := at - Vector2(70.0, 0.0)
	var target := at + Vector2(70.0, 0.0)
	var shooter := SimUnit.new(12, _db.get_unit(&"arquebusier"), 1, origin)
	var shot := _world.projectiles.acquire()
	shot.setup(31, shooter, target, 0, 5)
	var query: Array[SimUnit] = []
	for i in range(1, 5):
		_world.tick = i
		Combat.resolve_impacts(_world, query)
	assert_true(_world.projectiles.active.is_empty(), "the rear wall stopped the shot early")
	var before := section.hp
	var cannon := SiegeShot.new(SiegeShot.Target.WALL, 1, origin, at, 0, 1, 150)
	cannon.section = section.index
	_siege.shots.append(cannon)
	SiegeWarfare.update(_world, _siege)
	assert_true(section.hp < before, "rear wall has independent HP")


func test_infantry_outside_rear_wall_hits_the_wall_not_the_keep() -> void:
	var section := _piece(SiegeRing.REAR, false)
	var start := _wall.face(section, 1, 12.0)
	var squad := _world.spawn_squad(&"swordsman", 1, start, Vector2.RIGHT, 1)
	var fighter := squad.members[0]
	var wall_hp := section.hp
	var keep_hp := _siege.keep.hp
	assert_true(WallAssault.strike(_world, fighter, squad))
	assert_true(section.hp < wall_hp)
	assert_eq(_siege.keep.hp, keep_hp)


func test_a_pair_is_adjacent_on_one_run_but_never_turns_the_corner() -> void:
	var ring := _wall.ring
	assert_true(_wall.adjacent(ring.pieces[0], ring.pieces[1]))
	assert_false(_wall.adjacent(ring.pieces[ring.side_pieces - 1], ring.pieces[ring.side_pieces]))
	var top := ring.pieces[0]
	var rear := ring.pieces[ring.side_pieces]
	assert_eq(_wall.position_on(top, top.center(), 10.0), _wall.center(top) + Vector2.UP * 10.0)
	assert_eq(
		_wall.position_on(rear, rear.center(), 10.0), _wall.center(rear) + Vector2.LEFT * 10.0
	)


func test_the_old_wide_walls_save_preserves_damage_after_cutting() -> void:
	var ring := _wall.ring
	var state := CampaignState.start(_db, 52, AssaultDirector.Difficulty.VETERAN, 0)
	var legacy_siege := SiegeBattle.new(_db.siege, _db.siege.march_field(), true)
	state.fort = CampaignFort.snapshot(legacy_siege)
	var legacy: Array = state.fort["perimeter"]
	legacy[0] = 0
	legacy[1] = 317
	var decoded := CampaignCodec.decode(CampaignCodec.encode(state), _db)
	if decoded == null:
		fail("old wide-return checkpoint failed to load")
		return
	CampaignFort.restore(_siege, decoded.fort)
	# Each old wide piece hands its damage to the short modules that replace it.
	for i in 4:
		var old := ring.old_index(i, SiegeRing.WIDE_SIDE_PIECES)
		assert_true(old <= 1, "the first short modules come from the first wide pieces")
		assert_eq(ring.pieces[i].hp, 0 if old == 0 else 317)
	assert_eq(ring.pieces[0].hp, 0)
	assert_eq(ring.pieces[3].hp, 317)
	assert_eq((CampaignFort.snapshot(_siege)["perimeter"] as Array).size(), ring.pieces.size())


func test_opening_one_corner_piece_leaves_the_crossing_wall_solid() -> void:
	var ring := _wall.ring
	var corner := ring.pieces[ring.side_pieces]
	_siege.damage_wall(_world, corner, corner.hp)
	var line := Vector2(ring.rear_x - 100.0, ring.north_y)
	assert_false(
		_wall.ground_step(line, line + Vector2(200.0, 0.0), RADIUS).is_equal_approx(
			line + Vector2(200.0, 0.0)
		)
	)


func _piece(run: int, gate: bool) -> SiegeSegment:
	for piece in _wall.ring.pieces:
		if _wall.ring.run_of(piece) == run and piece.gate == gate:
			if run == SiegeRing.REAR:
				if piece.center() > _wall.ring.north_y + _wall.half_width + RADIUS:
					return piece
				continue
			if piece.center() < (_wall.x + _wall.ring.rear_x) * 0.5:
				if piece.center() > _wall.ring.rear_x + _wall.half_width:
					return piece
	return null


func test_indexed_perimeter_matches_the_linear_collision_reference() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5397
	for legacy: bool in [false, true]:
		var wall := SiegeFortress.new(_db.siege, _db.siege.march_field(), legacy)
		var ring := wall.ring
		for piece in ring.pieces:
			piece.leaves_open = piece.gate and piece.index % 2 == 0
			if not piece.gate and piece.index % 7 == 0:
				piece.hp = 0
		for i in 2400:
			var piece := ring.pieces[i % ring.pieces.size()]
			var joint := ring.position_on(piece, piece.band.x)
			var radius := float(i % 24)
			var shift := Vector2(rng.randf_range(-180.0, 180.0), rng.randf_range(-180.0, 180.0))
			var to := (
				joint + Vector2(rng.randf_range(-180.0, 180.0), rng.randf_range(-180.0, 180.0))
			)
			var from := joint + shift
			if i % 5 == 0:
				to.y = from.y
			if i % 7 == 0:
				to.x = from.x
			assert_eq(
				ring._first_contact(from, to, radius), _linear_contact(ring, from, to, radius)
			)


func _linear_contact(ring: SiegeRing, a: Vector2, b: Vector2, radius: float) -> float:
	var best := 1.0
	for piece in ring.pieces:
		if piece.hp <= 0:
			continue
		if piece.gate and piece.passable():
			var gap := minf(ring.opening, (piece.band.y - piece.band.x) * 0.5)
			var start := Vector2(piece.band.x, piece.center() - gap)
			var end := Vector2(piece.center() + gap, piece.band.y)
			best = minf(best, SiegeRing._contact(a, b, ring._rect_for(piece, start).grow(radius)))
			best = minf(best, SiegeRing._contact(a, b, ring._rect_for(piece, end).grow(radius)))
		else:
			best = minf(best, SiegeRing._contact(a, b, ring.rect(piece).grow(radius)))
	return best
