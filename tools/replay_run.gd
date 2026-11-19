extends SceneTree
## Re-runs a replay or bug report headless, checking invariants every tick.
## Usage: godot --headless -s res://tools/replay_run.gd -- --file=/path/report.json [--ticks=N]


func _initialize() -> void:
	var path := ""
	var max_ticks := SimWorld.TICK_RATE * 600
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--file="):
			path = arg.trim_prefix("--file=")
		elif arg.begins_with("--ticks="):
			max_ticks = arg.trim_prefix("--ticks=").to_int()
	var replay := BugReport.load_replay(path)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	if replay == null or not db.is_valid():
		printerr("cannot run replay (see errors above)")
		quit(2)
		return
	var world := BattleSetup.from_replay(db, replay)
	for cmd in replay.commands:
		world.queue_command(cmd)
	var first_problem := ""
	while world.get_winner() == SimWorld.NO_WINNER and world.tick < max_ticks:
		world.step()
		var problems := world.validate()
		if first_problem == "" and not problems.is_empty():
			first_problem = "tick %d: %s" % [world.tick, problems[0]]
	for message in world.drain_diagnostics():
		print("diagnostic: " + message)
	print("ticks %d | winner %d | checksum %d" % [world.tick, world.get_winner(), world.checksum()])
	print("first invariant problem: " + (first_problem if first_problem != "" else "none"))
	quit(1 if first_problem != "" else 0)
