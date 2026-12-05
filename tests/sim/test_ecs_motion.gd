extends TestCase


func _world(use_ecs: bool, with_native: bool) -> SimWorld:
	var previous := MotionColumns.enabled
	var old_native := NativeBridge.enabled
	MotionColumns.enabled = use_ecs
	NativeBridge.enabled = with_native
	var world := SimWorld.new(GameDB.load_default(SimWorld.TICK_RATE), 71, BattleSetup.FIELD)
	MotionColumns.enabled = previous
	NativeBridge.enabled = old_native
	return world


func test_motion_rows_are_reused_without_leaking_state() -> void:
	var world := _world(true, false)
	var squad := world.spawn_squad(&"militia", 0, Vector2(450, 500), Vector2.RIGHT, 3)
	var unit := squad.members[0]
	var old_row := unit.motion_row
	assert_true(old_row >= 0)
	assert_eq(world.motion.size(), 3)
	assert_eq(world.motion.capacity(), 3)
	unit.velocity = Vector2(6, -1)
	unit.run_ticks = 8
	unit.still_ticks = 6
	assert_eq(world.motion.velocity[old_row], unit.velocity)
	assert_eq(world.motion.run[old_row], unit.run_ticks)
	assert_eq(world.motion.still[old_row], unit.still_ticks)
	unit.state = SimUnit.State.FLED
	world.step()
	assert_eq(unit.motion_row, -1)
	assert_eq(world.motion.size(), 2)
	var last_velocity := unit.velocity
	var last_run := unit.run_ticks
	var last_still := unit.still_ticks
	var next := world.spawn_squad(&"militia", 0, Vector2(550, 500), Vector2.RIGHT, 1).members[0]
	assert_true(next.id != unit.id, "a storage row is not a game entity id")
	assert_eq(next.motion_row, old_row)
	assert_eq(world.motion.capacity(), 3)
	assert_eq(next.velocity, Vector2.ZERO)
	assert_eq(next.run_ticks, 0)
	assert_eq(next.still_ticks, 0)
	next.velocity = Vector2(80, -40)
	next.run_ticks = 10
	next.still_ticks = 120
	assert_eq(unit.velocity, last_velocity, "released object cannot alias a reused row")
	assert_eq(unit.run_ticks, last_run)
	assert_eq(unit.still_ticks, last_still)


func test_worlds_keep_separate_motion_columns_and_opt_in() -> void:
	var ecs_a := _world(true, false)
	var ecs_b := _world(true, false)
	var reference := _world(false, false)
	var a := ecs_a.spawn_squad(&"militia", 0, Vector2(500, 500), Vector2.RIGHT, 1).members[0]
	var b := ecs_b.spawn_squad(&"militia", 0, Vector2(500, 500), Vector2.RIGHT, 1).members[0]
	var c := reference.spawn_squad(&"militia", 0, Vector2(500, 500), Vector2.RIGHT, 1).members[0]
	assert_eq(a.id, b.id)
	assert_eq(a.motion_row, b.motion_row)
	assert_true(reference.motion == null)
	assert_eq(c.motion_row, -1)
	a.velocity = Vector2(90, 20)
	a.run_ticks = 8
	a.still_ticks = 20
	assert_eq(b.velocity, Vector2.ZERO)
	assert_eq(b.run_ticks, 0)
	assert_eq(b.still_ticks, 0)
	assert_eq(c.velocity, Vector2.ZERO)


func test_script_combat_matches_every_tick_and_motion_value() -> void:
	_compare_worlds(_world(true, false), _world(false, false))


func test_native_combat_matches_every_tick_and_motion_value() -> void:
	if NativeBridge.enabled and NativeBridge.available():
		_compare_worlds(_world(true, true), _world(false, true))


func test_commander_replay_matches_across_siege_ticks() -> void:
	var old := MotionColumns.enabled
	MotionColumns.enabled = false
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var replay := BattleSetup.commander_replay(23, AssaultDirector.Difficulty.VETERAN, 0)
	var reference := BattleSetup.from_replay(db, replay)
	MotionColumns.enabled = true
	var ecs := BattleSetup.from_replay(db, replay)
	MotionColumns.enabled = old
	_compare_ticks(ecs, reference, 260)


func _compare_worlds(ecs: SimWorld, reference: SimWorld) -> void:
	for world: SimWorld in [ecs, reference]:
		for i in 3:
			world.spawn_squad(&"swordsman", 0, Vector2(1320, 180 + i * 80), Vector2.RIGHT)
			world.spawn_squad(&"gendarme", 0, Vector2(1260, 230 + i * 80), Vector2.RIGHT)
			world.spawn_squad(&"pikeman", 1, Vector2(1620, 180 + i * 80), Vector2.LEFT)
			world.spawn_squad(&"archer", 1, Vector2(1680, 230 + i * 80), Vector2.LEFT)
		world.set_team_advance(0, 1.0)
		world.set_team_advance(1, -1.0)
	var started := ecs.units.size()
	_compare_ticks(ecs, reference, 180)
	assert_true(ecs.units.size() < started, "fixture exercised cleanup")


func _compare_ticks(ecs: SimWorld, reference: SimWorld, ticks: int) -> void:
	for step in ticks:
		ecs.step()
		reference.step()
		if ecs.checksum() != reference.checksum():
			fail("worlds diverged at tick %d" % ecs.tick)
			return
		assert_eq(ecs.motion.size(), ecs.units.size())
		for i in ecs.units.size():
			var a := ecs.units[i]
			var b := reference.units[i]
			if (
				a.pos != b.pos
				or a.prev_pos != b.prev_pos
				or a.velocity != b.velocity
				or a.still_ticks != b.still_ticks
				or a.run_ticks != b.run_ticks
			):
				fail("motion diverged at tick %d for entity %d" % [ecs.tick, a.id])
				return
