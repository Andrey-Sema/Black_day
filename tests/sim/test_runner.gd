extends TestCase
## The threaded runner must produce exactly the same battle as a plain step() loop.


func test_threaded_runner_matches_plain_loop() -> void:
	var db := load_db()
	var army_a := {&"pikeman": 4, &"arquebusier": 3, &"gendarme": 2}
	var army_b := {&"swordsman": 4, &"archer": 3, &"scout_rider": 2}
	var plain := BattleSetup.open_field(db, 11, army_a, army_b)
	var threaded := BattleSetup.open_field(db, 11, army_a, army_b)
	var runner := SimRunner.new(threaded)
	var squad_id := plain.squads[0].id
	var plain_events := 0
	var runner_events := 0
	for frame in 200:
		if frame == 50:
			var point := Vector2(1500, 150)
			plain.queue_command(
				MoveCommand.create(plain.tick + 1, PackedInt32Array([squad_id]), point)
			)
			runner.queue_command(
				MoveCommand.create(plain.tick + 1, PackedInt32Array([squad_id]), point)
			)
		var ticks := frame % 3
		for i in ticks:
			plain.step()
			plain_events += plain.events.size()
		runner.start(ticks)
		runner_events += runner.collect().size()
	assert_eq(threaded.checksum(), plain.checksum(), "same battle")
	assert_eq(runner_events, plain_events, "same events")
	assert_false(runner.is_running(), "joined")


func test_paused_rts_orders_round_trip_and_start_on_first_resumed_tick() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var replay := Replay.new()
	replay.rng_seed = 19
	replay.setup = {
		"left": {"pikeman": 6, "arquebusier": 2},
		"right": {"militia": 4},
		"left_holds": true,
	}
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world)
	var ticker := FixedTicker.new(SimWorld.TICK_RATE)
	ticker.paused = true
	var pikes := PackedInt32Array()
	var shooters := PackedInt32Array()
	for squad in world.squads:
		if squad.def.id == &"pikeman":
			pikes.append(squad.id)
		elif squad.def.id == &"arquebusier":
			shooters.append(squad.id)
	var commands: Array[SimCommand] = [
		MoveCommand.create(1, pikes, Vector2(800, 320), FormationPlan.Arrangement.SQUARE),
		FormLineCommand.create(1, shooters, Vector2(570, 200), Vector2(570, 460), true),
		SetFireModeCommand.create(1, shooters, SimSquad.FireMode.VOLLEY),
		AttackMoveCommand.create(
			1, pikes, Vector2(1020, 320), FormationPlan.Arrangement.LINE, true
		),
	]
	for command in commands:
		assert_true(runner.queue_command(command))
		replay.record(command)
	runner.start(ticker.advance(2.0))
	runner.collect()
	assert_eq(world.tick, 0)
	assert_eq(world.get_squad(shooters[0]).fire_mode, SimSquad.FireMode.AT_WILL)
	var decoded := Replay.from_json(replay.to_json())
	assert_eq(decoded.commands.size(), commands.size())

	ticker.paused = false
	runner.start(ticker.advance(ticker.get_tick_duration()))
	runner.collect()
	assert_eq(world.tick, 1)
	assert_eq(world.get_squad(shooters[0]).fire_mode, SimSquad.FireMode.VOLLEY)
	assert_eq(world.get_squad(pikes[0]).order_queue[0].kind, SimSquad.Order.ATTACK_MOVE)
	for frame in 110:
		runner.start(3)
		runner.collect()

	var plain := BattleSetup.from_replay(db, decoded)
	for command in decoded.commands:
		assert_true(plain.queue_command(command))
	for tick in world.tick:
		plain.step()
	assert_eq(world.checksum(), plain.checksum())
	assert_empty(world.validate())


## A frame that finds the job still running schedules its ticks instead of waiting; the next
## free frame starts them all. Whatever the thread timing, every tick runs once, in order,
## and the battle is the one a plain loop gives.
func test_ticks_scheduled_during_a_running_job_run_later_in_order() -> void:
	var db := load_db()
	var army_a := {&"pikeman": 4, &"arquebusier": 3, &"gendarme": 2}
	var army_b := {&"swordsman": 4, &"archer": 3, &"scout_rider": 2}
	var plain := BattleSetup.open_field(db, 23, army_a, army_b)
	var threaded := BattleSetup.open_field(db, 23, army_a, army_b)
	var runner := SimRunner.new(threaded)
	var squad_id := plain.squads[0].id
	var scheduled := 0
	var ordered := false
	for frame in 240:
		# Loop frames are microseconds apart, so most find the job running (held frames).
		# Frame 60 stands for one where the job finished in time.
		var free := runner.is_ready() or frame == 60
		if free:
			runner.collect()
		if frame >= 60 and free and not ordered:
			# Orders are given on free frames, when the world is at a known tick.
			ordered = true
			var point := Vector2(1400, 200)
			var ids := PackedInt32Array([squad_id])
			var tick := threaded.tick + 1
			assert_true(plain.queue_command(MoveCommand.create(tick, ids, point)))
			assert_true(runner.queue_command(MoveCommand.create(tick, ids, point)))
		var ticks := frame % 3
		runner.schedule(ticks)
		scheduled += ticks
		# Half the frames skip the start, as a held frame's pre-draw does while a job runs.
		if frame % 2 == 0:
			runner.start_due()
	runner.collect()
	runner.start_due()
	runner.collect()
	for i in threaded.tick:
		plain.step()
	assert_true(ordered, "an order was given")
	assert_true(threaded.tick > 0 and threaded.tick <= scheduled, "ticks ran")
	assert_eq(runner.backlog(), 0, "backlog drained")
	assert_eq(threaded.checksum(), plain.checksum(), "same battle")
	assert_empty(threaded.validate())


## Ticks pile up to MAX_BACKLOG while a job overruns; the rest is dropped (the battle slows
## down instead of falling further behind). With no job, start_due() still hands over orders.
func test_backlog_is_capped_and_start_due_hands_over_orders() -> void:
	var db := load_db()
	var world := BattleSetup.open_field(db, 5, {&"arquebusier": 2}, {&"swordsman": 2})
	var runner := SimRunner.new(world, false)
	runner.schedule(SimRunner.MAX_BACKLOG - 1)
	runner.schedule(5)
	runner.schedule(-3)
	assert_eq(runner.backlog(), SimRunner.MAX_BACKLOG, "capped")
	runner.drop_backlog()
	assert_eq(runner.backlog(), 0)
	var squad := world.squads[0]
	var hold_fire := SetFireModeCommand.create(
		1, PackedInt32Array([squad.id]), SimSquad.FireMode.HOLD_FIRE
	)
	assert_true(runner.queue_command(hold_fire))
	runner.start_due()
	runner.collect()
	assert_eq(world.tick, 0, "no ticks scheduled, none ran")
	runner.schedule(1)
	runner.start_due()
	runner.collect()
	assert_eq(world.tick, 1)
	assert_eq(squad.fire_mode, SimSquad.FireMode.HOLD_FIRE, "the order reached the world")
