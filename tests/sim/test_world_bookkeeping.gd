extends TestCase
## Bookkeeping that every battle relies on but no scenario looks at directly: removing the
## dead and closing ranks, the corpse cap, the projectile pool, order queues, formation
## cohesion and aim lead.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_the_dead_leave_the_world_and_the_living_close_ranks() -> void:
	var world := SimWorld.new(db, 1, BattleSetup.FIELD)
	var line := world.spawn_squad(&"pikeman", 0, Vector2(600, 300), Vector2.RIGHT)
	var doomed := world.spawn_squad(&"archer", 1, Vector2(1200, 300), Vector2.LEFT)
	var size := line.members.size()
	assert_true(size >= 3, "a squad of several soldiers")
	var fallen := line.members[1]
	var survivors: Array[SimUnit] = line.members.duplicate()
	survivors.remove_at(1)
	Combat.apply_damage(world, fallen, fallen.hp, fallen.pos)
	for member in doomed.members:
		Combat.apply_damage(world, member, member.hp, member.pos)
	assert_eq(world.units.size(), size + doomed.initial_members, "removal waits for the tick end")
	world.call("_remove_dead")
	assert_eq(world.units.size(), size - 1)
	assert_eq(world.grid.size(), world.units.size(), "the grid forgets the dead")
	assert_eq(world.get_unit(fallen.id), null)
	assert_eq(line.members, survivors, "survivors keep their order")
	for index in line.members.size():
		assert_eq(line.members[index].slot_index, index, "slot %d closed up" % index)
	assert_true(line.formation_cache_valid(), "the formation is rebuilt for the new size")
	assert_eq(world.get_squad(doomed.id), null, "a wiped out squad is dropped")
	assert_false(doomed in world.squads)
	assert_eq(world.get_winner(), 0)
	assert_empty(world.validate())


func test_a_wiped_out_squad_loses_its_siege_task() -> void:
	var world := BattleSetup.from_replay(db, BattleSetup.sandbox_replay(7, true))
	var squad := world.squads[0]
	world.siege.tasks[squad.id] = SiegeTask.new(SiegeCommand.Action.REPAIR, 0)
	for member in squad.members:
		Combat.apply_damage(world, member, member.max_hp * 2, member.pos)
	world.call("_remove_dead")
	assert_false(world.siege.tasks.has(squad.id), "no task for a squad that is gone")
	assert_empty(world.validate())


func test_corpses_keep_only_the_newest() -> void:
	var world := SimWorld.new(db, 1, BattleSetup.FIELD)
	var def := db.get_unit(&"militia")
	for tick in SimWorld.MAX_CORPSES + 5:
		world.add_corpse(SimCorpse.new(Vector2(tick, 0), def, 0, tick))
	assert_eq(world.corpses.size(), SimWorld.MAX_CORPSES)
	assert_eq(world.corpses[0].tick, 5, "the oldest go first")
	assert_eq(world.corpses.back().tick, SimWorld.MAX_CORPSES + 4)


func test_projectile_pool_recycles_clean_shots() -> void:
	var world := SimWorld.new(db, 1, BattleSetup.FIELD)
	var squad := world.spawn_squad(&"archer", 0, Vector2(600, 300), Vector2.RIGHT)
	var pool := world.projectiles
	var early := pool.acquire()
	early.setup(1, squad.members[0], Vector2(900, 300), 10, 4)
	early.crit_aim = 30
	var late := pool.acquire()
	late.setup(2, squad.members[1], Vector2(950, 300), 10, 9)
	pool.expire(14)
	assert_eq(pool.active, [late] as Array[SimProjectile], "landed shots leave")
	assert_eq(pool.free_count(), 1)
	assert_eq(early.id, -1, "a recycled shot is reset")
	assert_eq(early.shooter_def, null)
	assert_eq(early.crit_aim, 0)
	assert_eq(early.arrive_tick, 0)
	var again := pool.acquire()
	assert_true(again == early, "the pool hands out the recycled object")
	assert_eq(pool.total_created, 2, "no new allocation")
	again.setup(3, squad.members[0], Vector2(700, 300), 20, 2)
	pool.retain(func(shot: SimProjectile) -> bool: return shot.id == 3)
	assert_eq(pool.active, [again] as Array[SimProjectile])
	assert_eq(pool.active.size() + pool.free_count(), pool.total_created, "nothing leaks")


func test_queued_orders_run_in_turn_and_plan_from_the_last_leg() -> void:
	var world := SimWorld.new(db, 1, BattleSetup.FIELD)
	var squad := world.spawn_squad(&"swordsman", 0, Vector2(600, 300), Vector2.RIGHT)
	assert_eq(squad.planning_position(true), squad.anchor, "no order: plan from the anchor")
	var first := SquadOrder.new(SimSquad.Order.MOVE, Vector2(700, 300), Vector2.RIGHT)
	var second := SquadOrder.new(SimSquad.Order.MOVE, Vector2(800, 200), Vector2.UP)
	var third := SquadOrder.new(SimSquad.Order.RETREAT, Vector2(500, 300), Vector2.LEFT)
	squad.issue(first, true)
	assert_eq(squad.order_point, first.point, "an idle squad starts a queued order at once")
	assert_eq(squad.planning_position(true), first.point)
	assert_eq(squad.planning_position(false), squad.anchor, "a fresh order plans from here")
	squad.issue(second, true)
	squad.issue(third, true)
	assert_eq(squad.order_queue.size(), 2)
	assert_eq(squad.planning_position(true), third.point, "queued legs chain from the last")
	squad.finish_order()
	squad.start_queued_order()
	assert_eq(squad.order_point, second.point, "the queue runs in order")
	assert_eq(squad.order_facing, Vector2.UP)
	squad.issue(SquadOrder.new(SimSquad.Order.MOVE, Vector2(650, 320), Vector2.RIGHT), false)
	assert_true(squad.order_queue.is_empty(), "a direct order drops the queue")
	assert_eq(squad.order_point, Vector2(650, 320))
	assert_true(squad.order_is_valid())


func test_cohesion_counts_only_soldiers_in_the_line() -> void:
	var world := SimWorld.new(db, 1, BattleSetup.FIELD)
	var squad := world.spawn_squad(&"pikeman", 0, Vector2(600, 300), Vector2.RIGHT)
	assert_near(squad.cohesion_error(), 0.0, 0.001, "everyone on his slot")
	var straggler := squad.members[0]
	straggler.pos += Vector2(-30.0, 0.0)
	assert_near(squad.cohesion_error(), 30.0 / squad.members.size(), 0.001)
	straggler.withdrawing = true
	assert_near(squad.cohesion_error(), 0.0, 0.001, "the wounded falling back do not count")
	squad.prev_anchor = squad.anchor - Vector2(2.0, 0.0)
	assert_eq(squad.anchor_velocity(SimWorld.TICK_RATE), Vector2(2.0 * SimWorld.TICK_RATE, 0))


func test_shooters_lead_a_moving_target() -> void:
	var world := SimWorld.new(db, 1, BattleSetup.FIELD)
	var target := world.spawn_squad(&"swordsman", 1, Vector2(1000, 300), Vector2.LEFT).members[0]
	var from := Vector2(600, target.pos.y)
	var speed := 400.0
	assert_eq(Combat.lead_point(from, target, speed), target.pos, "a standing target")
	target.velocity = Vector2(0.0, 60.0)
	var aim := Combat.lead_point(from, target, speed)
	assert_true(aim.y > target.pos.y, "aims ahead of a target crossing the line of fire")
	var flight := from.distance_to(aim) / speed
	var arrival := target.pos + target.velocity * flight
	assert_true(arrival.distance_to(aim) < 1.0, "the shot and the target meet (%s)" % aim)
