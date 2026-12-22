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
			var own_place := key in ["warehouse", "tenement", "castle"]
			own_place = own_place or CitadelBuildings.SETTLEMENT_PLOTS.has(key)
			assert_true(own_place or CitadelBuildings.PLOTS.has(key), key)


func test_training_buildings_have_their_own_world_and_ui_sprites_at_the_same_foot() -> void:
	var stand_ins: Dictionary[String, String] = {"school": "guild", "tiltyard": "barracks"}
	for key: String in stand_ins:
		var sprite := CitadelBuildings.BUILDINGS[key]
		var former := CitadelBuildings.BUILDINGS[stand_ins[key]]
		assert_eq(sprite.resource_path, CitadelBuildings.ROOT + key + ".png", key)
		assert_eq(UiIcons.building(key), sprite, key)
		# Keep the original canvas aspect ratio used for courtyard occlusion.
		assert_eq(sprite.get_size(), former.get_size(), key)
		var body := sprite.get_image()
		var foot_y := roundi(sprite.get_height() * 0.96)
		assert_near(float(body.get_used_rect().end.y), float(foot_y), 3.0, key)


func test_bow_school_hall_and_belfry_stay_inside_their_row() -> void:
	var foot := CitadelBuildings.SETTLEMENT_PLOTS["school"]
	var neighbour := CitadelBuildings.SETTLEMENT_PLOTS["war_school"]
	for rank: int in [1, CitadelBuildings.SCHOOL_DRESSED]:
		var picture := CitadelBuildings.plot_texture("school", rank)
		var width := CitadelBuildings.plot_width("school")
		if rank == CitadelBuildings.SCHOOL_DRESSED:
			width = CitadelBuildings.upgraded_width("school")
		var body := CitadelBuildings.sprite_bounds(picture, foot, width, 0.5)
		assert_near(width, 108.0 if rank == 1 else 121.0, 0.01)
		assert_true(body.position.y > CitadelBuildings.FRONT_ROW)
		assert_true(not body.intersects(CitadelBuildings.footprint("war_school", neighbour)))
		var used := picture.get_image().get_used_rect()
		# A two-storey hall rises above its old low range shed even at the first stage.
		var occupied := float(used.size.y) * width / picture.get_width()
		assert_true(occupied > 80.0 and occupied < 115.0)
		assert_true(used.position.x > 0 and used.end.x < picture.get_width())
		assert_true(used.position.y > 0 and used.end.y < picture.get_height())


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


## Outbuildings stand in two straight rows clear of the keep, of each other and of the yard
## between the keep and the wall where the garrison forms up.
func test_outbuildings_stand_in_rows_clear_of_the_keep_and_the_yard() -> void:
	var rects: Dictionary[String, Rect2] = {
		"keep": CitadelBuildings.footprint("keep", Vector2(0, 0) + CitadelBuildings.KEEP_FOOT)
	}
	var rows: Dictionary[float, int] = {}
	for key: String in CitadelBuildings.PLOTS:
		var plot := CitadelBuildings.PLOTS[key]
		rows[plot.y] = rows.get(plot.y, 0) + 1
		rects[key] = CitadelBuildings.footprint(key, plot)
		assert_true(rects[key].end.x < 200.0, "%s stays out of the yard" % key)
	assert_eq(rows.size(), 2, "two foundation lines")
	var keys := rects.keys()
	for i in keys.size():
		for j in range(i + 1, keys.size()):
			var a: Rect2 = rects[keys[i]]
			var b: Rect2 = rects[keys[j]]
			assert_false(a.grow(8.0).intersects(b), "%s and %s overlap" % [keys[i], keys[j]])
	var road := Rect2(-400.0, -30.0, 800.0, 60.0)
	for key: String in CitadelBuildings.PLOTS:
		assert_false(rects[key].intersects(road), "%s stands on the road" % key)


func test_permanent_courtyard_uses_paved_plots_clear_of_the_road_and_campaign_houses() -> void:
	var textures := [
		CitadelCourt.STABLE, CitadelCourt.SUPPLY_CART, CitadelCourt.WELL, CitadelCourt.BAKEHOUSE
	]
	var anchors := [
		CitadelCourt.STABLE_FOOT,
		CitadelCourt.CART_FOOT,
		CitadelCourt.WELL_FOOT,
		CitadelCourt.BAKEHOUSE_FOOT
	]
	var widths := [
		CitadelCourt.STABLE_WIDTH,
		CitadelCourt.CART_WIDTH,
		CitadelCourt.WELL_WIDTH,
		CitadelCourt.BAKEHOUSE_WIDTH
	]
	var building_bounds: Array[Rect2] = [
		CitadelBuildings.footprint("keep", CitadelBuildings.KEEP_FOOT)
	]
	for key: String in CitadelBuildings.PLOTS:
		building_bounds.append(CitadelBuildings.footprint(key, CitadelBuildings.PLOTS[key]))
	var road := Rect2(-100.0, -36.0, 860.0, 72.0)
	for i in textures.size():
		var texture: Texture2D = textures[i]
		var foot: Vector2 = anchors[i]
		var width: float = widths[i]
		var bounds := CitadelCourt.footprint(texture, foot, width)
		var image := texture.get_image()
		assert_true(image.get_used_rect().has_area())
		assert_eq(image.get_pixel(0, 0).a, 0.0)
		assert_false(bounds.intersects(road), "a clear approach to the gate")
		assert_true(bounds.end.x <= 310.0, "inside the service district")
		for other in building_bounds:
			assert_false(bounds.grow(3.0).intersects(other), "leave a gap between silhouettes")
		building_bounds.append(bounds)
		assert_true(CitadelCourt.SURFACES[0 if foot.y < 0 else 1].has_point(foot))


func test_both_tenements_fit_west_of_the_keep_without_blocking_the_gate_road() -> void:
	assert_eq(CitadelBuildings.TENEMENTS.size(), CitadelBuildings.TENEMENT_PLOTS.size())
	var occupied: Array[Rect2] = [CitadelBuildings.footprint("keep", CitadelBuildings.KEEP_FOOT)]
	for key: String in CitadelBuildings.PLOTS:
		occupied.append(CitadelBuildings.footprint(key, CitadelBuildings.PLOTS[key]))
	occupied.append(
		CitadelCourt.footprint(CitadelCourt.WELL, CitadelCourt.WELL_FOOT, CitadelCourt.WELL_WIDTH)
	)
	occupied.append(
		CitadelCourt.footprint(
			CitadelCourt.BAKEHOUSE, CitadelCourt.BAKEHOUSE_FOOT, CitadelCourt.BAKEHOUSE_WIDTH
		)
	)
	var road := Rect2(-330.0, -36.0, 1030.0, 72.0)
	for i in CitadelBuildings.TENEMENTS.size():
		var art := CitadelBuildings.TENEMENTS[i]
		var image := art.get_image()
		assert_true(image.get_used_rect().has_area())
		assert_eq(image.get_pixel(0, 0).a, 0.0)
		var plot := CitadelBuildings.TENEMENT_PLOTS[i]
		var size := art.get_size() * (CitadelBuildings.plot_width("tenement") / art.get_width())
		var bounds := Rect2(plot - size * Vector2(0.5, 0.96), size)
		assert_true(bounds.position.x > -350.0 and bounds.end.x < 0.0)
		assert_false(bounds.intersects(road))
		for other in occupied:
			assert_false(bounds.grow(2.0).intersects(other), "tenement %d" % i)
		occupied.append(bounds)


## The townsfolk's buildings (0.16.0) stand clear of every other building, the yard and the
## road, where the simulation puts them too.
func test_settlement_plots_stand_clear_of_the_rest() -> void:
	var occupied: Array[Rect2] = [CitadelBuildings.footprint("keep", CitadelBuildings.KEEP_FOOT)]
	for key: String in CitadelBuildings.PLOTS:
		occupied.append(CitadelBuildings.footprint(key, CitadelBuildings.PLOTS[key]))
	for plot in CitadelBuildings.TENEMENT_PLOTS:
		occupied.append(CitadelBuildings.footprint("tenement", plot))
	var road := Rect2(-400.0, -36.0, 1100.0, 72.0)
	for key: String in CitadelBuildings.SETTLEMENT_PLOTS:
		var plot := CitadelBuildings.SETTLEMENT_PLOTS[key]
		var bounds := CitadelBuildings.footprint(key, plot)
		assert_true(bounds.end.x < 200.0, "%s stays out of the yard" % key)
		assert_false(bounds.intersects(road), key)
		for other in occupied:
			assert_false(bounds.grow(6.0).intersects(other), "%s overlaps" % key)
		occupied.append(bounds)
		var field: Vector2 = CampaignBuildings.DEFAULT_PLOTS[key]
		assert_near(field.y * BattleSpace.DEPTH, plot.y, 1.0, "%s: same place in the battle" % key)


func test_courtyard_rank_art_and_building_icons_match_their_roles() -> void:
	# Each house is a building of its own; the second and third ones wear the other pictures.
	var house := CitadelBuildings.BUILDINGS["house"]
	var extended := CitadelBuildings.plot_texture("house", 1, 1)
	var tall := CitadelBuildings.plot_texture("house", 1, 2)
	assert_eq(CitadelBuildings.plot_texture("house", 6, 0), house)
	assert_eq(CitadelBuildings.plot_texture("house", 1, 3), house)
	assert_true(house != extended and extended != tall and house != tall)
	var market := CitadelBuildings.plot_texture("market", 2)
	assert_true(market != CitadelBuildings.plot_texture("market", 1))
	for texture: Texture2D in [extended, tall, market]:
		assert_eq(texture.get_image().get_pixel(0, 0).a, 0.0)
	assert_eq(UiIcons.section(&"keep"), StonewatchStructures.KEEP)
	var gate := UiIcons.section(&"walls") as AtlasTexture
	var wall := UiIcons.section(&"wall_piece") as AtlasTexture
	assert_eq(gate.atlas, MarchFortress.GATEHOUSE)
	assert_eq(wall.atlas, MarchFortress.ATLAS)


func test_every_yard_building_has_a_second_level_picture_on_its_foot() -> void:
	for key: String in CampaignState.BUILDINGS:
		if key in ["castle", "market", "house"]:
			continue  # the keep is painted in place; market and house have painted ranks
		assert_true(CitadelBuildings.UPGRADED.has(key), key)
		var sprite: Texture2D = CitadelBuildings.UPGRADED[key]
		assert_eq(sprite.resource_path, CitadelBuildings.ROOT + key + "_2.png", key)
		var image := sprite.get_image()
		assert_eq(image.get_pixel(0, 0).a, 0.0, key)
		assert_eq(image.get_pixel(image.get_width() - 1, 0).a, 0.0, key)
		# The foot (96% down) is the front of the yard: nothing much hangs below it.
		var used := image.get_used_rect()
		assert_true(used.end.y >= sprite.get_height() * 0.96, key)
		assert_true(used.end.y <= sprite.get_height(), key)
		assert_true(CitadelBuildings.upgraded_width(key) >= CitadelBuildings.plot_width(key), key)


func test_leveled_buildings_take_their_second_picture_at_rank_two() -> void:
	for key: String in ["warehouse", "infirmary", "smithy"]:
		assert_true(key in CampaignState.LEVELED, key)
		assert_eq(CitadelBuildings.plot_texture(key, 1), CitadelBuildings.BUILDINGS[key], key)
		assert_eq(CitadelBuildings.plot_texture(key, 2), CitadelBuildings.UPGRADED[key], key)
	# Buildings without a second rank keep their first picture; theirs wait in reserve.
	assert_eq(CitadelBuildings.plot_texture("barracks", 3), CitadelBuildings.BUILDINGS["barracks"])
	assert_false("chapel" in CampaignState.LEVELED)
	assert_eq(CitadelBuildings.plot_texture("chapel", 2), CitadelBuildings.BUILDINGS["chapel"])
	var hearth := CitadelBuildings.UPGRADED_HEARTH
	assert_true(absf(hearth.x) < 0.5 and hearth.y < 0.0 and hearth.y > -0.96)


func test_the_powder_magazine_shows_the_upgraded_warehouse_at_rank_two() -> void:
	# The campaign warehouse stands in battle as the powder magazine, not a courtyard plot.
	var first := CitadelBuildings.plot_texture("warehouse", 1)
	var second := CitadelBuildings.plot_texture("warehouse", 2)
	assert_eq(first, CitadelBuildings.STORE)
	assert_eq(MarchFortress.magazine_width(first), MarchFortress.MAGAZINE_WIDTH)
	assert_eq(second, CitadelBuildings.UPGRADED["warehouse"])
	var grown := MarchFortress.magazine_width(second)
	assert_true(grown > MarchFortress.MAGAZINE_WIDTH and grown < MarchFortress.MAGAZINE_WIDTH * 1.5)


func test_the_castle_upgrades_dress_the_keep_and_the_school_shows_its_research() -> void:
	var ranks := StonewatchStructures.KEEP_RANKS
	assert_eq(ranks.size(), 3, "the keep, and its dress at castle rank 1 and 2")
	assert_eq(ranks[0], StonewatchStructures.KEEP)
	for i in range(1, ranks.size()):
		assert_true(ranks[i] != ranks[i - 1], "every rank looks different")
		assert_eq(ranks[i].get_width(), ranks[0].get_width(), "the same building")
		assert_true(ranks[i].get_height() > ranks[0].get_height(), "standards over the roofs")
	assert_eq(CitadelBuildings.plot_texture("school", 1), CitadelBuildings.BUILDINGS["school"])
	assert_eq(CitadelBuildings.plot_texture("school", 2), CitadelBuildings.UPGRADED["school"])
	# The landscape takes the research stage from the campaign: rank 2 from the second stage.
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 41, 1, 0)
	state.earn("assault", 9000)
	assert_eq(state.build(db, "school"), "")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var layer := LandscapeLayer.new()
	tree.root.add_child(layer)
	for stage: int in [1, CitadelBuildings.SCHOOL_DRESSED]:
		state.bow_school_stage = stage
		world.tick += 1
		layer.render(world, Rect2(), Vector2i.ZERO, state.buildings, 0, state)
		var school: CitadelBuildings.Plot = null
		for plot in layer.plots:
			if plot.building.kind == "school":
				school = plot
		assert_true(school != null)
		var dressed := stage >= CitadelBuildings.SCHOOL_DRESSED
		assert_eq(
			school.texture == CitadelBuildings.UPGRADED["school"], dressed, "stage %d" % stage
		)
	layer.free()
