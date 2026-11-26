extends SceneTree
## Measures simulation cost per tick for a large battle.
## Usage: godot --headless -s res://tools/profile_sim.gd -- --units=300


func _initialize() -> void:
	var per_side := 300
	var defend := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--units="):
			per_side = arg.trim_prefix("--units=").to_int()
		elif arg == "--defend":
			defend = true  # left army holds like defenders, right army attacks
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	# squads: pikemen/swordsmen x4, arquebusiers x3, gendarmes x1
	var army := {
		&"pikeman": per_side * 3 / 10 / 4,
		&"swordsman": per_side * 3 / 10 / 4,
		&"arquebusier": per_side * 2 / 10 / 3,
		&"gendarme": per_side - 8 * (per_side * 3 / 10 / 4) - 3 * (per_side * 2 / 10 / 3),
	}
	var world := BattleSetup.open_field(db, 1, army, army)
	if defend:
		world.set_team_advance(0, 0.0)
	var worst := 0
	var total := 0
	var ticks := 0
	var costs := PackedInt32Array()
	while world.get_winner() == SimWorld.NO_WINNER and ticks < SimWorld.TICK_RATE * 120:
		var started := Time.get_ticks_usec()
		world.step()
		var cost := Time.get_ticks_usec() - started
		total += cost
		costs.append(cost)
		worst = maxi(worst, cost)
		ticks += 1
	costs.sort()
	print(
		(
			"units %d | ticks %d | avg %.2f ms | p95 %.2f ms | worst %.2f ms | checksum %d"
			% [
				per_side * 2,
				ticks,
				total / 1000.0 / ticks,
				costs[floori((ticks - 1) * 0.95)] / 1000.0,
				worst / 1000.0,
				world.checksum()
			]
		)
	)
	quit()
