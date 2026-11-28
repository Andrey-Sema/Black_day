extends TestCase
## The enemy's seven attack formations, its far spawn and the assault's extra gold.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_seven_formations_lay_out_different_shapes() -> void:
	var def := db.get_unit(&"swordsman")
	var shapes: Dictionary[String, bool] = {}
	for kind: int in AttackPlan.Kind.values():
		var plan := AttackPlan.new(kind as AttackPlan.Kind)
		var spots: Array[Vector2] = []
		for i in 6:
			spots.append(plan.place(def, 135.0 + i * 70.0))
		for spot in spots:
			assert_true(
				spot.x >= 80.0 and spot.x <= 700.0, "%s stays before the wall" % plan.title()
			)
			assert_true(absf(spot.y) <= 400.0, "%s stays near its lane" % plan.title())
		shapes[str(spots)] = true
	assert_eq(AttackPlan.NAMES.size(), 7)
	assert_eq(shapes.size(), 7, "every formation has its own shape")


func test_the_formation_answers_the_defence() -> void:
	assert_eq(AttackPlan.choose(Vector2i(10, 0), false, false, 0), AttackPlan.Kind.SCREEN)
	assert_eq(AttackPlan.choose(Vector2i(2, 4), false, false, 0), AttackPlan.Kind.LINE)
	assert_eq(AttackPlan.choose(Vector2i(2, 0), true, false, 0), AttackPlan.Kind.WEDGE)
	assert_eq(AttackPlan.choose(Vector2i(2, 0), false, true, 0), AttackPlan.Kind.PINCER)
	var drills: Dictionary[int, bool] = {}
	for turn in 5:
		drills[AttackPlan.choose(Vector2i.ZERO, false, false, turn)] = true
	assert_eq(drills.size(), 5, "otherwise the drill changes from wave to wave")
	var shield := AttackPlan.new(AttackPlan.Kind.SCREEN)
	assert_eq(shield.formation_for(db.get_unit(&"rondashier")), FormationDef.Kind.TURTLE)
	assert_eq(shield.formation_for(db.get_unit(&"archer")), FormationDef.Kind.LOOSE)


func test_waves_enter_at_the_far_edge_in_formation_with_extra_gold() -> void:
	var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(21, 1, 0))
	var director := world.commander
	var bonus := db.rules.director.assault_bonus_gold + db.rules.director.enemy_bonus_gold
	assert_eq(director.budget, db.rules.director.budget[1] + bonus, "+500 and +1200 gold")
	var guard := 0
	while director.waves == 0 and guard < SimWorld.TICK_RATE * 10:
		world.step()
		guard += 1
	assert_true(director.plan != null, "the wave picked an attack formation")
	var lanes: Dictionary[float, bool] = {}
	var nearest := INF
	for squad in world.squads:
		if squad.team == 1 and squad.carried_engine < 0:
			nearest = minf(nearest, squad.anchor.x)
			lanes[snappedf(squad.anchor.y, 1.0)] = true
	var edge := world.bounds.end.x
	assert_true(nearest > edge - 900.0, "the wave appears near the far edge (x %d)" % nearest)
	if director.plan.kind != AttackPlan.Kind.COLUMN:
		assert_true(lanes.size() > 1, "squads stand abreast, not in one file")
	assert_empty(world.validate())
