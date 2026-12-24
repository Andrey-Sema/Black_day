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


func test_a_group_stands_flush_where_the_plan_puts_it() -> void:
	var court := _world().siege.court
	for spot: Vector2 in [
		Vector2(150.0, -600.0), Vector2(-150.0, -400.0), Vector2(150.0, 250.0), Vector2(0, 500.0)
	]:
		assert_eq(CampaignDeployment.post(state, db, ids, court + spot), "")
		_check_blocks(str(spot))


## Two squads could not be set side by side: the second was moved off by a whole squad's room.
func test_a_squad_dropped_beside_another_is_drawn_up_to_it() -> void:
	var point := _world().siege.court + Vector2(0.0, 420.0)
	CampaignDeployment.post(state, db, [ids[0]], point)
	var first := _block(_world(), ids[0])
	CampaignDeployment.post(state, db, [ids[1]], first.get_center() + Vector2(0.0, first.size.y))
	var world := _world()
	var gap := _gap(_block(world, ids[0]), _block(world, ids[1]))
	assert_true(gap >= 0.0 and gap <= PostBlocks.GAP + 1.0, "air between them: %.1f px" % gap)


## "Troops cannot be posted north and south of the walls" (playtest 0.37.3).
func test_squads_stand_and_fight_on_the_meadows_beside_the_castle() -> void:
	var wall := _world().siege.fortress
	var x := wall.courtyard_bounds().get_center().x
	for north: bool in [true, false]:
		var line := wall.ring.wall_line(wall.ring.side_section_at(x, north))
		var side := -1.0 if north else 1.0
		var pair := ids.slice(0, 2) if north else ids.slice(2, 4)
		assert_eq(CampaignDeployment.post(state, db, pair, Vector2(x, line + side * 220.0)), "")
	var world := _world()
	for index in ids.size():
		var squad := world.get_squad(world.supplies.deployment[ids[index]])
		var out := Vector2.UP if index < 2 else Vector2.DOWN
		assert_eq(squad.facing, out)
		for member in squad.members:
			assert_true(wall.ring.outside(member.pos), "squad %d stands outside" % index)
	_check_blocks("meadows")
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	assert_true(CampaignBattle.begin(state, false))
	var runner := SimRunner.new(_world(), false)
	assert_true(runner.begin_defense(state, 1), SiegeRefusal.text())
	runner.start(100)
	runner.collect()
	assert_eq(runner.world.cpp_ticks, 100)
	assert_empty(runner.world.validate())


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
	var middle := _world().siege.court + Vector2(0.0, 420.0)
	CampaignDeployment.post_line(state, db, ids, middle, middle + Vector2(10.0, 0.0))
	_check_blocks("short line")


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


## Every squad stands on the post it was given, and no two blocks overlap.
func _check_blocks(about: String) -> void:
	var world := _world()
	var blocks: Array[Rect2] = []
	for id in ids:
		var row := CampaignDeployment._rows(state, [id])[0]
		var spot := CampaignDeployment.spot_of(row, world.siege.fortress)
		var squad := world.get_squad(world.supplies.deployment[id])
		if spot.is_finite():
			assert_true(squad.anchor.distance_to(spot) < 2.0, "%s: squad %d" % [about, id])
		var block := _block(world, id)
		for other in blocks:
			assert_false(other.intersects(block), "%s: squad %d overlaps" % [about, id])
		blocks.append(block)


func _block(world: SimWorld, id: int) -> Rect2:
	var squad := world.get_squad(world.supplies.deployment[id])
	var area := PostBlocks.box(db, squad.def, squad.members.size(), squad.facing)
	return Rect2(area.position + squad.anchor, area.size)


static func _gap(a: Rect2, b: Rect2) -> float:
	var apart := (a.position - b.end).max(b.position - a.end)
	return maxf(apart.x, apart.y)
