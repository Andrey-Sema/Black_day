extends TestCase
## The castle ring's corner towers (CornerWatch): three archers' shots per corner at a ground
## archer's reach, silent once their corner is breached or captured.

var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func _world() -> SimWorld:
	var field := _db.siege.march_field()
	var world := SimWorld.new(_db, 37, field)
	world.siege = SiegeBattle.new(_db.siege, field)
	return world


func _foe(world: SimWorld, corner: int, out: Vector2, distance: float) -> SimSquad:
	var at := world.siege.fortress.ring.corners[corner] + out.normalized() * distance
	return world.spawn_squad(&"militia", 1, at, Vector2.RIGHT, 1)


func test_a_corner_fires_three_archer_shots_at_an_archers_reach() -> void:
	var world := _world()
	var siege := world.siege
	var archer := _db.get_unit(&"archer")
	var reach := archer.attack_range
	var far := _foe(world, 0, Vector2.RIGHT, reach + 60.0)
	siege.step(world)
	assert_true(siege.corners != null, "a ring castle gets its corner archers")
	assert_eq(world.projectiles.active.size(), 0, "out of a ground archer's reach")
	far.members[0].pos = siege.fortress.ring.corners[0] + Vector2(200.0, 40.0)
	world.grid.move(far.members[0])
	world.tick = SquadAI.RETARGET_PERIOD
	siege.step(world)
	assert_eq(world.projectiles.active.size(), 3, "three archers in the tower")
	var corner := siege.fortress.ring.corners[0]
	var windows: Dictionary[Vector2, bool] = {}
	for shot in world.projectiles.active:
		assert_eq(shot.shooter_def.id, &"archer")
		assert_eq(shot.team, 0)
		windows[shot.origin] = true
		# Out of a window on the face toward the target, high on the tower.
		assert_true(shot.origin.x > corner.x, "the face turned east, to the target")
		assert_true(shot.origin.distance_to(corner) < 50.0)
		assert_true(shot.origin_height > _db.siege.number("wall_height"))
	assert_eq(windows.size(), 3, "each archer at his own window")
	assert_eq(siege.corners.fired_at[0], world.tick)
	world.tick += archer.attack_interval_ticks - 1
	siege.step(world)
	assert_eq(world.projectiles.active.size(), 3, "an archer's cadence")


func test_a_breached_or_captured_corner_falls_silent() -> void:
	var world := _world()
	var siege := world.siege
	var wall := siege.fortress
	var corner := wall.ring.corners[1]
	assert_true(CornerWatch.manned(wall, corner))
	for piece in wall.ring.pieces:
		if wall.ring.rect(piece).grow(1.0).has_point(corner):
			piece.captured = true
	assert_false(CornerWatch.manned(wall, corner), "held by the enemy")
	assert_true(CornerWatch.stands(wall, corner), "still standing")
	for piece in wall.ring.pieces:
		if wall.ring.rect(piece).grow(1.0).has_point(corner):
			piece.hp = 0
	assert_false(CornerWatch.stands(wall, corner))
	_foe(world, 1, Vector2(-1, 0), 100.0)
	siege.step(world)
	var origins := 0
	for shot in world.projectiles.active:
		origins += int(shot.origin.distance_to(corner) < 50.0)
	assert_eq(origins, 0)


func test_the_player_assaulting_a_castle_gets_no_corner_archers() -> void:
	var world := _world()
	assert_true(CornerWatch.serves(world, world.siege))
	world.assault_player = StoryAssault.new()
	assert_false(CornerWatch.serves(world, world.siege))
	var plain := SimWorld.new(_db, 37, BattleSetup.FIELD)
	plain.siege = SiegeBattle.new(_db.siege, BattleSetup.FIELD)
	assert_false(CornerWatch.serves(plain, plain.siege), "a single wall has no corners")
