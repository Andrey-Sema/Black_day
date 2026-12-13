extends TestCase


func _blocked_move(kind: StringName, enabled: bool) -> SimWorld:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 13, BattleSetup.FIELD)
	world.allied_walkaround = enabled
	var mover := world.spawn_squad(kind, 0, Vector2(460.0, 320.0), Vector2.RIGHT)
	mover.stance = SimSquad.Stance.HOLD_GROUND
	for x: int in [535, 565, 595]:
		var line := world.spawn_squad(&"pikeman", 0, Vector2(x, 320.0), Vector2.RIGHT)
		line.stance = SimSquad.Stance.HOLD_GROUND
	world.queue_command(MoveCommand.create(1, PackedInt32Array([mover.id]), Vector2(715.0, 320.0)))
	for tick in 450:
		world.step()
	return world


func test_a_hero_and_a_full_squad_both_walk_around_three_allied_ranks() -> void:
	for kind: StringName in [&"captain", &"swordsman"]:
		var old := _blocked_move(kind, false)
		var fixed := _blocked_move(kind, true)
		var mover := fixed.squads[0]
		if kind == &"swordsman":
			assert_true(old.squads[0].members[0].pos.x < 615.0, str(kind))
		else:
			# Since 0.26.0 a hero on a move order slips through the crowd (Movement.slips):
			# the three ranks no longer stop him even without the walkaround.
			assert_true(old.squads[0].members[0].pos.x > 660.0, str(kind))
		assert_eq(mover.anchor, Vector2(715.0, 320.0), str(kind))
		assert_eq(mover.order, SimSquad.Order.NONE, str(kind))
		for member in mover.members:
			assert_true(member.pos.x > 660.0, str(kind))
		for i in range(1, 4):
			# Blocking allies stay put; no forcing them out of their ordered positions.
			assert_eq(fixed.squads[i].anchor, old.squads[i].anchor)
		assert_empty(fixed.validate())


func test_new_battles_record_the_walkaround_and_old_replays_do_not_enable_it() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var replay := BattleSetup.sandbox_replay(13, true)
	var first := BattleSetup.from_replay(db, replay)
	var mirror := BattleSetup.from_replay(db, Replay.from_json(replay.to_json()))
	assert_true(first.allied_walkaround and mirror.allied_walkaround)
	assert_eq(first.checksum(), mirror.checksum())
	replay.setup.erase("allied_walkaround_v1")
	assert_false(BattleSetup.from_replay(db, replay).allied_walkaround)


func test_a_closed_wall_keeps_ownership_of_crossing_routes() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 29, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, world.bounds)
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	var position := wall.face(gate, 0, 55.0)
	var mover := world.spawn_squad(&"captain", 0, position, Vector2.RIGHT)
	var goal := wall.face(gate, 1, 90.0)
	var geometric := world.siege.anchor_goal(mover, goal)
	assert_eq(AlliedWalkaround.waypoint(world, mover, goal, geometric), geometric)
	assert_false(mover.ally_exit.is_finite())


func test_the_walkaround_keeps_the_whole_move_on_the_friendly_side_of_the_wall() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 33, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, world.bounds)
	var wall := world.siege.fortress
	var x := wall.x - wall.half_width - 94.0
	var mover := world.spawn_squad(&"captain", 0, Vector2(x, 150.0), Vector2.DOWN)
	mover.stance = SimSquad.Stance.HOLD_GROUND
	for y: int in [245, 276, 307]:
		var guard := world.spawn_squad(&"swordsman", 0, Vector2(x, y), Vector2.DOWN)
		guard.stance = SimSquad.Stance.HOLD_GROUND
	var enemy := world.spawn_squad(&"militia", 1, Vector2(2400.0, 500.0), Vector2.LEFT)
	enemy.stance = SimSquad.Stance.HOLD_GROUND
	var goal := Vector2(x, 460.0)
	world.queue_command(MoveCommand.create(1, PackedInt32Array([mover.id]), goal))
	var crossed := false
	var used_interior := false
	for tick in 510:
		world.step()
		var member := mover.members[0]
		crossed = crossed or member.pos.x >= wall.x - wall.half_width
		used_interior = used_interior or member.pos.x < x - 50.0
	assert_false(crossed)
	assert_true(used_interior, "the wall-side detour is rejected")
	assert_true(mover.members[0].pos.distance_to(goal) < 10.0)
