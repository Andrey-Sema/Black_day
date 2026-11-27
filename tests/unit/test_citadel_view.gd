extends TestCase


func test_campaign_building_art_has_a_transparent_sprite_for_each_building() -> void:
	assert_eq(CitadelBuildings.BUILDINGS.size(), CampaignState.BUILDINGS.size())
	for key: String in CampaignState.BUILDINGS:
		assert_true(CitadelBuildings.BUILDINGS.has(key), key)
		var texture: Texture2D = CitadelBuildings.BUILDINGS.get(key)
		if texture != null:
			var sprite := texture.get_image()
			assert_true(sprite.get_used_rect().has_area(), key)
			assert_eq(sprite.get_pixel(0, 0).a, 0.0, key)
			assert_true(key == "warehouse" or CitadelBuildings.PLOTS.has(key), key)


func test_footprints_use_one_square_for_footmen_and_two_along_a_horses_heading() -> void:
	var point := Vector2(131, 101)
	assert_eq(TacticalGrid.footprint(point, false, Vector2.LEFT), Rect2(115, 85, 32, 32))
	assert_eq(TacticalGrid.footprint(point, true, Vector2.RIGHT), Rect2(99, 85, 64, 32))
	assert_eq(TacticalGrid.footprint(point, true, Vector2.LEFT), Rect2(99, 85, 64, 32))
	assert_eq(TacticalGrid.footprint(point, true, Vector2.UP), Rect2(115, 69, 32, 64))
	# The base follows the feet: half a step of walking moves it half a step, no snapping.
	var moved := TacticalGrid.footprint(point + Vector2(7.5, 0), false, Vector2.LEFT)
	assert_eq(moved.position.x - 115.0, 7.5)


func test_only_living_heroes_of_the_controlled_side_get_the_crown() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var captain := SimUnit.new(1, db.get_unit(&"captain"), 0, Vector2.ZERO)
	var pikeman := SimUnit.new(2, db.get_unit(&"pikeman"), 0, Vector2.ZERO)
	assert_true(HeroMarker.is_hero(captain, 0))
	assert_false(HeroMarker.is_hero(captain, 1))
	assert_false(HeroMarker.is_hero(pikeman, 0))
	captain.state = SimUnit.State.FLED
	assert_false(HeroMarker.is_hero(captain, 0))
	captain.state = SimUnit.State.DEAD
	assert_false(HeroMarker.is_hero(captain, 0))
