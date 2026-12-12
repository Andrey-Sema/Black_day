extends SceneTree
## Plays seeded AI sieges to the end and checks their invariants: the world validates every
## SiegeSweep.CHECK_EVERY ticks, the siege ends, the commander keeps to its budget and sends a
## second wave unless it won first. tests/sim/test_commander.gd plays the 24 seeds that meet
## every difficulty and oath set once; this sweep plays many more. Run it after a change to
## the siege AI or the director (AGENTS.md, rule 7).
## Usage: godot --headless --path . -s res://tools/siege_sweep.gd -- [--from=0] [--to=100]
## --full-rate: every decision on every tick (SimSchedule), to compare with the subticks.

## The world is validated this often (ticks).
const CHECK_EVERY: int = 100


func _initialize() -> void:
	var first := 0
	var end := 100
	for arg in OS.get_cmdline_user_args():
		if arg == "--full-rate":
			SimSchedule.full_rate(true)  # the reference: every decision on every tick
		elif arg.begins_with("--from="):
			first = maxi(0, arg.trim_prefix("--from=").to_int())
		elif arg.begins_with("--to="):
			end = arg.trim_prefix("--to=").to_int()
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var failed := 0
	for seed_value in range(first, end):
		var problems := play(db, seed_value)
		print("seed %3d %s" % [seed_value, "ok" if problems.is_empty() else "FAIL"])
		for problem: String in problems:
			print("    ", problem)
		failed += 1 if not problems.is_empty() else 0
	print("%d of %d sieges failed" % [failed, maxi(0, end - first)])
	quit(1 if failed > 0 else 0)


## Problems of the AI siege of [param seed_value] (none when it is sound). The seed also sets
## the difficulty (seed % 3) and the oaths (seed % 8): seeds 0..23 meet every pair once.
static func play(db: GameDB, seed_value: int) -> PackedStringArray:
	var problems := PackedStringArray()
	var replay := BattleSetup.commander_replay(seed_value, seed_value % 3, seed_value % 8)
	replay.setup["left"] = {"archer": 1, "pikeman": 1, "gendarme": 1}
	var world := BattleSetup.from_replay(db, replay)
	for i in world.siege.assault_end:
		world.step()
		if i % CHECK_EVERY == 0:
			for error: String in world.validate():
				problems.append("seed %d tick %d: %s" % [seed_value, i, error])
		if world.get_winner() != SimWorld.NO_WINNER:
			break
	if world.get_winner() == SimWorld.NO_WINNER:
		problems.append("seed %d stalled" % seed_value)
	if world.commander.spent > world.commander.budget:
		problems.append("seed %d overspent its budget" % seed_value)
	if world.commander.waves < 2 and world.get_winner() != 1:
		problems.append("seed %d lost after one wave" % seed_value)
	return problems
