extends TestCase


func test_all_purchase_profiles_have_icons_and_approved_art_uses_its_own_texture() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var approved: Array[StringName] = [&"watch", &"arrow", &"crossbow"]
	var secondary: Array[StringName] = [&"bombard", &"tar", &"healing", &"trapper"]
	assert_eq(db.siege.towers.size(), 15)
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
		var extra := secondary.find(profile)
		assert_eq(DefenseTowerDress.secondary_cell_for(profile), extra, String(profile))
		assert_eq(icon.atlas == DefenseTowerDress.SECONDARY, extra >= 0, String(profile))
		if extra >= 0:
			var cell := Rect2(Vector2(extra * 360.0, 0.0), Vector2(360.0, 492.0))
			assert_true(cell.encloses(icon.region), String(profile))
		elif profile == &"ballista":
			assert_eq(icon.atlas, TowerArt.own_picture(&"ballista"))
		elif profile == ArquebusGallery.PROFILE:
			assert_eq(icon.atlas, ArquebusGallery.ICON)
			assert_true(icon.atlas != (UiIcons.tower(&"bombard") as AtlasTexture).atlas)
		elif index < 0:
			assert_eq(icon.atlas, TowerArt.STRUCTURES, String(profile))
	assert_eq(DefenseTowerDress.SECONDARY.get_size(), Vector2(1440.0, 492.0))
	assert_eq(DefenseTowerDress.SECONDARY_SHADOWS.get_size(), Vector2(2112.0, 192.0))
	assert_eq(DefenseTowerDress.BALLISTA_SHADOW.get_size(), Vector2(920.0, 352.0))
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


func test_secondary_tower_art_leaves_the_old_pick_and_launch_geometry_in_place() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var foot := Vector2(640.0, 280.0)
	for profile: StringName in DefenseTowerDress.SECONDARY_PROFILES:
		var tower := SiegeTower.new(1, db.siege.towers[profile], 17)
		for width: float in [INF, 64.0]:
			var scale := TowerArt.scale_for(tower)
			var original := TowerArt.atlas_body(foot, TowerArt.variant(tower), scale, width)
			assert_eq(TowerArt.tower_body(foot, tower, width), original)
			assert_true(TowerArt.pick_bounds(foot, tower, width).has_point(foot))
		tower.hp = 0
		assert_eq(TowerArt.variant(tower), TowerArt.Kind.RUIN)
	for width: float in [INF, 64.0]:
		var size := Vector2(minf(98.0, width), 98.0)
		var fit := size / 524.0
		var shadow := DefenseTowerDress.ballista_shadow_rect(foot, size, 524.0)
		assert_true((shadow.position + Vector2(304.0, 82.0) * fit).is_equal_approx(foot))
		assert_true(shadow.size.is_equal_approx(Vector2(920.0, 352.0) * fit))


func test_the_gate_card_follows_the_east_and_west_battlefield_atlases() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for legacy: bool in [false, true]:
		var wall := SiegeFortress.new(db.siege, db.siege.march_field(true), legacy)
		var west := 0
		var east := 0
		for gate: SiegeSegment in wall.gates:
			var is_west := wall.ring.run_of(gate) == 1
			west += int(is_west)
			east += int(not is_west)
			var expected: Texture2D
			if is_west:
				expected = (
					MarchFortress.RING_REAR_GATEHOUSE if legacy else MarchFortress.RING_REAR_GATE_64
				)
			else:
				expected = MarchFortress.GATEHOUSE if legacy else MarchFortress.RING_FRONT_GATE_64
			var icon := UiIcons.gate(wall, gate) as AtlasTexture
			assert_true(icon != null)
			if icon != null:
				assert_eq(icon.atlas, expected)
				assert_eq(MarchFortress.gate_atlas(wall, gate), expected)
				var button := Button.new()
				UiIcons.dress_gate(button, wall, gate)
				assert_eq(button.icon, icon)
				var fitted := button.custom_minimum_size
				UiIcons.dress_gate(button, wall, gate)
				assert_eq(button.custom_minimum_size, fitted)
				button.free()
				assert_true(
					MarchFortress.cell_region(UiIcons.CLOSED_GATE_CELL).encloses(icon.region)
				)
		assert_eq(west, 2)
		assert_eq(east, 2)
