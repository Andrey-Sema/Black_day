extends SceneTree
## A/B of the soldiers' regroup on Raven Keep day 1 (tools/bench/saves/raven_keep_day1.json):
## NativeSprites.regroup, then select per atlas (two calls, the version 5 path: "old") against
## NativeSprites.regroup_select (one call: "one"), with the camera still or scrolling, the save's
## army (normal) or more squads (heavy). --pair=old/old is the A/A control: the same path on
## both sides, so what it shows is the measurement's own spread.
##
## Paired, as tools/profile_sprite_prefetch.gd on PR #284: every frame draws the same world
## twice, with both paths in random order, so the machine's drift falls on both alike; both
## paths' frames are compared (soldiers, order, poses, columns, buffers). Frames are paced at
## 120 fps; the simulation runs in SimRunner on the pool at 20 ticks a second and packs both
## paths' columns after each job (SimRunner.after_job), as BattleSandbox does.
## Debug build, CPU time only: these are not FPS.
##   godot --headless --path . -s res://tools/profile_sprite_regroup.gd -- \
##     [--frames=3600] [--case=scroll/normal] [--pair=old/one] [--reference]
## Each side reports the path it really ran (one call, two calls, GDScript) and the library's
## version. A side that did not run what was asked (a version 5 library has no one call; a
## rejected kernel falls back to GDScript) prints SOLDIER_REGROUP_FALLBACK and the run exits
## with 2, so a fallback is never reported as the one-call path. --reference also draws a
## GDScript SoldierArt each frame (untimed) and compares both sides with it.

const SAVE := "res://tools/bench/saves/raven_keep_day1.json"
const SKIP: int = 1200
const FPS: int = 120
const DELTA: float = 1.0 / FPS
const VIEW := Vector2(1920.0, 1080.0)
## Where the camera looks (projected px): the field between the camp and the walls.
const CENTER := Vector2(1200.0, 480.0)
const SWEEP: float = 1500.0
const HEAVY: int = 700
const ARMS: Array[StringName] = [&"swordsman", &"pikeman", &"arquebusier", &"gendarme"]

var _frames: int = 3600
var _only: String = ""
var _pair: PackedStringArray = ["old", "one"]
var _reference: bool = false
var _library: int = -1  ## NativeSprites.version() of the loaded library
var _fell_back: bool = false


## Times the kernel part of a regroup (from the call into C++ to the batches filled).
class Timed:
	extends SoldierArtNative
	var spent := PackedInt64Array()
	var measuring: bool = false
	var one_calls: int = 0  ## regroups through regroup_select (measured frames)
	var two_calls: int = 0  ## regroups through regroup, then select per atlas

	func _regroup_select(
		art: SoldierArt, world: SimWorld, cull: Rect2, advance: bool, fresh: bool
	) -> bool:
		var t := Time.get_ticks_usec()
		var done := super._regroup_select(art, world, cull, advance, fresh)
		if measuring:
			spent.append(Time.get_ticks_usec() - t)
			one_calls += 1
		return done

	func _regroup_then_select(
		art: SoldierArt, world: SimWorld, cull: Rect2, advance: bool, fresh: bool
	) -> bool:
		var t := Time.get_ticks_usec()
		var done := super._regroup_then_select(art, world, cull, advance, fresh)
		if measuring:
			spent.append(Time.get_ticks_usec() - t)
			two_calls += 1
		return done


## Frames in which two arts differ, by what differs.
class Differences:
	const SOLDIERS := 1  ## which soldiers, in which atlas, in what order
	const COLUMNS := 2  ## the positions they glide between
	const POSES := 4  ## animation frames (pose, step, team)
	const FACINGS := 8
	const BUFFER := 16  ## the multimesh buffer handed to RenderingServer
	const FEET := 32  ## where each soldier was drawn
	var frames: int = 0
	var by_kind: Dictionary[String, int] = {
		"soldiers": 0, "columns": 0, "poses": 0, "facings": 0, "buffer": 0, "feet": 0
	}

	func add(found: int) -> void:
		frames += int(found != 0)
		var bit := 1
		for kind: String in by_kind:
			by_kind[kind] += int(found & bit != 0)
			bit <<= 1

	func summary() -> Dictionary:
		var result: Dictionary = by_kind.duplicate()
		result["frames"] = frames
		return result


## One path's measurements in a run.
class Times:
	var render := PackedInt64Array()  ## main thread, every frame that rendered
	var camera_only := PackedInt64Array()  ## main thread, camera-only regroup frames
	var new_tick := PackedInt64Array()  ## main thread, frames with a new tick
	var held := PackedInt64Array()  ## main thread, glide-only frames (simulation late)


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--frames="):
			_frames = maxi(240, arg.trim_prefix("--frames=").to_int())
		elif arg.begins_with("--case="):
			_only = arg.trim_prefix("--case=")
		elif arg.begins_with("--pair="):
			_pair = arg.trim_prefix("--pair=").split("/")
		elif arg == "--reference":
			_reference = true
	_main.call_deferred()


func _main() -> void:
	if _pair.size() != 2 or not (_pair[0] in ["old", "one"] and _pair[1] in ["old", "one"]):
		printerr("--pair=old/one, one/old, old/old or one/one")
		quit(1)
		return
	for camera: String in ["still", "scroll"]:
		for load: String in ["normal", "heavy"]:
			if not _only.is_empty() and _only != "%s/%s" % [camera, load]:
				continue
			var result := _run(camera, load)
			if result.is_empty():
				quit(1)
				return
			print("SOLDIER_REGROUP " + JSON.stringify(result))
	quit(2 if _fell_back else 0)


func _world(load: String) -> SimWorld:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryCodec.decode(FileAccess.get_file_as_string(SAVE), db)
	if profile == null or not CampaignBattle.begin(profile.battle, false):
		printerr("cannot open ", SAVE)
		return null
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(profile.battle, db))
	for i in SKIP:
		world.step()
	if load == "heavy":
		# More squads beside the ones still standing, both sides, until about HEAVY soldiers.
		var anchors: Array[Vector2] = []
		for squad in world.squads:
			if not squad.members.is_empty():
				anchors.append(squad.members[0].pos)
		var i := 0
		while world.units.size() < HEAVY and i < 400:
			var anchor := anchors[i % anchors.size()]
			var side := i % 2
			var point := world.clamp_to_field(
				anchor + Vector2(float((i * 37) % 300) - 150.0, float((i * 53) % 260) - 130.0)
			)
			var facing := Vector2.RIGHT if side == 0 else Vector2.LEFT
			world.spawn_squad(ARMS[i % ARMS.size()], side, point, facing)
			i += 1
	return world


## [param path] "one" asks for the one call; a library without it (version 5) runs two
## calls, which the summary reports as a fallback.
func _art(path: String) -> SoldierArt:
	var art := SoldierArt.new()
	root.add_child(art)
	if not art.is_native():
		printerr(
			"SOLDIER_REGROUP_FALLBACK no usable NativeSprites library: ",
			"both sides would be the GDScript path, nothing to compare"
		)
		return null
	_library = art._native._sprites.call(&"version")
	var timed := Timed.new()
	timed._sprites = art._native._sprites
	timed.fused = path == "one" and art._native.fused
	art._native = timed
	return art


## The GDScript reference (no library), for --reference.
func _gdscript_art() -> SoldierArt:
	var art := SoldierArt.new()
	root.add_child(art)
	art._native = null
	return art


static func _both_prepare(world: SimWorld, arts: Array[SoldierArt]) -> void:
	for art in arts:
		art.prepare(world)


func _run(camera: String, load: String) -> Dictionary:
	var world := _world(load)
	if world == null:
		return {}
	var arts: Array[SoldierArt] = [_art(_pair[0]), _art(_pair[1])]
	if arts[0] == null or arts[1] == null:
		return {}
	## Kept here: a side whose kernel is rejected drops its _native (GDScript from then on).
	var timed: Array[Timed] = [arts[0]._native as Timed, arts[1]._native as Timed]
	var reference: SoldierArt = _gdscript_art() if _reference else null
	var differ := Differences.new()
	var differ_reference := Differences.new()
	var sides: Array[Times] = [Times.new(), Times.new()]
	var runner := SimRunner.new(world)
	runner.after_job = _both_prepare.bind(arts)
	var clock := 0.0
	var scheduled := 0  ## ticks handed to the runner
	var shown_tick := 0  ## the world's tick at the last collect, from SKIP
	var compared := 0
	## Same frame, both paths: first - second (what the second saved), by kind of frame.
	var paired := PackedInt64Array()
	var paired_tick := PackedInt64Array()
	var paired_all := PackedInt64Array()
	var coin := RandomNumberGenerator.new()
	coin.seed = 1
	var warm := FPS
	for frame in warm + _frames:
		var begun := Time.get_ticks_usec()
		var measured := frame >= warm
		for side in timed:
			side.measuring = measured
		clock += DELTA
		var due := floori(clock * SimWorld.TICK_RATE) - scheduled
		var x := 0.0
		if camera == "scroll":
			x = pingpong(frame * BattleCamera.PAN_SPEED * DELTA, SWEEP * 2.0) - SWEEP
		var shown := Rect2(CENTER + Vector2(x, 0.0) - VIEW * 0.5, VIEW)
		# Random, not alternating: ticks come every 6 frames, and a fixed parity would let the
		# same path always draw a new tick first.
		var order := PackedInt32Array([0, 1] if coin.randi() % 2 == 0 else [1, 0])
		if not runner.is_ready():
			# BattleSession._hold_frame: the background tick is late, the soldiers glide.
			var held_alpha := clampf(clock * SimWorld.TICK_RATE - float(shown_tick) - 1.0, 0, 1)
			for i in order:
				var t := Time.get_ticks_usec()
				arts[i].glide(held_alpha, DELTA)
				if measured:
					sides[i].held.append(Time.get_ticks_usec() - t)
			if reference != null:
				reference.glide(held_alpha, DELTA)
		else:
			var events := runner.collect()
			var ticked := world.tick - SKIP != shown_tick
			shown_tick = world.tick - SKIP
			# Drawn one tick behind, between the last two ticks, as BattleSession does.
			var alpha := clampf(clock * SimWorld.TICK_RATE - float(shown_tick) - 1.0, 0.0, 1.0)
			var spent: Array[int] = [0, 0]
			var camera_only: Array[bool] = [false, false]
			for i in order:
				var art := arts[i]
				art.events(events, world.tick)
				var cull := art._grouped_cull
				var same_tick := art._grouped_world == world and art._grouped_tick == world.tick
				var t := Time.get_ticks_usec()
				art.render(world, alpha, shown, DELTA)
				spent[i] = Time.get_ticks_usec() - t
				camera_only[i] = same_tick and art._grouped_cull != cull
			if reference != null:
				reference.events(events, world.tick)
				reference.render(world, alpha, shown, DELTA)
			if measured:
				for i in 2:
					sides[i].render.append(spent[i])
					if camera_only[i]:
						sides[i].camera_only.append(spent[i])
					elif ticked:
						sides[i].new_tick.append(spent[i])
				paired_all.append(spent[0] - spent[1])
				if camera_only[0] and camera_only[1]:
					paired.append(spent[0] - spent[1])
				elif ticked:
					paired_tick.append(spent[0] - spent[1])
			runner.schedule(maxi(due, 0))
			scheduled += maxi(due, 0)
			runner.start_due()
		if measured:
			compared += 1
			differ.add(_differences(arts[1], arts[0]))
			if reference != null:
				differ_reference.add(
					_differences(arts[0], reference) | _differences(arts[1], reference)
				)
		# The rest of the frame: other work and presenting, on the main thread.
		var until := begun + int(1000000.0 * DELTA)
		while Time.get_ticks_usec() < until:
			OS.delay_usec(mini(500, maxi(0, until - Time.get_ticks_usec())))
	runner.collect()
	var result := _summary(camera, load, world.units.size(), sides, arts)
	result["saved_camera_only"] = _stats(paired)
	result["saved_new_tick"] = _stats(paired_tick)
	result["saved_all"] = _stats(paired_all)
	result["compared"] = compared
	result["mismatched"] = differ.frames
	result["differ"] = differ.summary()
	if reference != null:
		result["differ_from_gdscript"] = differ_reference.summary()
	result["library_version"] = _library
	var fell_back := false
	for i in 2:
		var ran := _ran(arts[i], timed[i])
		result["side%d" % i]["ran"] = ran
		result["side%d" % i]["one_calls"] = timed[i].one_calls
		result["side%d" % i]["two_calls"] = timed[i].two_calls
		if ran != _pair[i]:
			fell_back = true
			printerr(
				(
					"SOLDIER_REGROUP_FALLBACK %s/%s side %d asked for '%s' but ran '%s' (library %d)"
					% [camera, load, i, _pair[i], ran, _library]
				)
			)
	result["fallback"] = fell_back
	_fell_back = _fell_back or fell_back
	for art in arts:
		art.free()
	if reference != null:
		reference.free()
	return result


## The path a side really ran in the measured frames: "one", "old", "gdscript" or "mixed".
static func _ran(art: SoldierArt, side: Timed) -> String:
	if not art.is_native():
		return "gdscript"
	if side.one_calls > 0 and side.two_calls == 0:
		return "one"
	if side.two_calls > 0 and side.one_calls == 0:
		return "old"
	return "mixed"


func _seconds() -> float:
	return float(_frames) / FPS


## What differs between two arts' frames, as bits of Differences.
static func _differences(art: SoldierArt, reference: SoldierArt) -> int:
	var found := 0
	if art.drawn != reference.drawn:
		found |= Differences.FEET
	for kind: StringName in reference._batches:
		var expected: SoldierArt.Batch = reference._batches[kind]
		var batch: SoldierArt.Batch = art._batches.get(kind)
		if batch == null:
			if expected.count != 0:
				found |= Differences.SOLDIERS
			continue
		if batch.count != expected.count or batch.ids != expected.ids:
			found |= Differences.SOLDIERS
		if batch.units != expected.units:
			found |= Differences.SOLDIERS
		if batch.starts != expected.starts or batch.ends != expected.ends:
			found |= Differences.COLUMNS
		if batch.frames != expected.frames:
			found |= Differences.POSES
		if batch.facings != expected.facings:
			found |= Differences.FACINGS
		var used := expected.count * SoldierArt.STRIDE
		if batch.buffer.slice(0, used) != expected.buffer.slice(0, used):
			found |= Differences.BUFFER
	return found


static func _stats(data: PackedInt64Array) -> Dictionary:
	if data.is_empty():
		return {"n": 0}
	var ordered := data.duplicate()
	ordered.sort()
	var n := ordered.size()
	var sum: int = 0
	for value in ordered:
		sum += value
	return {
		"n": n,
		"mean_us": snappedf(float(sum) / n, 0.1),
		"p50_us": ordered[ceili(n * 0.50) - 1],
		"p95_us": ordered[ceili(n * 0.95) - 1],
		"sum_us": sum,
	}


func _summary(
	camera: String, load: String, units: int, sides: Array[Times], arts: Array[SoldierArt]
) -> Dictionary:
	var result := {
		"camera": camera,
		"load": load,
		"pair": "/".join(_pair),
		"units": units,
		"batches": arts[0]._batch_list.size(),
		"pool_threads": ProjectSettings.get_setting("threading/worker_pool/max_threads", -1),
		"cores": OS.get_processor_count(),
		"frames": _frames,
	}
	for i in 2:
		var side := sides[i]
		var render := _stats(side.render)
		var main_sum: int = render.get("sum_us", 0)
		var kernel := (arts[i]._native as Timed).spent
		result["side%d" % i] = {
			"path": _pair[i],
			"render": render,
			"camera_only": _stats(side.camera_only),
			"new_tick": _stats(side.new_tick),
			"held": _stats(side.held),
			"regroup_call": _stats(kernel),
			"main_ms_per_s": snappedf(main_sum / 1000.0 / _seconds(), 0.001),
		}
	return result
