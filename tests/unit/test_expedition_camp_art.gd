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
