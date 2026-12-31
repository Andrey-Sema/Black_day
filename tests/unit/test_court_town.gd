extends TestCase
## The legacy unmarked replay keeps its original decoration. Fresh campaigns materialize
## the same homes as simulation buildings (test_court_residences).


func test_a_story_castle_has_ten_homes_clear_of_the_town_and_the_streets() -> void:
	var siege := _castle()
	var town := CourtTown.of(siege)
	assert_eq(town.homes.size(), CourtTown.HOMES)
	assert_true(town.greens.size() <= CourtTown.MOST_GREENS and town.greens.size() > 10)
	assert_true(town.pieces.size() > 40, "trees and things by the doors")
	var ways := CastleWays.of(siege.fortress, siege.court)
	for home in town.homes:
		assert_true(siege.fortress.ring.outside(home.point) == false, "within the walls")
		assert_true(CastleWays.distance(ways, home.point) > 0.0, "off the street")
		for kind: String in CampaignBuildings.DEFAULT_PLOTS:
			for at in CampaignBuildings.plots(kind):
				var foot := CitadelBuildings.footprint(kind, BattleSpace.project(siege.court + at))
				var strip := Rect2(foot.position.x, foot.end.y - 26.0, foot.size.x, 22.0)
				var mine := home.body()
				var step := Rect2(mine.position.x, mine.end.y - 26.0, mine.size.x, 22.0)
				assert_false(strip.intersects(step), "%s keeps its plot" % kind)


func test_legacy_unmarked_replay_retains_its_original_presentation() -> void:
	var siege := _castle()
	var before := CourtTown.of(siege).homes.size()
	var spot := CourtTown.of(siege).homes[0].point
	siege.works.buildings.append(SiegeBuilding.new("house", spot, 100))
	siege.works.revision += 1
	assert_eq(CourtTown.of(siege).homes.size(), before - 1)
	assert_eq(siege.works.buildings.size(), 1, "legacy packet has only the purchased building")


func test_an_enemy_castle_shows_no_homes_of_ours() -> void:
	assert_empty(CourtTown.of(_castle(), "summer", false).pieces)


func _castle() -> SiegeBattle:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field(true, true))
	siege.fortress.reshape(db.siege, 1)
	return siege


func test_residents_come_out_of_the_homes_within_the_walls_only() -> void:
	var siege := _castle()
	var world := SimWorld.new(GameDB.load_default(SimWorld.TICK_RATE), 7, siege.fortress.bounds)
	world.siege = siege
	var layer := TownsfolkLayer.new()
	layer.show_town(world, 8, 0, true)
	assert_true(layer._homes.size() > 0, "a town without a bought house has residents")
	for home in layer._homes:
		assert_true(layer.inside(home), "nobody walks out through the southern wall")
	layer.free()
