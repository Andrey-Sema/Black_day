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
