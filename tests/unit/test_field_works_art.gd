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
	assert_eq(FortressChunks.key(world), joined, "a health bar does not repaint masonry")
	works.damage_wall(world, piece, piece.max_hp / 2)
	assert_true(FortressChunks.key(world) != joined, "damage changes the baked masonry")
	var damaged := FortressChunks.key(world)
	works.damage_wall(world, piece, piece.max_hp)
	assert_true(FortressChunks.key(world) != damaged, "the old inner coping must return")
	assert_eq(works.rampart_capacity(block), 8)
