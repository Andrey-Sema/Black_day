extends TestCase
## Attackers in an open breach find their way in (0.21.0, the double-wall audit): a breach in the
## corner section of the keep's front wall opens onto the north run of its ring, and the way to
## the keep, judged straight, was blocked at every step; whole squads stood in the breach.


func test_a_corner_breach_leads_round_the_ring_run_into_the_courtyard() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.from_replay(db, BattleSetup.endless_replay(23, 1, 0))
	var wall := world.siege.fortress
	assert_true(wall.ring != null, "the march keep has a ring")
	for i in 5:
		wall.segments[i].hp = 0
	var radius := 9.0
	var at := Vector2(wall.x + wall.half_width + radius, 45.0)
	var keep := world.siege.keep.point
	for step in 400:
		var goal := wall.ground_goal(at, keep, radius)
		at = wall.ground_step(at, at.move_toward(goal, 3.0), radius)
	assert_true(at.x < wall.x - wall.half_width, "through the breach: %s" % at)
