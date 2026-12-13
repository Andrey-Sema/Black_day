extends TestCase


func test_artillery_uses_independent_layers_with_a_fixed_foot_and_shadow() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field())
	var wall := siege.fortress
	var foot := Vector2(640.0, 280.0)
	for i in FortressArtillery.PROFILES.size():
		var kind := FortressArtillery.PROFILES[i]
		var tower := SiegeTower.new(1, db.siege.towers[kind], 17)
		tower.set_ground(Vector2(700.0, 440.0), wall)
		for width: float in [INF, 64.0]:
			var body := TowerArt.tower_body(foot, tower, width)
			var pick := TowerArt.pick_bounds(foot, tower, width, 1.0)
			var shadow := FortressArtillery.shadow_rect(foot, FortressArtillery.fit(i, width))
			tower.aim = 180
			assert_eq(TowerArt.bearing(wall, tower), -1.0)
			assert_eq(TowerArt.tower_body(foot, tower, width), body)
			assert_eq(TowerArt.pick_bounds(foot, tower, width, -1.0), pick)
			assert_eq(FortressArtillery.shadow_rect(foot, FortressArtillery.fit(i, width)), shadow)
			assert_eq(body.get_center().x, foot.x)
			assert_true(body.has_point(foot))
			assert_true(FortressArtillery.EAST[i] != FortressArtillery.WEST[i])
			var right := FortressArtillery.launch(foot, i, width, 1.0)
			var left := FortressArtillery.launch(foot, i, width, -1.0)
			assert_near(right.x - foot.x, foot.x - left.x)
			assert_near(right.y, left.y)
			assert_true(right.x > foot.x and left.x < foot.x)
			assert_true(right.y < FortressArtillery.mount(foot, i).y)
			tower.aim = 0
		tower.hp = 0
		assert_eq(TowerArt.variant(tower), TowerArt.Kind.RUIN)
		assert_true(TowerArt.tower_body(foot, tower) != FortressArtillery.body(foot, Vector2.ONE))


func test_a_cocked_catapult_loads_behind_its_aim_and_releases_forward() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var period := db.siege.towers[&"catapult"].period
	var foot := Vector2(640.0, 280.0)
	for direction: float in [1.0, -1.0]:
		for width: float in [INF, 64.0]:
			var fit := FortressArtillery.fit(2, width)
			var axle := foot + Vector2(0.5 * direction, -106.25) * fit
			var loaded := TowerWeaponArt.fitted_cup(
				axle, fit, direction, TowerWeaponArt.lever_angle(period, period)
			)
			var release := TowerWeaponArt.fitted_cup(
				axle, fit, direction, TowerWeaponArt.lever_angle(0.0, period)
			)
			assert_true((loaded.x - axle.x) * direction < -30.0)
			assert_true((release.x - axle.x) * direction > 0.0)
			assert_true(
				release.is_equal_approx(FortressArtillery.launch(foot, 2, width, direction))
			)
			for t in period + 1:
				var angle := TowerWeaponArt.lever_angle(t, period)
				var cup := TowerWeaponArt.fitted_cup(axle, fit, direction, angle)
				assert_true(cup.y < axle.y, "the cup travels above the deck throughout the reset")
