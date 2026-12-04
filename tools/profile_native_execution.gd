extends SceneTree
## godot --headless -s tools/profile_native_execution.gd -- --mode=simd --units=1200
## Use a Release Godot build and repeat runs on one device. Times include the entire world step.


func _initialize() -> void:
	var per_side := 600
	var ticks := 650
	var mode := "reference"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mode="):
			mode = arg.trim_prefix("--mode=")
		elif arg.begins_with("--units="):
			per_side = maxi(20, arg.trim_prefix("--units=").to_int() / 2)
		elif arg.begins_with("--ticks="):
			ticks = maxi(50, arg.trim_prefix("--ticks=").to_int())
	if mode not in ["reference", "native", "simd", "workers", "auto"]:
		printerr("Unknown profile mode: ", mode)
		quit(2)
		return
	TargetMirror.enabled = mode in ["native", "simd"]
	TargetMirror.simd = mode == "simd"
	NativeBridge.separation_execution = 1 if mode == "workers" else (2 if mode == "auto" else 0)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var army: Dictionary[StringName, int] = {}
	for kind: StringName in [&"pikeman", &"swordsman", &"arquebusier", &"gendarme"]:
		army[kind] = maxi(1, per_side / (4 * db.get_unit(kind).squad_size))
	var world := BattleSetup.open_field(db, 71, army, army)
	var units := world.units.size()
	if world.native == null or (TargetMirror.enabled and world.grid.target_mirror == null):
		printerr("Expected classes not loaded")
		quit(1)
		return
	var durations := PackedInt64Array()
	for i in ticks + 60:
		var start := Time.get_ticks_usec()
		world.step()
		if i >= 60:
			durations.append(Time.get_ticks_usec() - start)
	durations.sort()
	var mirror := world.grid.target_mirror
	var queries := mirror.calls if mirror != null else 0
	print(
		(
			"%s units=%d ticks=%d p50/p95/p99=%.3f/%.3f/%.3f ms native_queries=%d checksum=%d"
			% [
				mode,
				units,
				ticks,
				durations[int(ticks * 0.50)] / 1000.0,
				durations[int(ticks * 0.95)] / 1000.0,
				durations[int(ticks * 0.99)] / 1000.0,
				queries,
				world.checksum()
			]
		)
	)
	quit()
