extends TestCase


func test_player_camp_bakes_have_stable_import_geometry_and_distinct_ruins() -> void:
	var stood: Dictionary[StringName, bool] = {}
	for kind in StoryFieldCamp.BUILDINGS:
		var active := ExpeditionCampArt.texture(kind)
		var ruin := ExpeditionCampArt.texture(kind, false)
		assert_true(active != null and ruin != null, str(kind))
		if active == null or ruin == null:
			continue
		assert_eq(active.get_size(), Vector2(224.0, 200.0))
		assert_eq(ruin.get_size(), active.get_size())
		var active_image := active.get_image()
		var ruin_image := ruin.get_image()
		var silhouette := active_image.get_used_rect()
		var debris := ruin_image.get_used_rect()
		assert_true(silhouette.position.x > 0 and silhouette.position.y > 0)
		assert_true(silhouette.end.x < 224 and silhouette.end.y < 200)
		assert_eq(
			int(ExpeditionCampArt.BODY_TOP[kind]),
			silhouette.position.y,
			"label roof line: " + str(kind)
		)
		assert_true(debris.size.y > 0 and debris.size.y < silhouette.size.y)
		assert_true(debris.end.y < 200)
		assert_true(active_image.get_data() != ruin_image.get_data(), str(kind))
		var key := StringName(str(hash(active_image.get_data())))
		assert_false(stood.has(key), "standing structures that look identical")
		stood[key] = true
	assert_eq(ExpeditionCampArt.WIDTH, 112.0)


func test_warehouse_and_workshop_keep_distinct_silhouettes_at_tactical_zoom() -> void:
	var shop := ExpeditionCampArt.texture(&"workshop").get_image()
	var depot := ExpeditionCampArt.texture(&"warehouse").get_image()
	# Renderer width 112 × 0.65 = 72.8 logical pixels on the test camera.
	shop.resize(73, 65, Image.INTERPOLATE_BILINEAR)
	depot.resize(73, 65, Image.INTERPOLATE_BILINEAR)
	var either := 0
	var one := 0
	for y in 65:
		for x in 73:
			var a := shop.get_pixel(x, y).a > 0.5
			var b := depot.get_pixel(x, y).a > 0.5
			either += int(a or b)
			one += int(a != b)
	assert_true(either > 0 and float(one) / float(either) > 0.45, "not one silhouette recoloured")
