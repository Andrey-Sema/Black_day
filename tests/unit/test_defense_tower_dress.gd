extends TestCase


func test_all_purchase_profiles_have_icons_and_approved_art_uses_its_own_texture() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var approved: Array[StringName] = [&"watch", &"arrow", &"crossbow"]
	for profile: StringName in db.siege.towers:
		var texture := UiIcons.tower(profile)
		var artillery := FortressArtillery.icon(profile)
		if artillery != null:
			assert_eq(texture, artillery, String(profile))
			assert_true(texture.get_width() > 0 and texture.get_height() > 0, String(profile))
			assert_true(texture.get_width() <= 144 and texture.get_height() <= 144, String(profile))
			continue
		var icon := texture as AtlasTexture
		assert_true(icon != null, String(profile))
		if icon == null:
			continue
		var index := approved.find(profile)
		assert_eq(DefenseTowerDress.cell_for(profile), index, String(profile))
		assert_eq(icon.atlas == DefenseTowerDress.STRUCTURES, index >= 0, String(profile))
		if index >= 0:
			var cell := Rect2(Vector2(index * 360.0, 0.0), Vector2(360.0, 536.0))
			assert_true(cell.encloses(icon.region), String(profile))
	assert_eq(DefenseTowerDress.STRUCTURES.get_size(), Vector2(1080.0, 536.0))
	assert_eq(DefenseTowerDress.SHADOWS.get_size(), Vector2(1584.0, 192.0))


func test_artillery_catalog_icons_are_distinct_and_do_not_reuse_the_gun_atlas() -> void:
	var paths: Array[String] = []
	for profile: StringName in FortressArtillery.PROFILES:
		var icon := UiIcons.tower(profile)
		assert_true(icon != null)
		assert_true(icon.resource_path.ends_with(String(profile) + "_icon.png"), String(profile))
		assert_true(not paths.has(icon.resource_path), String(profile))
		paths.append(icon.resource_path)
	assert_eq(FortressArtillery.icon(&"bombard"), null)
	assert_eq(FortressArtillery.icon(&"arquebus"), null)


func test_extra_canvas_never_moves_the_old_foot_or_pick_area() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var foot := Vector2(640.0, 280.0)
	for profile: StringName in DefenseTowerDress.PROFILES:
		var tower := SiegeTower.new(1, db.siege.towers[profile], 17)
		for level: int in [1, 3]:
			tower.level = level
			for width: float in [INF, 64.0]:
				var scale := TowerArt.scale_for(tower)
				var old := TowerArt.atlas_body(foot, TowerArt.variant(tower), scale, width)
				var art := DefenseTowerDress.body(old, scale)
				assert_eq(TowerArt.tower_body(foot, tower, width), old)
				assert_eq(old.position.x, art.position.x)
				assert_eq(old.size.x, art.size.x)
				assert_near(old.position.y + 435.0 * scale, art.position.y + 472.0 * scale)
				assert_near(art.size.y / scale, 536.0)
				assert_true(TowerArt.pick_bounds(foot, tower, width).has_point(foot))
		tower.hp = 0
		assert_eq(TowerArt.variant(tower), TowerArt.Kind.RUIN)


func test_crossbow_bolt_uses_the_new_mouth_on_either_side_and_keeps_impact() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field())
	var section := siege.fortress.segments[siege.fortress.gate_index + 1]
	assert_true(WallTowerWorks.build(siege, section.index, &"crossbow"))
	var tower := siege.tower_on(section.index)
	if tower == null:
		fail("fixture did not place a crossbow")
		return
	var origin := tower.point(siege.fortress)
	var foot := MarchFortress.tower_foot(siege, tower.site)
	var fit := TowerArt.tower_body(foot, tower, TowerArt.module_width(siege, tower))
	for direction: float in [1.0, -1.0]:
		var point := origin + Vector2(200.0 * direction, 0.0)
		var shot := SiegeShot.new(SiegeShot.Target.AREA, 0, origin, point, 12, 20, 1)
		shot.look = &"crossbow"
		shot.weapon_side = direction
		var x := fit.position.x + fit.size.x * (323.0 / 360.0)
		var y := fit.position.y + 142.0 * TowerArt.scale_for(tower)
		var expected := Vector2(foot.x + direction * (x - foot.x), y)
		var offset := SiegeFlightArt.muzzle_offset(siege, shot)
		assert_true(SiegeFlightArt.flight(shot, shot.start_tick, offset).is_equal_approx(expected))
		assert_eq(SiegeFlightArt.flight(shot, shot.hit_tick, offset), BattleSpace.project(point))
