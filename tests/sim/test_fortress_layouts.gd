extends TestCase
## Fortress layouts: a hill slows the climb, a river is crossed on the causeway or slowly and
## adds a water gate, a double wall puts a palisade before the wall.


func _story_world(db: GameDB, id: String) -> SimWorld:
	var row := db.story.nodes[id]
	var state := CampaignState.start(db, DataConvert.to_int(row["seed"]), 1, 0)
	state.story_id = id
	state.duration = DataConvert.to_int(row["days"])
	state.challenge = 1
	assert_true(CampaignBattle.begin(state, false), id)
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


func test_river_fort_has_a_water_gate_and_a_causeway() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := _story_world(db, "sable_ford")
	var front := world.front
	assert_eq(front.layout, "river")
	var wall := world.siege.fortress
	assert_true(wall.segments[Battlefront.water_gate(wall)].gate, "the water gate")
	var rules := db.rules.front
	var across := wall.x + (rules.river_near + rules.river_far) * 0.5
	var gate_y := wall.segments[wall.gate_index].center()
	assert_near(front.layout_speed(Vector2(across, wall.bounds.position.y + 40)), rules.river_speed)
	assert_near(front.layout_speed(Vector2(across, gate_y)), 1.0, 0.001, "the causeway")
	assert_near(front.layout_speed(Vector2(wall.x + rules.river_far + 50, gate_y + 300)), 1.0)


func test_hill_and_double_wall_slow_the_approach() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var rules := db.rules.front
	var hill := _story_world(db, "orchard_camp")
	assert_eq(hill.front.layout, "hill")
	var wall := hill.siege.fortress
	var slope := Vector2(wall.x + rules.hill_slope * 0.5, wall.bounds.position.y + 60)
	assert_near(hill.front.layout_speed(slope), rules.hill_speed)
	var double := _story_world(db, "crown_gate")
	assert_eq(double.front.layout, "double")
	wall = double.siege.fortress
	var palisade := Vector2(wall.x + rules.palisade_x, wall.bounds.position.y + 60)
	assert_near(double.front.layout_speed(palisade), rules.palisade_speed)
	var gap := Vector2(wall.x + rules.palisade_x, wall.segments[wall.gate_index].center())
	assert_near(double.front.layout_speed(gap), 1.0, 0.001, "the gap at the gate")


func test_unknown_layout_is_rejected() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var row: Dictionary = db.story.nodes["sable_ford"].duplicate()
	row["layout"] = "floating castle"
	assert_false(db.factions.mission_valid(row, db.siege))
