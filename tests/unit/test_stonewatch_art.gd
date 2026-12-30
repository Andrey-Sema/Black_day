extends TestCase
## Material variants must preserve the original silhouettes and stay aligned with the siege.


func test_structures_keep_their_alignment_in_every_art_state() -> void:
	_check_family("bld_wall_segment", FortressArt.WALL)
	_check_family("bld_gate", FortressArt.GATE)
	_check_family("bld_tower", FortressArt.TOWER)
	var keep := CitadelBuildings.KEEP.get_image()
	assert_true(keep.get_used_rect().has_area())
	assert_eq(keep.get_pixel(0, 0).a, 0.0)


func test_ground_tracks_the_active_gate_and_hides_in_open_battle() -> void:
	var ground := StonewatchGround.new()
	ground._ready()
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, BattleSetup.FIELD)
	var camera := Rect2(0, -250, 1920, 1080)
	ground.render(camera, siege, 21.0, "ford")
	assert_true(ground.visible)
	var shader := ground.material as ShaderMaterial
	assert_eq(shader.get_shader_parameter("court_paving"), CitadelCourt.paving_masks())
	var gate := siege.fortress.segments[siege.fortress.gate_index]
	var landmarks: Vector3 = shader.get_shader_parameter("landmarks")
	assert_true(
		landmarks.is_equal_approx(
			Vector3(siege.fortress.x, gate.center() * BattleSpace.DEPTH, siege.objective_x)
		)
	)
	var terrain: Vector4 = shader.get_shader_parameter("terrain_shape")
	assert_true(terrain.is_equal_approx(FrontArt.layout_for("ford", BattleSetup.FIELD)))
	ground.render(camera, siege, 23.0, "plain")
	assert_eq(shader.get_shader_parameter("terrain_shape"), Vector4.ZERO)
	ground.render(camera, null, 0.0, "")
	assert_true(not ground.visible)
	ground.free()


func test_hay_meadow_follows_raven_only_and_resets_on_scene_change() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, BattleSetup.FIELD)
	var camera := Rect2(0, -250, 1920, 1080)
	var ground := StonewatchGround.new()
	ground._ready()
	var shader := ground.material as ShaderMaterial
	for scene: String in ["raven_keep", "salt_road", "raven_keep", ""]:
		ground.render(camera, siege, 0.0, "plain", scene)
		assert_eq(shader.get_shader_parameter("hay_meadow"), scene == "raven_keep", str(scene))
	ground.free()


func test_perimeter_roads_take_the_exact_centers_of_all_four_gates() -> void:
	var ground := StonewatchGround.new()
	ground._ready()
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field())
	var wall := siege.fortress
	var camera := Rect2(0, -250, 1920, 1080)
	ground.render(camera, siege, 0.0, "")
	var surface := ground.material as ShaderMaterial
	# The castle's streets reach the shader: every gate has its road, the court its lanes.
	var ways := CastleWays.of(wall, siege.court)
	assert_eq(surface.get_shader_parameter("way_count"), ways.size())
	assert_true(ways.size() <= CastleWays.MOST)
	for gate in wall.gates:
		assert_true(CastleWays.distance(ways, wall.center(gate)) < 0.0, "a road through each gate")
	assert_eq(surface.get_shader_parameter("court_paving"), CitadelCourt.paving_masks(true))
	var small_siege := SiegeBattle.new(db.siege, BattleSetup.FIELD)
	ground.render(camera, small_siege, 0.0, "")
	assert_eq(surface.get_shader_parameter("way_count"), 0)
	assert_eq(surface.get_shader_parameter("court_paving"), CitadelCourt.paving_masks())
	ground.free()


## Reduced ground detail (Android): the shader paints a smaller off-screen image under the
## same camera, and the ground stretches it back over the whole view.
func test_reduced_detail_paints_the_same_view_off_screen() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(800, 450)
	tree.root.add_child(viewport)
	var ground := StonewatchGround.new()
	viewport.add_child(ground)
	viewport.canvas_transform = Transform2D(0.0, Vector2(2.0, 2.0), 0.0, Vector2(-300, -100))
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, BattleSetup.FIELD)
	var camera := Rect2(150, 50, 400, 225)
	ground.render(camera, siege, 0.0, "")
	var surface := ground.material as ShaderMaterial
	assert_true(surface != null, "full detail paints with the shader directly")
	ground.set_detail_scale(0.75)
	assert_eq(ground.detail_scale(), 0.75)
	assert_true(ground.material == null, "the off-screen image is drawn as a plain texture")
	var port: SubViewport = ground.get("_port")
	assert_eq(port.size, Vector2i(600, 338))
	var painter: GroundPainter = ground.get("_painter")
	assert_eq(painter.material, surface, "the same shader and parameters paint off screen")
	assert_true(painter.area.is_equal_approx(camera.grow(32.0)))
	# A point of the field lands on the same share of both images.
	var field_point := Vector2(400, 150)
	var on_screen := viewport.canvas_transform * field_point
	var off_screen := port.canvas_transform * field_point
	assert_true((off_screen / Vector2(port.size)).is_equal_approx(on_screen / Vector2(800, 450)))
	var shown: Rect2 = ground.get("_shown")
	assert_true(shown.is_equal_approx(Rect2(150, 50, 400, 225)), str(shown))
	# The camera moves: the off-screen canvas follows on the next frame.
	viewport.canvas_transform = Transform2D(0.0, Vector2(2.0, 2.0), 0.0, Vector2(-500, -100))
	await frames(2)
	assert_true((port.canvas_transform * Vector2(250, 50)).is_equal_approx(Vector2.ZERO))
	ground.render(camera, null, 0.0, "")
	assert_eq(port.render_target_update_mode, SubViewport.UPDATE_DISABLED, "no siege, no pass")
	ground.set_detail_scale(2.0)
	assert_eq(ground.detail_scale(), 1.0)
	assert_eq(ground.material, surface)
	assert_true(ground.get("_port") == null)
	ground.set_detail_scale(0.1)
	assert_eq(ground.detail_scale(), 0.5)
	viewport.queue_free()
	await frames(2)


func test_reduced_ground_reuses_an_unchanged_image_and_invalidates_its_inputs() -> void:
	var external := RegEx.create_from_string("\\b(TIME|hint_screen_texture)\\b")
	assert_true(
		external.search(StonewatchGround.SURFACE.code) == null, "the shader has no live inputs"
	)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(800, 450)
	tree.root.add_child(viewport)
	var ground := StonewatchGround.new()
	viewport.add_child(ground)
	assert_true(ground._reuse_ground_pass, "reduced detail caches on desktop too")
	assert_eq(ground.detail_scale(), 1.0)
	assert_true(ground._port == null, "default full detail is still direct")
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 13, db.siege.march_field())
	var siege := SiegeBattle.new(db.siege, world.bounds)
	world.siege = siege
	world.front = Battlefront.new(
		db, {"faction": "barons", "weather": "day", "terrain": "plain", "objective": "hold"}, false
	)
	var camera := Rect2(1000, 0, 800, 450)
	ground.set_detail_scale(0.75)
	var port := ground._port
	assert_eq(port.render_target_update_mode, SubViewport.UPDATE_DISABLED, "open field")
	ground.render_battle(camera, world, 0.0, "raven_keep")
	assert_eq(port.render_target_update_mode, SubViewport.UPDATE_ONCE)
	assert_eq(ground._ground_frame, Engine.get_process_frames(), "first terrain pass")
	await frames(1)
	assert_eq(ground.measured_viewport(), port.get_viewport_rid(), "previous render")
	await frames(1)
	ground.render_battle(camera, world, 0.0, "raven_keep")
	assert_true(ground._ground_frame < Engine.get_process_frames(), "static frame: no new pass")
	assert_false(ground.measured_viewport().is_valid(), "cached GPU timing is stale")
	var last_pass := ground._ground_frame
	for _frame in 4:
		await frames(1)
		ground.render_battle(camera, world, 0.0, "raven_keep")
		assert_eq(ground._ground_frame, last_pass, "static frames never send the ground pass")
	# Weather grades the composed world above the ground; a rain-only change is not a
	# terrain input. The atmosphere must still redraw with its current mood.
	var atmosphere := BattleAtmosphere.new()
	viewport.add_child(atmosphere)
	world.front.weather = "rain"
	atmosphere.render(camera, world, 0.0)
	assert_true(atmosphere.visible)
	assert_eq(atmosphere._surface.get_shader_parameter("mood"), int(BattleAtmosphere.Mood.RAIN))
	ground.render_battle(camera, world, 0.0, "raven_keep")
	assert_eq(ground._ground_frame, last_pass, "rain is an independent compositing layer")
	ground.render_battle(camera, world, 0.25, "raven_keep")
	assert_eq(ground._ground_frame, Engine.get_process_frames(), "moving battle clock")
	await frames(1)
	viewport.canvas_transform = Transform2D.IDENTITY.translated(Vector2(20, 12))
	ground._process(0)
	assert_eq(ground._ground_frame, Engine.get_process_frames(), "held frame pans")
	await frames(1)
	viewport.canvas_transform = Transform2D.IDENTITY.scaled(Vector2(0.65, 0.65))
	ground._process(0)
	assert_eq(ground._ground_frame, Engine.get_process_frames(), "held frame zooms")
	await frames(1)
	viewport.size = Vector2i(900, 480)
	ground._process(0)
	assert_eq(port.size, Vector2i(675, 360), "new image size")
	assert_eq(ground._ground_frame, Engine.get_process_frames(), "resize invalidates")
	await frames(1)
	ground.render_battle(camera, world, 0.25, "salt_road")
	assert_eq(ground._season, "autumn", "scene season changes ground textures")
	assert_eq(ground._ground_frame, Engine.get_process_frames(), "landscape changes")
	await frames(1)
	world.front.layout = "river"
	ground.render_battle(camera, world, 0.25, "salt_road")
	assert_eq(ground._ground_frame, Engine.get_process_frames(), "moat changes")
	await frames(1)
	siege.works.revision += 1
	ground.render_battle(camera, world, 0.25, "salt_road")
	assert_eq(ground._ground_frame, Engine.get_process_frames(), "court changes")
	await frames(1)
	ground.set_detail_scale(0.5)
	assert_eq(port.size, Vector2i(450, 240))
	assert_eq(ground._ground_frame, Engine.get_process_frames(), "profile changes")
	await frames(1)
	ground.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	ground._process(0)
	assert_eq(ground._ground_frame, Engine.get_process_frames(), "resume refreshes the image")
	await frames(1)
	world.siege = null
	ground.render_battle(camera, world, 0.25, "salt_road")
	assert_eq(port.render_target_update_mode, SubViewport.UPDATE_DISABLED, "no siege pass")
	world.siege = siege
	ground.render_battle(camera, world, 0.25, "salt_road")
	assert_eq(ground._ground_frame, Engine.get_process_frames(), "siege comes back")
	ground.set_detail_scale(1.0)
	assert_true(ground._port == null, "full detail draws straight into the parent")
	assert_eq(ground.material, ground._surface, "the original shader paints full detail")
	viewport.queue_free()
	await frames(2)


func test_android_ground_detail_option() -> void:
	var options := GameOptions.new()
	assert_eq(GameOptions.GROUND_DETAILS, [1.0, 0.75, 0.5])
	assert_eq(GameOptions.GROUND_DETAILS[options.android_ground_detail], 0.75)
	assert_eq(options.ground_detail_for(false), 1.0, "desktop keeps the full ground")
	options.apply({"android_ground_detail": 0})
	var copy := GameOptions.new()
	copy.apply(options.snapshot())
	assert_eq(copy.android_ground_detail, 0)
	copy.apply({})
	assert_eq(copy.android_ground_detail, 1)
	copy.apply({"android_ground_detail": 9})
	assert_eq(copy.android_ground_detail, 2)


func test_desktop_ground_detail_option() -> void:
	var options := GameOptions.new()
	assert_eq(options.desktop_ground_detail, 0, "a computer starts with the full ground")
	assert_eq(options.ground_detail_for(false), 1.0)
	assert_eq(options.ground_detail_for(true), 0.75, "the phone keeps its own default")
	options.apply({"desktop_ground_detail": 2})
	assert_eq(options.ground_detail_for(false), 0.5)
	assert_eq(options.ground_detail_for(true), 0.75, "the two choices are separate")
	var copy := GameOptions.new()
	copy.apply(options.snapshot())
	assert_eq(copy.desktop_ground_detail, 2)
	copy.apply({"desktop_ground_detail": -3})
	assert_eq(copy.desktop_ground_detail, 0)
	copy.apply({"desktop_ground_detail": 9})
	assert_eq(copy.desktop_ground_detail, 2)


func _check_family(prefix: String, textures: Array[Texture2D]) -> void:
	for state in textures.size():
		var path := FortressArt.PATH + "%s_%d.png" % [prefix, state]
		var original := load(path) as Texture2D
		var actual := textures[state].get_image()
		var before := original.get_image()
		assert_eq(actual.get_size(), before.get_size(), path)
		assert_eq(actual.get_used_rect(), before.get_used_rect(), path)
		assert_eq(actual.get_pixel(0, 0).a, 0.0, path)


func test_countryside_stays_off_the_field_in_every_scene() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var scenes := CountryScene.ids()
	scenes.append("default")
	for bounds: Rect2 in [BattleSetup.FIELD, db.siege.march_field()]:
		var wall := SiegeFortress.new(db.siege, bounds)
		var field := BattleSpace.PROJECTION * wall.bounds
		# Props stand clear of the field: nothing tall hides troops or promises cover.
		var clear := field.grow_individual(0, 12, 0, 0)
		for scene_id in scenes:
			var scene := CountryScene.named(scene_id)
			for terrain: String in ["plain", "ford", "port", "pass"]:
				var plan := CountrysideLayout.compose(wall, terrain, scene)
				var label := "%s %s" % [scene_id, terrain]
				assert_true(plan.parcels.size() <= CountrysideLayout.MAX_PARCELS, label)
				assert_eq(plan.parcels.size(), plan.kinds.size(), label)
				for item in plan.items:
					assert_true(not clear.has_point(item.foot), "%s %s" % [label, item.foot])
				for parcel in plan.parcels:
					var centre := Vector2(parcel.x, parcel.y * BattleSpace.DEPTH)
					assert_true(not field.has_point(centre), label)
				for herd in plan.herds:
					assert_true(not field.has_point(Vector2(herd.x, herd.y)), label)


func test_countryside_is_the_same_every_time() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var wall := SiegeFortress.new(db.siege, db.siege.march_field())
	var first := CountrysideLayout.compose(wall, "plain", CountryScene.named("white_mill"))
	var again := CountrysideLayout.compose(wall, "plain", CountryScene.named("white_mill"))
	assert_eq(first.items.size(), again.items.size())
	assert_eq(first.parcels, again.parcels)
	for i in first.items.size():
		assert_eq(first.items[i].foot, again.items[i].foot)
		assert_eq(first.items[i].cell, again.items[i].cell)
	var other := CountrysideLayout.compose(wall, "plain", CountryScene.named("cinder_yard"))
	assert_true(other.parcels != first.parcels)


func test_ground_details_are_ankle_high_repeatable_and_off_the_road() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var wall := SiegeFortress.new(db.siege, db.siege.march_field())
	var scene := CountryScene.named("white_mill")
	var first := CountrysideLayout.compose(wall, "plain", scene)
	var again := CountrysideLayout.compose(wall, "plain", scene)
	assert_true(first.details.size() > 500, "the ground is dressed")
	assert_eq(first.details.size(), again.details.size())
	var inside := 0
	for i in first.details.size():
		var detail := first.details[i]
		assert_eq(detail.sheet, "details")
		assert_eq(detail.foot, again.details[i].foot)
		if first.field.has_point(detail.foot):
			inside += 1
			var gap := CountryGround.road_gap(first, detail.foot)
			assert_true(gap >= CountrysideDetails.VERGE_CLEAR, str(detail.foot))
	assert_true(inside > 100, "the field has its own grass and flowers")


func test_the_yard_grows_grass_off_the_paving_and_the_road() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field())
	var wall := siege.fortress
	var court := CitadelBuildings.court_point(siege)
	var scene := CountryScene.named("default")
	var plan := CountrysideLayout.compose(wall, "plain", scene)
	var outside := plan.details.size()
	CountrysideDetails.courtyard(plan, scene, court, wall)
	assert_true(plan.details.size() > outside + 50, "the yard is dressed")
	var ways := CastleWays.of(wall, siege.court)
	var yard: Rect2 = BattleSpace.PROJECTION * wall.ring.courtyard
	for detail in plan.details:
		if not yard.has_point(detail.foot):
			continue
		var ground := Vector2(detail.foot.x, detail.foot.y / BattleSpace.DEPTH)
		assert_true(CastleWays.distance(ways, ground) > 0.0, "on a street: %s" % detail.foot)


func test_farms_have_yards_and_the_road_has_its_signposts() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var wall := SiegeFortress.new(db.siege, db.siege.march_field())
	var plan := CountrysideLayout.compose(wall, "plain", CountryScene.named("default"))
	var names: Array[String] = []
	for item in plan.items:
		if item.sheet in ["props", "yard"]:
			names.append(EnvironmentKit.sheet(item.sheet).props[item.cell])
	assert_true(names.size() >= 8, "the countryside has its everyday things: %s" % [names])
	assert_true("signpost" in names, "a signpost where the road leaves the field")
	for herd in plan.herds:
		assert_true(herd.z >= 0.0 and herd.z < CountryLife.HERD_KINDS.size(), str(herd))


func test_every_story_battle_has_a_scene_the_layout_knows() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var story := StoryCatalog.load_default(db)
	var scenes := CountryScene.ids()
	for id in story.order:
		assert_true(id in scenes, "no scene for " + id)
	for id in scenes:
		assert_true(id in story.order, "scene for no battle: " + id)
		var scene := CountryScene.named(id)
		assert_true(scene.season in CountryScene.SEASONS, id)
		assert_true(scene.forest in CountryScene.FORESTS, id)
		assert_true(scene.cliffs in CountryScene.CLIFFS, id)
		assert_true(scene.cover.is_empty() or scene.cover in CountrysideLayout.CROPS, id)
		assert_true(not scene.farms.is_empty(), id)
		for crop in scene.farms:
			assert_true(crop in CountrysideLayout.CROPS, "%s: %s" % [id, crop])
		for piece in scene.sets:
			assert_true(piece.kind in CountrysideSets.KINDS, "%s: %s" % [id, piece.kind])
	for sheet: String in ["trees", "small", "fences", "buildings", "landmarks"]:
		assert_true(EnvironmentKit.sheet(sheet) != null, sheet)


func test_countryside_follows_the_battle_clock_and_startles() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field())
	var field := BattleSpace.PROJECTION * siege.fortress.bounds
	var ground := StonewatchGround.new()
	ground._ready()
	ground.render(field, siege, 0.0, "")
	var shader := ground.material as ShaderMaterial
	assert_eq(shader.get_shader_parameter("valley_yards"), true)
	var life := ground._country.life
	var plan := ground._country.plan
	assert_true(plan.parcels.size() > 10)
	assert_eq(shader.get_shader_parameter("parcel_count"), plan.parcels.size())
	var sails := 0
	for item in plan.items:
		sails += int(item.life == "sails")
	assert_eq(sails, 1)
	ground.render(field, siege, 3.0 * SimWorld.TICK_RATE, "plain")
	assert_true(is_equal_approx(life.seconds, 3.0))
	ground.render(field, siege, 3.0 * SimWorld.TICK_RATE, "plain")
	assert_true(is_equal_approx(life.seconds, 3.0))
	# A click among the sheep scares them off; a click on empty woods does not. (The plan is
	# the one drawn now: another terrain name lays the country out anew.)
	plan = ground._country.plan
	assert_true(not plan.herds.is_empty())
	var herd := Vector2(plan.herds[0].x, plan.herds[0].y)
	assert_true(life.poke(herd))
	var home := life._animal_at(0)
	ground.render(field, siege, 4.0 * SimWorld.TICK_RATE, "plain")
	assert_true(life._animal_at(0).distance_to(herd) > home.distance_to(herd) + 20.0)
	assert_true(not ground.poke(Vector2(field.get_center().x, field.position.y - 3000.0)))
	for terrain: String in ["ford", "port", "pass"]:
		ground.render(field, siege, 0.0, terrain)
		assert_eq(shader.get_shader_parameter("valley_yards"), false)
	ground.free()


func test_terrain_variants_keep_reeds_out_of_crossings_and_rocks_off_roads() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var bounds := db.siege.march_field()
	var wall := SiegeFortress.new(db.siege, bounds)
	var gate_y := wall.segments[wall.gate_index].center() * BattleSpace.DEPTH
	bounds = wall.bounds
	var ford := FrontArt.layout_for("ford", bounds)
	var port := FrontArt.layout_for("port", bounds)
	var pass_shape := FrontArt.layout_for("pass", bounds)
	var river_plants := 0
	var coast_plants := 0
	var shelf_rocks := 0
	for patch in BattlefieldDressing.compose(wall, "ford"):
		if patch.kind == BattlefieldDressing.Kind.REEDS:
			assert_true(
				patch.rect.end.y < gate_y - ford.w or patch.rect.position.y > gate_y + ford.w
			)
			river_plants += 1
	for patch in BattlefieldDressing.compose(wall, "port"):
		if patch.kind == BattlefieldDressing.Kind.REEDS:
			assert_true(absf(patch.rect.get_center().y - port.z) < 16.0)
			coast_plants += 1
	for patch in BattlefieldDressing.compose(wall, "pass"):
		if patch.kind == BattlefieldDressing.Kind.ROCKS:
			var on_shelf := patch.rect.position.x > pass_shape.y
			var away := (
				patch.rect.end.y < gate_y - pass_shape.w
				or patch.rect.position.y > gate_y + pass_shape.w
			)
			assert_true(on_shelf and away)
			shelf_rocks += 1
	assert_true(river_plants >= 8)
	assert_true(coast_plants >= 8)
	assert_true(shelf_rocks >= 8)


func test_country_life_draws_only_what_is_on_screen() -> void:
	var life := CountryLife.new()
	assert_true(life._seen().has_point(Vector2(90000.0, -90000.0)), "no viewport: everything")
	tree.root.add_child(life)
	var seen := life._seen()
	assert_true(seen.size.x < 100000.0, "in a viewport: the screen and a margin round it")
	assert_true(seen.has_point(Vector2(10.0, 10.0)))
	life.position = Vector2(-5000.0, 0.0)  # the camera looks elsewhere
	assert_false(life._seen().has_point(Vector2(10.0, 10.0)))
	assert_true(life._seen() != seen, "a new view asks for a redraw (set_clock)")
	life.queue_free()
	await frames(1)
