extends TestCase
## Several squads posted together in the morning (GroundPosts): the author could only lay them
## out as one long column, and it ran over the walls of the court (playtest 0.34.0).

const Play = preload("res://tools/act1_play.gd")

var db: GameDB
var state: CampaignState
var ids := PackedInt32Array()


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	state = Play.new(db)._story_from_predecessor("raven_keep").prepare(db, "raven_keep")
	ids.clear()
	for row: Dictionary in state.roster.slice(0, 4):
		ids.append(DataConvert.to_int(row["id"]))


func test_a_group_fits_the_ground_between_the_walls() -> void:
	var court := _world().siege.court
	for spot: Vector2 in [
		Vector2(150.0, -600.0), Vector2(-150.0, -400.0), Vector2(150.0, 250.0), Vector2(0, 500.0)
	]:
		var point := court + spot
		assert_eq(CampaignDeployment.post(state, db, ids, point), "")
		var world := _world()
		var walls := GroundPosts.walls_of(world.siege.works)
		assert_true(walls.size() > 0, "the castle has walls in its court")
		for index in ids.size():
			var post := CampaignDeployment.field_post(
				world.siege.fortress, point, index, ids.size(), walls
			)
			var squad := world.get_squad(world.supplies.deployment[ids[index]])
			assert_true(squad.anchor.distance_to(post) < 2.0, "%s: squad %d" % [spot, index])


func test_a_drawn_line_lays_the_squads_along_it() -> void:
	var court := _world().siege.court
	var from := court + Vector2(-250.0, -600.0)
	var to := court + Vector2(250.0, -600.0)
	var flow := CampaignFlow.new()
	flow.db = db
	flow.state = state
	var drawn := _world()
	var squads := PackedInt32Array()
	for id in ids:
		squads.append(drawn.supplies.deployment[id])
	flow.post_line(drawn, squads, from, to)
	assert_eq(flow.requests[0][0], "post_line")
	flow._deploy(flow.requests[0][0], flow.requests[0][1])
	var world := _world()
	for index in ids.size():
		var squad := world.get_squad(world.supplies.deployment[ids[index]])
		assert_near(squad.anchor.x, lerpf(from.x, to.x, index / 3.0), 2.0)
		assert_near(squad.anchor.y, from.y, 2.0)
	assert_empty(world.validate())


func test_a_short_line_keeps_the_squads_apart() -> void:
	var wall := _world().siege.fortress
	var middle := _world().siege.court + Vector2(0.0, -600.0)
	var posts := GroundPosts.line(wall, middle, middle + Vector2(10.0, 0.0), 3)
	assert_near(posts[1].x - posts[0].x, CampaignDeployment.SPACING, 0.5)
	assert_eq(GroundPosts.line(wall, middle, middle, 1).size(), 1)


## Half of a squad on the corner of two walls was drawn on the outer face of one of them.
func test_a_squad_round_the_corner_of_a_wall_is_drawn_on_its_walk() -> void:
	var archer := PackedInt32Array()
	for row: Dictionary in state.roster:
		if str(row["kind"]) == "archer" and archer.is_empty():
			archer.append(DataConvert.to_int(row["id"]))
	var wall := _world().siege.fortress
	var corner := wall.ring.pieces[wall.ring.pieces.size() - 5]
	CampaignDeployment.post(state, db, archer, wall.center(corner), corner.index)
	var world := _world()
	var squad := world.get_squad(world.supplies.deployment[archer[0]])
	assert_eq(squad.wall_section, corner.index)
	for member in squad.members:
		var shift := BattleSpace.rampart_deck_offset(member, squad, world.siege.fortress)
		assert_true(shift.length() < 6.0, "drawn %s off his place" % shift)


func _world() -> SimWorld:
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
