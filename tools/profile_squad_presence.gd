extends SceneTree


## Isolates the exact siege existence query; not a measurement of frame rate or full ticks.
func _initialize() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 19, db.siege.march_field())
	var dice := RandomNumberGenerator.new()
	dice.seed = 97
	for i in 150:
		var x := 60.0 + dice.randf() * 3800.0
		var y := 60.0 + dice.randf() * 1500.0
		world.spawn_squad(&"militia", i % 2, Vector2(x, y), Vector2.RIGHT)
	var positions := PackedVector2Array()
	for i in 25000:
		positions.append(Vector2(dice.randf() * 4096.0, dice.randf() * 1664.0))
	for variant: String in ["linear", "grid", "grid", "linear"]:
		var hits := 0
		var at := Time.get_ticks_usec()
		if variant == "linear":
			var opponents := world.opposing_squads(1)
			for p in positions:
				for squad in opponents:
					if (
						squad.team != 1
						and squad.is_alive()
						and not squad.routed
						and squad.wall_section < 0
						and squad.anchor.x >= 2200.0
						and p.distance_squared_to(squad.anchor) < 220.0 * 220.0
					):
						hits += 1
						break
		else:
			for p in positions:
				hits += int(world.squad_grid.has_unmounted_opponent(p, 220.0, 1, 2200.0))
		print(variant, " ", (Time.get_ticks_usec() - at) / 1000.0, " ms matches ", hits)
	quit()
