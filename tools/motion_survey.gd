extends SceneTree
## Measures how smoothly soldiers move (see MotionProbe) in a few typical battles.
## Usage: godot --headless -s res://tools/motion_survey.gd -- [--seeds=3] [--full-rate]
## Lower is better everywhere. Compare before and after a change to movement or squad AI.


func _initialize() -> void:
	var seeds := 3
	for arg in OS.get_cmdline_user_args():
		if arg == "--full-rate":
			SimSchedule.full_rate(true)  # every decision on every tick (docs/tasks/SUBTICK_SCHEDULER.md)
		elif arg.begins_with("--seeds="):
			seeds = maxi(1, arg.trim_prefix("--seeds=").to_int())
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var totals: Dictionary[String, MotionProbe] = {}
	var sums := PackedStringArray()
	for seed_value in range(1, seeds + 1):
		for scenario: String in ["march", "field", "siege"]:
			var world := _world(db, scenario, seed_value)
			var probe: MotionProbe = totals.get(scenario, MotionProbe.new())
			totals[scenario] = probe
			var limit := SimWorld.TICK_RATE * (30 if scenario == "march" else 90)
			var lone := scenario == "march"  # one army: get_winner() names it at once
			while world.tick < limit and (lone or world.get_winner() == SimWorld.NO_WINNER):
				world.step()
				probe.observe(world)
			sums.append("%s/%d %d" % [scenario, seed_value, world.checksum()])
	for scenario: String in totals:
		print("%-6s %s" % [scenario, totals[scenario].summary()])
	print("checksums ", ", ".join(sums))
	quit()


static func _world(db: GameDB, scenario: String, seed_value: int) -> SimWorld:
	match scenario:
		"march":
			# Four squads march across an empty field, turn, and march back in a column.
			var world := SimWorld.new(db, seed_value, BattleSetup.FIELD)
			var ids := PackedInt32Array()
			for i in 4:
				var unit := [&"pikeman", &"swordsman", &"arquebusier", &"gendarme"][i] as StringName
				var squad := world.spawn_squad(
					unit, 0, Vector2(400.0, 140.0 + 110.0 * i), Vector2.RIGHT
				)
				ids.append(squad.id)
			world.queue_command(
				MoveCommand.create(1, ids, Vector2(2400.0, 320.0), FormationPlan.Arrangement.LINE)
			)
			world.queue_command(
				MoveCommand.create(
					SimWorld.TICK_RATE * 14,
					ids,
					Vector2(900.0, 200.0),
					FormationPlan.Arrangement.COLUMN
				)
			)
			return world
		"field":
			return BattleSetup.from_replay(db, BattleSetup.sandbox_replay(seed_value, false))
		_:
			return BattleSetup.from_replay(
				db, BattleSetup.commander_replay(seed_value, AssaultDirector.Difficulty.VETERAN, 0)
			)
