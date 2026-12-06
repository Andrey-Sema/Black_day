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
	var first_problem := inspect(world, replay, max_ticks)
	for message in world.drain_diagnostics():
		print("diagnostic: " + message)
	print("ticks %d | winner %d | checksum %d" % [world.tick, world.get_winner(), world.checksum()])
	print("first invariant problem: " + (first_problem if first_problem != "" else "none"))
	quit(1 if first_problem != "" else 0)


## Uses the same launch time and submission order as live playback and checkpoints. Commands
## targeting late spawns cannot be accepted on tick zero. Older fixtures without queue
## metadata keep the original behaviour.
static func inspect(world: SimWorld, replay: Replay, max_ticks: int) -> String:
	var orders := BattleWitness.taken_orders(replay)
	for cmd in replay.commands:
		if cmd.queued_at < 0:
			world.queue_command(cmd)
	var next := 0
	var first_problem := ""
	while true:
		next = BattleWitness.feed(world, orders, next)
		if world.tick >= max_ticks or world.get_winner() != SimWorld.NO_WINNER:
			break
		world.step()
		var problems := world.validate()
		if first_problem == "" and not problems.is_empty():
			first_problem = "tick %d: %s" % [world.tick, problems[0]]
	return first_problem
