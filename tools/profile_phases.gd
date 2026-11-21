extends SceneTree
## Per-phase cost of SimWorld.step() on a big battle (mirrors step(); keep in sync).
## Usage: godot --headless -s res://tools/profile_phases.gd -- --units=300


func _initialize() -> void:
	var per_side := 300
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--units="):
			per_side = arg.trim_prefix("--units=").to_int()
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var army := {
		&"pikeman": per_side * 3 / 10 / 4,
		&"swordsman": per_side * 3 / 10 / 4,
		&"arquebusier": per_side * 2 / 10 / 3,
		&"gendarme": per_side * 2 / 10,
	}
	var world := BattleSetup.open_field(db, 1, army, army)
	var names: PackedStringArray = [
		"squad_ai", "unit_ai", "impacts", "separate", "counters", "dead"
	]
	var totals: Array[int] = [0, 0, 0, 0, 0, 0]
	var query: Array[SimUnit] = []
	var pushes: Array[Vector2] = []
	var ticks := 0
	while world.get_winner() == SimWorld.NO_WINNER and ticks < SimWorld.TICK_RATE * 90:
		world.tick += 1
		world.events.clear()
		for unit in world.units:
			unit.prev_pos = unit.pos
		var t := Time.get_ticks_usec()
		for squad in world.squads:
			SquadAI.update(world, squad)
		totals[0] += Time.get_ticks_usec() - t
		t = Time.get_ticks_usec()
		for squad in world.squads:
			var marching := squad.marching_without_combat()
			for member in squad.members:
				UnitAI.update(world, member, squad, query, marching)
			if squad.fire_mode == SimSquad.FireMode.VOLLEY:
				UnitAI.fire_volley(world, squad)
		totals[1] += Time.get_ticks_usec() - t
		t = Time.get_ticks_usec()
		Combat.resolve_impacts(world, query)
		totals[2] += Time.get_ticks_usec() - t
		t = Time.get_ticks_usec()
		Movement.separate_bodies(world, pushes, query)
		totals[3] += Time.get_ticks_usec() - t
		t = Time.get_ticks_usec()
		Movement.update_motion_counters(world)
		totals[4] += Time.get_ticks_usec() - t
		t = Time.get_ticks_usec()
		world.call("_remove_dead")
		totals[5] += Time.get_ticks_usec() - t
		ticks += 1
	var line := "units %d, ticks %d:" % [per_side * 2, ticks]
	for i in names.size():
		line += "  %s %.2f ms" % [names[i], totals[i] / 1000.0 / ticks]
	print(line)
	quit()
