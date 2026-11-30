extends TestCase
## Going round the line (Flanking): soldiers held up behind their own front rank walk round
## it instead of waiting for the whole fight.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_a_held_up_soldier_goes_round_on_the_side_of_his_foe() -> void:
	var world := SimWorld.new(db, 3, BattleSetup.FIELD)
	var squad := world.spawn_squad(&"swordsman", 0, Vector2(800, 500), Vector2.RIGHT)
	var foe := world.spawn_squad(&"swordsman", 1, Vector2(900, 400), Vector2.LEFT).members[0]
	squad.mode = SimSquad.Mode.ENGAGE
	var unit := squad.members[squad.members.size() - 1]
	foe.pos = Vector2(900, unit.pos.y + 20.0)  # just right of him on the screen: below
	assert_eq(Flanking.side(unit, squad, foe), -1, "he stands on the foe's left (-y): round there")
	unit.still_ticks = 5
	for i in Flanking.BLOCKED_TICKS:
		world.tick += 1
		Flanking.track(world, unit, squad, foe)
	assert_true(Flanking.active(world, unit), "held up long enough: he goes round")
	assert_eq(unit.flank_side, -1)
	var step := Flanking.waypoint(unit, squad, foe, foe.pos) - unit.pos
	assert_true(step.y < 0.0 and absf(step.y) > absf(step.x), "mostly sideways, to the left")
	unit.pos.y = foe.pos.y - Flanking.clearance(unit, foe) - 1.0
	assert_eq(Flanking.waypoint(unit, squad, foe, foe.pos), foe.pos, "clear: straight at him")
	world.tick += Flanking.FLANK_TICKS
	assert_false(Flanking.active(world, unit), "for a while only")
	for i in Flanking.BLOCKED_TICKS:
		world.tick += 1
		Flanking.track(world, unit, squad, foe)
	assert_false(Flanking.active(world, unit), "and not again at once")


func test_holding_bracing_and_shooting_squads_stay_in_line() -> void:
	var world := SimWorld.new(db, 3, BattleSetup.FIELD)
	var holding := world.spawn_squad(&"swordsman", 0, Vector2(800, 500), Vector2.RIGHT)
	var archers := world.spawn_squad(&"archer", 0, Vector2(800, 800), Vector2.RIGHT)
	var foe := world.spawn_squad(&"swordsman", 1, Vector2(900, 500), Vector2.LEFT).members[0]
	holding.mode = SimSquad.Mode.ENGAGE
	holding.stance = SimSquad.Stance.HOLD_GROUND
	archers.mode = SimSquad.Mode.ENGAGE
	for squad: SimSquad in [holding, archers]:
		var unit := squad.members[0]
		unit.still_ticks = 5
		for i in Flanking.BLOCKED_TICKS * 2:
			world.tick += 1
			Flanking.track(world, unit, squad, foe)
		assert_false(Flanking.active(world, unit), "%s stays" % squad.def.id)


## Two squads one behind the other against one enemy squad: the rear squad's soldiers get
## into the fight round the front squad instead of standing behind it.
func test_a_second_line_gets_into_the_fight() -> void:
	var world := SimWorld.new(db, 5, BattleSetup.FIELD)
	world.spawn_squad(&"swordsman", 0, Vector2(1000, 600), Vector2.RIGHT)
	var rear := world.spawn_squad(&"swordsman", 0, Vector2(930, 600), Vector2.RIGHT)
	world.spawn_squad(&"greatsword", 1, Vector2(1090, 600), Vector2.LEFT)
	var fighting := {}
	var went_round := {}
	for i in SimWorld.TICK_RATE * 20:
		world.step()
		for unit in rear.members:
			if unit.flank_until > world.tick:
				went_round[unit.id] = true
			if unit.state == SimUnit.State.ATTACKING:
				fighting[unit.id] = true
	assert_false(went_round.is_empty(), "someone went round the front squad")
	assert_true(fighting.size() >= 2, "rear soldiers struck: %d" % fighting.size())
