extends TestCase
## Wall geometry of SiegeFortress: how bodies are stopped by masonry, pass a gate or a breach,
## are routed around the wall and kept on the wall walk.

const RADIUS: float = 10.0

var _wall: SiegeFortress


func before_each() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	_wall = SiegeFortress.new(db.siege, BattleSetup.FIELD)


func test_intact_masonry_stops_a_body_at_its_face() -> void:
	var section := _wall.segments[0]
	var outer := _wall.x + _wall.half_width + RADIUS
	var origin := Vector2(outer + 40.0, section.center())
	var stopped := _wall.ground_step(origin, Vector2(_wall.x, section.center()), RADIUS)
	assert_eq(stopped, Vector2(outer, section.center()), "halted at the outer face")
	var along := _wall.ground_step(origin, origin + Vector2(-10.0, 15.0), RADIUS)
	assert_eq(along, origin + Vector2(-10.0, 15.0), "free movement outside the wall strip")
	var inside := Vector2(_wall.x - 2.0, section.center())
	var pushed := _wall.ground_step(inside, inside + Vector2(5.0, 0.0), RADIUS)
	assert_eq(pushed.x, _wall.x - _wall.half_width - RADIUS, "a body in the masonry is pushed out")


func test_an_open_gate_and_a_breach_let_bodies_through_their_band() -> void:
	var gate := _wall.segments[_wall.gate_index]
	var outer := _wall.x + _wall.half_width + RADIUS
	var origin := Vector2(outer + 20.0, gate.center())
	var goal := Vector2(_wall.x - 200.0, gate.center())
	assert_eq(_wall.ground_step(origin, goal, RADIUS).x, outer, "a shut gate blocks")
	gate.leaves_open = true
	assert_eq(_wall.ground_step(origin, goal, RADIUS), goal, "an open gate lets through")
	var squeezed := _wall.ground_step(origin, Vector2(goal.x, gate.band.y + 50.0), RADIUS)
	assert_eq(squeezed.y, gate.center() + 25.0 - RADIUS, "kept inside the baked arch")
	var shoulder := Vector2(0.0, 26.0)
	assert_eq(_wall.ground_step(origin + shoulder, goal + shoulder, RADIUS).x, outer)
	assert_true(_wall.blocks_line(origin + shoulder, goal + shoulder, 0.0))
	var section := _wall.segments[0]
	var wide := Vector2(outer + 20.0, section.center())
	section.damage(section.max_hp)
	assert_true(section.passable(), "a breach")
	var through := _wall.ground_step(wide, Vector2(_wall.x - 200.0, section.center()), RADIUS)
	assert_eq(through.x, _wall.x - 200.0, "a breach lets through")


func test_a_waypoint_inside_the_arch_does_not_force_a_squad_through_it() -> void:
	var gate := _wall.segments[_wall.gate_index]
	gate.leaves_open = true
	var inside := _wall.center(gate) + Vector2(-12.0, 4.0)
	var waypoint := _wall.center(gate) + Vector2(-9.0, -8.0)
	assert_eq(_wall.ground_goal(inside, waypoint, RADIUS), waypoint)
	assert_eq(_wall.ground_step(inside, waypoint, RADIUS), waypoint)


func test_routes_lead_to_the_nearest_way_in() -> void:
	var section := _wall.segments[0]
	var origin := Vector2(_wall.x + 300.0, section.center())
	var inside := Vector2(_wall.x - 300.0, section.center())
	var same_side := Vector2(_wall.x + 500.0, 40.0)
	assert_eq(_wall.ground_goal(origin, same_side, RADIUS), same_side, "no wall in the way")
	var no_way := _wall.ground_goal(origin, inside, RADIUS)
	assert_eq(no_way, Vector2(_wall.x + _wall.half_width + RADIUS, inside.y), "wait at the face")
	assert_eq(_wall.nearest_passage(origin, inside, RADIUS), null)
	var gate := _wall.segments[_wall.gate_index]
	gate.leaves_open = true
	assert_eq(_wall.nearest_passage(origin, inside, RADIUS), gate)
	var entry := _wall.ground_goal(origin, inside, RADIUS)
	assert_eq(entry, Vector2(_wall.x + _wall.half_width + RADIUS + 4.0, gate.center()))
	var at_gate := Vector2(entry.x, gate.center())
	var beyond := _wall.ground_goal(at_gate, inside, RADIUS)
	assert_true(beyond.x < _wall.x, "at the gate the route goes on through it")
	assert_eq(_wall.ground_goal(at_gate, Vector2(inside.x, gate.center()), RADIUS).y, gate.center())


func test_wall_walk_and_crossing_points() -> void:
	var section := _wall.segments[1]
	var walk := _wall.walk_step(1, Vector2(_wall.x + 500.0, -500.0), RADIUS)
	assert_eq(walk.x, _wall.x + maxf(0.0, _wall.half_width - RADIUS), "kept on the walk")
	# The walk runs on over standing neighbours (0.18.0); a breach cuts it.
	assert_eq(walk.y, _wall.walk_run(1).x + RADIUS, "kept on the standing wall walk")
	_wall.segments[0].hp = 0
	walk = _wall.walk_step(1, Vector2(_wall.x, section.band.x - 80.0), RADIUS)
	assert_eq(walk.y, section.band.x + RADIUS, "a breach next door ends the walk")
	var a := Vector2(_wall.x - 100.0, 100.0)
	var b := Vector2(_wall.x + 100.0, 300.0)
	assert_near(_wall.crossing_y(a, b), 200.0, 0.001, "the line meets the wall halfway")
	assert_near(_wall.crossing_y(a, Vector2(a.x, 500.0)), a.y, 0.001, "a line along the wall")
	assert_eq(_wall.section_at(-50.0), _wall.segments[0], "clamped to the first section")
	assert_eq(_wall.section_at(1.0e6), _wall.segments.back(), "and to the last")


func test_a_body_in_the_opening_occupies_the_section() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var gate := _wall.segments[_wall.gate_index]
	var guard := SimUnit.new(1, db.get_unit(&"swordsman"), 0, Vector2(_wall.x, gate.center()))
	var units: Array[SimUnit] = [guard]
	assert_true(_wall.occupied(gate, units), "standing in the gateway")
	assert_false(_wall.occupied(_wall.segments[0], units), "another section is free")
	guard.z = _wall.height
	assert_false(_wall.occupied(gate, units), "a soldier on the walk does not block the gate")
	guard.z = 0.0
	guard.pos.x = _wall.x + _wall.half_width + guard.def.radius + 1.0
	assert_false(_wall.occupied(gate, units), "just outside the gateway")
