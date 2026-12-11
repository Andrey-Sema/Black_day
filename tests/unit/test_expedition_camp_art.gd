extends TestCase


func test_expedition_draws_original_camp_textures_and_preserves_label_anchors() -> void:
	var originals: Dictionary[StringName, Texture2D] = {
		&"barracks": EnemyCampArt.BUILDINGS["barracks"],
		&"infirmary": EnemyCampArt.BUILDINGS["infirmary"],
		&"workshop": EnemyCampArt.WORKSHOP,
		&"warehouse": EnemyCampArt.BUILDINGS["warehouse"]
	}
	var ruin_ids: Dictionary[String, bool] = {}
	for kind in StoryFieldCamp.BUILDINGS:
		var active := ExpeditionCampArt.texture(kind)
		var ruin := ExpeditionCampArt.texture(kind, false)
		assert_eq(active, originals[kind], str(kind))
		assert_true(ruin != null, str(kind))
		if active == null or ruin == null:
			continue
		var body := active.get_image().get_used_rect()
		var debris := ruin.get_image().get_used_rect()
		var body_height := float(body.size.y) / active.get_width()
		var ruin_height := float(debris.size.y) / ruin.get_width()
		assert_eq(int(ExpeditionCampArt.BODY_TOP[kind]), body.position.y, str(kind))
		assert_true(ruin_height > 0.0 and ruin_height < body_height, str(kind))
		assert_false(ruin_ids.has(ruin.resource_path), "ruins for each work remain distinct")
		ruin_ids[ruin.resource_path] = true
	assert_eq(ExpeditionCampArt.WIDTH, 112.0)


func test_footing_atlas_covers_each_building_with_soft_isolated_cells() -> void:
	var cell := Vector2i(ExpeditionCampArt.FOOTING_CELL)
	var image := ExpeditionCampArt.FOOTING.get_image()
	assert_eq(image.get_size(), Vector2i(cell.x * StoryFieldCamp.BUILDINGS.size(), cell.y))
	var seen: Dictionary[int, bool] = {}
	for kind in StoryFieldCamp.BUILDINGS:
		var column: int = ExpeditionCampArt.FOOTING_COLUMNS.get(kind, -1)
		assert_true(column >= 0 and column < StoryFieldCamp.BUILDINGS.size(), str(kind))
		if column < 0 or column >= StoryFieldCamp.BUILDINGS.size():
			continue
		assert_false(seen.has(column), str(kind))
		seen[column] = true
		var region := image.get_region(Rect2i(Vector2i(column * cell.x, 0), cell))
		var used := region.get_used_rect()
		assert_true(used.size.x > 0 and used.size.y > 0, str(kind))
		assert_true(used.position.x > 0 and used.end.x < cell.x, str(kind))
		assert_true(used.position.y > 0 and used.end.y < cell.y, str(kind))
		var contact := region.get_pixelv(cell / 2)
		assert_true(contact.a > 0.6 and contact.a < 1.0, str(kind))


func test_signs_keep_a_snapshot_until_collected_and_hide_for_rubble() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var camp := StoryFieldCamp.new(db, true)
	var machine := SiegeMachine.new(7, db.siege.machines[&"camp_works"], 1, Vector2(121.0, 74.0))
	camp.entries[&"barracks"] = machine
	var signs := ExpeditionCampArt.Signs.new()
	signs.collect(camp)
	assert_true(signs.visible)
	assert_eq(signs._roofs[0], ExpeditionCampArt.roof_at(&"barracks", machine.pos))
	assert_eq(signs._health[0], 1.0)
	machine.damage(20)
	assert_eq(signs._health[0], 1.0, "draw uses the last complete sample")
	signs.collect(camp)
	assert_true(signs._health[0] > 0.0 and signs._health[0] < 1.0)
	machine.destroy()
	signs.collect(camp)
	assert_false(signs.visible, "no intact sign over ruins")
	assert_eq(signs._health[0], -1.0)
	signs.collect(null)
	assert_false(signs.visible, "switching modes clears the signs")
	signs.free()
