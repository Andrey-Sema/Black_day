extends SceneTree
## Per-frame cost of drawing the soldiers (SoldierArt) on a big open-field battle: the
## per-tick regroup (render on a new tick) and the per-frame glide (every frame).
## Usage: godot --headless -s res://tools/profile_frame.gd -- --units=600 [--no-native]
## --prepare: also run SoldierArt.prepare after each tick, as SimRunner.after_job does on the
## worker; its time is reported apart, since in the game it leaves the main thread.


func _initialize() -> void:
	var per_side := 600
	var prepare := false
	for arg in OS.get_cmdline_user_args():
		if arg == "--prepare":
			prepare = true
		elif arg == "--no-native":
			NativeBridge.enabled = false
		elif arg.begins_with("--units="):
			per_side = arg.trim_prefix("--units=").to_int()
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var shares := {&"pikeman": 30, &"swordsman": 30, &"arquebusier": 20, &"gendarme": 20}
	var army := {}
	for kind: StringName in shares:
		army[kind] = (
			per_side * DataConvert.to_int(shares[kind]) / 100 / db.get_unit(kind).squad_size
		)
	var world := BattleSetup.open_field(db, 1, army, army)
	var art := SoldierArt.new()
	root.add_child(art)
	var view := Rect2(-100000, -100000, 200000, 200000)
	var regroup := 0
	var worker := 0
	var glide := 0
	var frames := 0
	var ticks := 0
	for i in SimWorld.TICK_RATE * 20:
		world.step()
		if i < SimWorld.TICK_RATE * 5:
			continue
		ticks += 1
		var t := Time.get_ticks_usec()
		if prepare:
			art.prepare(world)
			worker += Time.get_ticks_usec() - t
			t = Time.get_ticks_usec()
		art.render(world, 0.0, view, 0.004)
		regroup += Time.get_ticks_usec() - t
		# Ten frames per tick (200 FPS): what a fast monitor draws between two ticks.
		for f in 10:
			t = Time.get_ticks_usec()
			art.glide(0.1 * float(f + 1), 0.004)
			glide += Time.get_ticks_usec() - t
			frames += 1
	print(
		(
			(
				"units %d (%d drawn): render on a new tick %.3f ms, glide %.3f ms per frame,"
				+ " prepared on the worker %.3f ms"
			)
			% [
				world.units.size(),
				art.drawn.size(),
				regroup / 1000.0 / ticks,
				glide / 1000.0 / frames,
				worker / 1000.0 / ticks
			]
		)
	)
	art.free()
	quit()
