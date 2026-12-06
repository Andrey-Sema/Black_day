extends TestCase
## Birds on the open field (FieldLife): flocks peck clear of the castle, take wing when troops
## come near or the field is clicked, settle again away from the troops, roost at night, and
## life goes on in real time while the battle clock has not started.

const FIELD := Rect2(0.0, 0.0, 4000.0, 1100.0)
const CASTLE := Rect2(0.0, 0.0, 900.0, 1100.0)


func _life(seed: int, season: String = "summer") -> FieldLife:
	var life := FieldLife.new()
	tree.root.add_child(life)
	life.take(FIELD, CASTLE, season, seed)
	return life


func test_flocks_settle_on_the_open_field_the_same_way_each_time() -> void:
	var life := _life(11)
	var again := _life(11)
	assert_true(life.flocks.size() >= 3 and life.flocks.size() <= 9, str(life.flocks.size()))
	assert_eq(life.flocks.size(), again.flocks.size())
	var keep_off := CASTLE.grow(FieldLife.MARGIN)
	for i in life.flocks.size():
		var flock := life.flocks[i]
		assert_eq(flock.at, again.flocks[i].at, "deterministic")
		assert_false(keep_off.has_point(flock.at), "no flock inside the walls: %s" % flock.at)
		assert_true(FIELD.has_point(flock.at))
	life.free()
	again.free()


func test_troops_scare_a_flock_off_and_it_lands_away_from_them() -> void:
	var life := _life(5)
	var flock := life.flocks[0]
	var troops := PackedVector2Array([flock.at + Vector2(40.0, 0.0)])
	var clock := 1.0
	life.watch(clock, troops, false)
	clock += 0.2
	life.watch(clock, troops, false)
	assert_true(flock.flying, "the flock takes wing")
	assert_true(life.bird_at(flock, 0).z >= 0.0)
	for i in 200:
		clock += 0.2
		life.watch(clock, troops, false)
		if not flock.flying:
			break
	assert_false(flock.flying, "it lands again")
	assert_true(
		flock.at.distance_to(troops[0]) > FieldLife.ALARM_RADIUS,
		"away from the troops: %.0f px" % flock.at.distance_to(troops[0])
	)
	life.free()


func test_birds_roost_at_night_and_a_click_startles_them() -> void:
	var life := _life(23)
	var flock := life.flocks[0]
	var troops := PackedVector2Array([flock.at])
	life.watch(1.0, troops, true)
	life.watch(1.2, troops, true)
	assert_false(flock.flying, "at night the flock stays put")
	assert_true(life.poke(flock.at), "a click by the flock")
	assert_true(flock.flying)
	assert_false(life.poke(Vector2(-5000.0, -5000.0)), "a click far from every flock")
	life.free()


func test_life_goes_on_before_the_battle_clock_starts() -> void:
	var life := _life(3, "autumn")
	life.watch(0.0, PackedVector2Array(), false)
	life._process(0.5)
	life._process(0.5)
	life.watch(0.0, PackedVector2Array(), false)
	assert_near(life.seconds, 1.0, 0.001, "deployment runs on real time")
	life.watch(2.0, PackedVector2Array(), false)
	assert_near(life.seconds, 3.0, 0.001, "then the battle clock, without a jump back")
	life._process(0.5)
	assert_near(life.seconds, 3.0, 0.001, "a paused battle holds still")
	life.clear()
	assert_eq(life.flocks.size(), 0)
	assert_eq(life.seconds, 0.0)
	life.free()


func test_every_season_grades_the_field_and_its_decals() -> void:
	for season in CountryScene.SEASONS:
		assert_true(CountrysideLayout.SEASON_GRADE.has(season), season)
	var summer: Color = CountrysideLayout.SEASON_GRADE["summer"]
	assert_eq(summer.a, 0.0, "the painted meadow is summer: left as it is")
	var ash: Color = CountrysideLayout.SEASON_GRADE["ash"]
	var winter: Color = CountrysideLayout.SEASON_GRADE["winter"]
	assert_true(ash.a > 0.3 and winter.a > 0.3, "ash and winter drain the green")
	var dressing := BattlefieldDressing.new()
	dressing.set_season("winter", winter)
	assert_true(dressing.material is ShaderMaterial)
	dressing.free()


func test_each_scene_lays_its_own_meadow_inside_the_field() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var wall := SiegeFortress.new(db.siege, db.siege.march_field())
	var field := BattleSpace.PROJECTION * wall.bounds
	var stock := BattlefieldDressing.compose(wall, "plain")
	var again := BattlefieldDressing.compose(wall, "plain", 0)
	assert_eq(stock.size(), again.size(), "seed 0 is the stock field")
	var looks: Dictionary[String, bool] = {}
	for scene: String in ["winter_road", "cinder_yard", "salt_road", "first"]:
		var patches := BattlefieldDressing.compose(wall, "plain", absi(hash(scene)))
		assert_true(patches.size() >= 10, "%s keeps a meadow: %d" % [scene, patches.size()])
		var key := ""
		for patch in patches:
			assert_true(field.encloses(patch.rect), "%s: inside the field" % scene)
			key += str(patch.rect.position.round())
		looks[key] = true
		var same := BattlefieldDressing.compose(wall, "plain", absi(hash(scene)))
		assert_eq(same.size(), patches.size(), "deterministic")
	assert_eq(looks.size(), 4, "no two scenes wear the same meadow")


func test_snow_caps_roofs_in_winter_and_leaves_summer_alone() -> void:
	assert_true(SeasonCap.material("summer") == null)
	assert_true(SeasonCap.material("autumn") == null)
	var snow := SeasonCap.material("winter")
	var ash := SeasonCap.material("ash")
	assert_true(snow != null and ash != null)
	var cap: Vector4 = snow.get_shader_parameter("cap")
	assert_true(cap.x > 0.85 and cap.w > 0.5, "white and thick: %s" % cap)
	var soot: Vector4 = ash.get_shader_parameter("cap")
	assert_true(soot.x < 0.6 and soot.w < cap.w, "a grey dusting: %s" % soot)
	assert_true(snow.shader == ash.shader, "one shader for every season")


func test_landscape_labels_stay_clear_of_the_seasons_cover() -> void:
	var layer := LandscapeLayer.new()
	tree.root.add_child(layer)
	await frames(1)
	SiegeView.held_labels.clear()
	SiegeView.hold_labels = true
	SiegeView._label(layer, Vector2(10.0, 20.0), "BREACH", Color.WHITE, 14)
	SiegeView.hold_labels = false
	assert_eq(SiegeView.held_labels.size(), 1, "held for the label layer, not drawn")
	SiegeView.held_labels.clear()
	WallGrowth.bare = true
	assert_eq(WallGrowth.look_of(null), 0, "bare walls in winter and ash")
	WallGrowth.bare = false
	layer.queue_free()
	await frames(1)
