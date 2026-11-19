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
