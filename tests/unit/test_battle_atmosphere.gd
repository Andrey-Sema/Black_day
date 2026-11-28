extends TestCase
## Checks that the view follows replay weather, movement terrain and incoming shots.


func test_raid_and_night_preparation_grade_the_whole_scene() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 1, BattleSetup.FIELD)
	assert_eq(BattleAtmosphere.mood_for(world), BattleAtmosphere.Mood.CLEAR)
	world.siege = SiegeBattle.new(db.siege, world.bounds)
	world.front = Battlefront.new(
		db, {"faction": "barons", "terrain": "plain", "weather": "fog", "objective": "hold"}, false
	)
	assert_eq(BattleAtmosphere.mood_for(world), BattleAtmosphere.Mood.FOG)
	world.siege.phase = SiegeBattle.Phase.NIGHT
	assert_eq(BattleAtmosphere.mood_for(world), BattleAtmosphere.Mood.NIGHT)
	world.siege.phase = SiegeBattle.Phase.ASSAULT
	world.front = null
	world.commander = AssaultDirector.new(db.rules.director, 0, 0, true)
	assert_eq(BattleAtmosphere.mood_for(world), BattleAtmosphere.Mood.NIGHT)


func test_terrain_shader_edges_match_movement_boundaries() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var bounds := db.siege.march_field()
	var front := Battlefront.new(
		db, {"faction": "barons", "terrain": "ford", "weather": "rain", "objective": "hold"}, false
	)
	var ford := FrontArt.layout_for(front.terrain, bounds)
	var center := bounds.get_center().y
	var wet_edge := ford.w / BattleSpace.DEPTH
	assert_eq(front.speed(Vector2(ford.y, center + wet_edge - 1), bounds.size.y), 1.0)
	assert_eq(
		front.speed(Vector2(ford.y, center + wet_edge + 1), bounds.size.y),
		front.weather_rules.ford_speed
	)
	assert_eq(front.speed(Vector2(ford.y + ford.z + 1, center + 120), bounds.size.y), 1.0)
	front.terrain = "port"
	var coast := FrontArt.layout_for(front.terrain, bounds)
	assert_eq(
		front.speed(Vector2(coast.y + 20, coast.z / BattleSpace.DEPTH + 1), bounds.size.y),
		front.weather_rules.port_speed
	)
	assert_eq(
		front.speed(Vector2(coast.y + 20, coast.z / BattleSpace.DEPTH - 1), bounds.size.y), 1.0
	)


func test_artillery_warning_is_hostile_and_only_exists_during_flight() -> void:
	var shot := SiegeShot.new(
		SiegeShot.Target.WALL, 1, Vector2(100, 120), Vector2(200, 120), 15, 30, 20
	)
	assert_eq(SiegeFlightArt.cue_alpha(shot, 20, 0), 0.0)
	shot.lob = true
	assert_eq(SiegeFlightArt.cue_alpha(shot, 20, 1), 0.0)
	assert_eq(SiegeFlightArt.cue_alpha(shot, 14, 0), 0.0)
	assert_true(SiegeFlightArt.cue_alpha(shot, 40, 0) > SiegeFlightArt.cue_alpha(shot, 20, 0))
	assert_eq(SiegeFlightArt.cue_alpha(shot, 45, 0), 0.0)
	assert_eq(SiegeFlightArt.flight(shot, 45), BattleSpace.project(shot.point))
	assert_true(SiegeFlightArt.flight(shot, 30).y < BattleSpace.project(shot.point).y)


func test_catapult_arm_and_bombard_recoil_follow_the_firing_tick() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var catapult := SiegeMachine.new(5, db.siege.machines[&"catapult"], 0, Vector2.ZERO)
	assert_eq(SiegeEngineArt.arm_angle(catapult, 21), -0.50)
	catapult.state = SiegeMachine.State.WORK
	catapult.ready_at = 42
	assert_true(SiegeEngineArt.arm_angle(catapult, 41) < SiegeEngineArt.arm_angle(catapult, 32))
	catapult.shots = 1
	catapult.ready_at = 42 + catapult.profile.period
	assert_eq(SiegeEngineArt.arm_angle(catapult, 42), -2.19)
	assert_true(SiegeEngineArt.arm_angle(catapult, 48) > SiegeEngineArt.arm_angle(catapult, 42))
	assert_eq(SiegeEngineArt.recoil(catapult, 42), 1.0)
	assert_eq(SiegeEngineArt.recoil(catapult, 49), 0.0)


func test_tower_weapon_rests_loaded_and_rearms_after_a_real_release() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for kind: StringName in [&"catapult", &"ballista"]:
		var tower := SiegeTower.new(3, db.siege.towers[kind], 440)
		var period := tower.profile.period
		assert_eq(TowerWeaponArt.fire_age(tower, 0.0), float(period))
		assert_eq(TowerWeaponArt.restock(TowerWeaponArt.fire_age(tower, 0.0), period), 1.0)
		var fired := 62
		tower.ready_at = fired + period
		assert_eq(TowerWeaponArt.fire_age(tower, fired), 0.0)
		assert_near(TowerWeaponArt.fire_age(tower, fired + 0.75), 0.75, 0.001)
		assert_eq(TowerWeaponArt.restock(0, period), 0.0)
		assert_eq(TowerWeaponArt.restock(period * 0.48, period), 0.0)
		var feed := TowerWeaponArt.restock(period * 0.77, period)
		assert_true(0.0 < feed and feed < 1.0)
		assert_eq(
			TowerWeaponArt.restock(TowerWeaponArt.fire_age(tower, fired + period + 10), period), 1.0
		)
		assert_eq(TowerWeaponArt.lever_angle(0, period), TowerWeaponArt.RELEASE_ANGLE)
		assert_true(TowerWeaponArt.lever_angle(3, period) < TowerWeaponArt.RELEASE_ANGLE)
		assert_eq(TowerWeaponArt.lever_angle(period, period), TowerWeaponArt.REST_ANGLE)
	var lever := TowerWeaponArt.LEVER.get_image()
	assert_true(lever.get_used_rect().has_area())
	assert_eq(lever.get_pixel(0, 0).a, 0.0)
