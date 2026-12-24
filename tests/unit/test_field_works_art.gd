extends TestCase
## Field walls wear the keep's masonry whichever way they run (0.20.0, a playtest: "one style
## for every wall, no fence"); where a wall stands picks its decor.


func test_decor_is_a_masonry_rank_fixed_by_the_spot() -> void:
	var seen: Dictionary[int, bool] = {}
	for i in 12:
		var wall := FieldWall.new(
			i, Vector2(1200.0 + 120.0 * i, 400.0 + 120.0 * (i % 2)), true, 520
		)
		var rank := FieldWorksArt.decor(wall)
		assert_true(rank >= 0 and rank < FieldWorksArt.DECOR_RANKS, "rank %d" % rank)
		assert_eq(FieldWorksArt.decor(wall), rank, "the same wall keeps its look")
		seen[rank] = true
	assert_eq(seen.size(), FieldWorksArt.DECOR_RANKS, "a line of walls shows every decor")


func test_both_atlases_hold_every_rank_and_stage() -> void:
	var size := Vector2(MarchFortress.CELL * 2.0 * 4.0)
	assert_eq(Vector2(MarchFortress.ATLAS.get_size()), size)
	assert_eq(Vector2(FieldWorksArt.FIELD_ATLAS.get_size()), size, "one cell grid for both")


func test_join_is_a_shared_edge_not_a_gap_overlap_or_kiss() -> void:
	var run := Rect2(0, 0, 40, 120)
	var branch := Rect2(40, 0, 120, 40)
	var tee := Rect2(40, 40, 120, 40)
	var twin := Rect2(40, 0, 40, 120)
	assert_eq(FieldWorksArt.joint(run, branch), Rect2(40, 0, 0, 40))
	assert_eq(FieldWorksArt.joint(tee, run), Rect2(40, 40, 0, 40))
	assert_eq(FieldWorksArt.joint(run, twin), Rect2(40, 0, 0, 120))
	assert_eq(FieldWorksArt.joint(branch, tee), Rect2(40, 40, 120, 0))
	assert_eq(FieldWorksArt.joint(run, Rect2(40, 120, 40, 120)), Rect2())
	assert_eq(FieldWorksArt.joint(run, Rect2(41, 0, 40, 120)), Rect2())
	assert_eq(FieldWorksArt.joint(run, Rect2(38, 0, 40, 120)), Rect2())


func test_doubled_walk_uses_the_real_slots_and_invalidates_on_demolition() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 41, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	var wall := world.siege.fortress
	var works := world.siege.works
	var block := wall.segments[1]
	var before := FortressChunks.key(world)
	var row := works.attached_center(block, 1)
	var piece := works.build_wall(works.snap(row, false), false)
	assert_true(piece != null)
	if piece == null:
		return
	var area := works.wall_rect(piece)
	var keep := Rect2(wall.center(block) - area.size * 0.5, area.size)
	assert_eq(FieldWorksArt.joint(area, keep), Rect2(keep.position, Vector2(0, area.size.y)))
	assert_eq(works.rampart_capacity(block), 16)
	var joined := FortressChunks.key(world)
	assert_true(joined != before)
	works.damage_wall(world, piece, 1)
	var light := FortressChunks.key(world)
	assert_true(light != joined, "the first hit changes the authored wall to light damage")
	works.damage_wall(world, piece, 1)
	assert_eq(FortressChunks.key(world), light, "another light hit only moves the health bar")
	works.damage_wall(world, piece, piece.hp - piece.max_hp / 2)
	var damaged := FortressChunks.key(world)
	assert_true(damaged != light, "the field wall changes to heavy damage at half health")
	works.damage_wall(world, piece, 1)
	assert_eq(FortressChunks.key(world), damaged, "another heavy hit only moves the health bar")
	assert_eq(works.rampart_capacity(block), 16, "damage alone does not dismantle the walk")
	works.damage_wall(world, piece, piece.max_hp)
	assert_true(FortressChunks.key(world) != damaged, "the old inner coping must return")
	assert_eq(works.rampart_capacity(block), 8)


func test_wide_field_preview_hits_and_snap_follow_the_curtain() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field())
	var wall := siege.fortress
	var works := siege.works
	var block := wall.segments[wall.gate_index + 1]
	var point := wall.face(block, 1, 75.0) + Vector2.DOWN * 6.0
	var joined := works.snap(point, true)
	assert_eq(joined.y, block.center())
	var piece := works.build_wall(joined, true)
	assert_true(piece != null)
	if piece == null:
		return
	var span := wall.half_width * 2
	var area := works.wall_rect(piece)
	assert_eq(area, works.footprint(FieldWorks.WALL, joined, true))
	assert_eq(area.size.y, span)
	assert_eq(area.position.x, wall.x + wall.half_width)
	assert_true(FieldWorksArt.pick_wall(siege, BattleSpace.project(joined, wall.height)) == piece)
	assert_true(works.wall_at(joined + Vector2.UP * (wall.half_width - 1.0)) == piece)
	var elbow := area.end + Vector2(wall.half_width, area.size.x * 0.5 - span)
	assert_eq(works.snap(elbow + Vector2(3, 2), false), elbow)
	var post := works.build_wall(works.snap(elbow, false), false)
	assert_true(post != null)
	if post != null:
		assert_eq(works.wall_rect(post).size.x, span)
		assert_eq(FieldWorksArt.joint(area, works.wall_rect(post)).size.y, span)
		var second := elbow + Vector2.RIGHT * span
		assert_true(works.build_wall(second - Vector2.RIGHT, false) == null)
		assert_eq(works.snap(second + Vector2(2, 3), false), second)
		assert_eq(works.snap(second + Vector2(19, 0), false), second + Vector2(19, 0))
		assert_true(works.build_wall(second, false) != null)
		var out := second + Vector2.RIGHT * wall.half_width
		assert_true(works.step(out + Vector2(32, 0), second, 9.0).x >= out.x + 9.0)


## The castle's inner walls lay over the houses before them (playtest 0.34.0): a house is drawn
## over the wall behind it and under the wall in front of it.
func test_houses_and_inner_walls_share_one_depth_order() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 87, 1, 0)
	var siege := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db)).siege
	var wall := FieldWall.new(1, siege.court + Vector2(-300.0, -200.0), true, 520)
	siege.works.walls.append(wall)
	var plots: Array[CitadelBuildings.Plot] = []
	for step: float in [90.0, -90.0]:
		var plot := CitadelBuildings.Plot.new()
		plot.building = SiegeBuilding.new("house", wall.center + Vector2(0.0, step), 100)
		plots.append(plot)
	var drawn: Array = []
	for entry in FieldWorksArt.depth_order(siege, plots):
		drawn.append(entry[1])
	assert_true(drawn.find(plots[0]) > drawn.find(wall), "the house before the wall covers it")
	assert_true(drawn.find(plots[1]) < drawn.find(wall), "the one behind it is covered")
	assert_true(drawn.find(siege.keep) > drawn.find(plots[0]), "the keep stands before them")
