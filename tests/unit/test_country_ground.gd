extends TestCase
## Where things may stand in the countryside (CountryGround): nothing grows on the woods, the
## roads or the crops, the beasts graze in the open, and the ground shader draws its noise the
## same on every graphics card.

const SCENES: Array[String] = ["raven_keep", "white_mill", "pale_bridge", "watch_ford"]
const SHADER := "res://src/view/art/stonewatch_ground.gdshader"


func _plan(scene: String, castle: int = 1) -> CountrysideLayout.Plan:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field(true, true))
	siege.fortress.reshape(db.siege, castle)
	return CountrysideLayout.compose(siege.fortress, "plain", CountryScene.named(scene))


func test_no_flower_or_stone_lies_on_the_woods_the_roads_or_the_crops() -> void:
	for scene in SCENES:
		var plan := _plan(scene)
		assert_true(plan.details.size() > 500, scene)
		var ferns := EnvironmentKit.cells("details", "fern")
		for item in plan.details:
			if item.sheet != "details" or plan.field.has_point(item.foot):
				continue
			# Ferns are the undergrowth of the very edge of the woods.
			var most := CountrysideLayout.TREE_INTO if item.cell in ferns else -4.0
			if CountryGround.woods_at(plan, item.foot) > most:
				fail("%s: a detail on the canopy at %s" % [scene, item.foot])
				return
			if CountryGround.road_gap(plan, item.foot) < 0.0:
				fail("%s: a detail on a road at %s" % [scene, item.foot])
				return
			if CountrysideDetails._on_parcel(plan, item.foot, 0.0):
				fail("%s: a detail on a field at %s" % [scene, item.foot])
				return


func test_trees_stand_no_deeper_than_the_edge_of_the_woods() -> void:
	for scene in SCENES:
		var plan := _plan(scene)
		for item in plan.items:
			if item.sheet == "trees":
				var depth := CountryGround.woods_at(plan, item.foot)
				if depth > CountrysideLayout.TREE_INTO + 1.0:
					fail("%s: a tree %d px into the canopy, %s" % [scene, depth, item.foot])
					return


func test_no_house_or_tent_stands_on_a_road() -> void:
	for scene in SCENES + (["cinder_yard", "salt_road"] as Array[String]):
		var plan := _plan(scene)
		for item in plan.items:
			if item.sheet in ["buildings", "landmarks"] and item.cell >= 0:
				var gap := CountryGround.road_gap(plan, item.foot)
				if gap < 0.0 and item.cell not in EnvironmentKit.cells(item.sheet, "bridge"):
					fail("%s: %s %d on a road at %s" % [scene, item.sheet, item.cell, item.foot])


func test_beasts_graze_in_the_open() -> void:
	for scene in SCENES:
		var plan := _plan(scene)
		assert_true(plan.herds.size() > 3, scene)
		for beast in plan.herds:
			assert_true(CountryGround.grazes(plan, Vector2(beast.x, beast.y)), str(beast))


func test_the_road_leaves_the_field_where_it_came_to_its_edge() -> void:
	var plan := _plan("raven_keep")
	var before := CountryGround.road_y(plan, plan.field.end.x - 1.0)
	var after := CountryGround.road_y(plan, plan.field.end.x + 1.0)
	assert_true(absf(before - after) < 1.0, "no step at the field's edge")
	assert_true(absf(CountryGround.road_y(plan, plan.gate.x + 1.0) - plan.gate.y) < 1.0)
	for x in range(int(plan.field.end.x) + 700, int(plan.field.end.x) + 1400, 50):
		var road := Vector2(x, CountryGround.road_y(plan, x))
		assert_true(CountryGround.woods_at(plan, road) < -30.0, "the glade stays open at %d" % x)


func test_lanes_join_the_main_road_to_the_farm_roads() -> void:
	var plan := _plan("raven_keep")
	assert_eq(plan.lanes.size(), 4)
	assert_true(plan.lanes.size() <= CountryGround.MOST_LANES)
	for lane in plan.lanes:
		var joined := CastleWays.distance(plan.roads, lane.to / Vector2(1.0, BattleSpace.DEPTH))
		assert_true(joined < 4.0, "the lane ends on a farm road: %f" % joined)


## A hash through sin() rounds differently from one card (and one corner of a cell) to the
## next: the ground broke into squares on a player's machine, and on ours it did not.
func test_the_ground_hashes_its_noise_in_whole_numbers() -> void:
	var code := (load(SHADER) as Shader).code
	var start := code.find("float hash(vec2 p)")
	assert_true(start >= 0)
	var body := code.substr(start, code.find("}", start) - start)
	assert_true("uvec2" in body and not "sin(" in body, body)
