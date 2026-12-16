extends SceneTree
## A/B of the soldiers' regroup on Raven Keep day 1 (tools/bench/saves/raven_keep_day1.json):
## NativeSprites.regroup, then select per atlas (two calls, the version 5 path: "old") against
## NativeSprites.regroup_select (one call: "one"), with the camera still or scrolling, the save's
## army (normal) or more squads (heavy). --pair=old/old is the A/A control: the same path on
## both sides, so what it shows is the measurement's own spread.
## "ahead" is an experiment: see class Ahead (stage_select on the simulation worker).
##
## Paired, as tools/profile_sprite_prefetch.gd on PR #284: every frame draws the same world
## twice, with both paths in random order, so the machine's drift falls on both alike; both
## paths' frames are compared (soldiers, order, poses, columns, buffers). Frames are paced at
## 120 fps; the simulation runs in SimRunner on the pool at 20 ticks a second and packs both
## paths' columns after each job (SimRunner.after_job), as BattleSandbox does.
## Debug build, CPU time only: these are not FPS.
##   godot --headless --path . -s res://tools/profile_sprite_regroup.gd -- \
##     [--frames=3600] [--case=scroll/normal] [--pair=old/one]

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


## Times the kernel part of a regroup (from the call into C++ to the batches filled).
class Timed:
	extends SoldierArtNative
	var spent := PackedInt64Array()
	var measuring: bool = false

	func _regroup_select(
		art: SoldierArt, world: SimWorld, cull: Rect2, advance: bool, fresh: bool
	) -> bool:
		var t := Time.get_ticks_usec()
		var done := super._regroup_select(art, world, cull, advance, fresh)
		if measuring:
			spent.append(Time.get_ticks_usec() - t)
		return done

	func _regroup_then_select(
		art: SoldierArt, world: SimWorld, cull: Rect2, advance: bool, fresh: bool
	) -> bool:
		var t := Time.get_ticks_usec()
		var done := super._regroup_then_select(art, world, cull, advance, fresh)
		if measuring:
			spent.append(Time.get_ticks_usec() - t)
		return done


## "ahead": the one-call packet of a new tick staged on the simulation worker (prepare, in
## SimRunner.after_job), for the camera cell of the last render, the tick's poses and the
## flashes and strikes as they will be without new events. The main thread adopts it only
## when everything it was made for still holds; otherwise it regroups itself (stale). The
## job's events are replayed on copies of the timers (SimRunner's own list, read after the
## job's last tick, as main's collect() will return it).
class Ahead:
	extends Timed
	var staged_us := PackedInt64Array()  ## simulation worker, per staged packet
	var used: int = 0
	var stale_cull: int = 0  ## the camera moved to another cell since
	var stale_events: int = 0  ## the tick's hits and strikes changed a pose
	var stale_other: int = 0  ## another world, atlas set, limit or regroup in between
	var unstaged: int = 0  ## a new tick with no packet (atlas without a batch, first tick)
	var job_events: Array[SimEvent] = []  ## SimRunner's, set before prepare()
	var _packet: Array = []
	var _world: SimWorld = null
	var _tick: int = -1
	var _cull := Rect2()
	var _batch_count: int = -1
	var _limit: int = -1
	var _flashes: Dictionary[int, int] = {}
	var _strikes: Dictionary[int, int] = {}

	func prepare(art: SoldierArt, world: SimWorld) -> void:
		super.prepare(art, world)
		_world = null
		if _prepared_world != world or world != art._grouped_world:
			return
		var t := Time.get_ticks_usec()
		_flashes = art.flashes.duplicate()
		_strikes = art.strikes.duplicate()
		SoldierArt.apply_events(_flashes, _strikes, job_events, world.tick)
		_cull = art._grouped_cull
		_batch_count = art._batch_list.size()
		_limit = art._instance_limit
		_packet = _sprites.call(
			&"stage_select",
			world.units,
			_ids,
			_starts,
			_ends,
			_heights,
			_velocities,
			_speeds,
			_alongs,
			_squad_x,
			_batches,
			_slots,
			_teams,
			_sizes,
			_states,
			_run_ticks,
			_cooldowns,
			_intervals,
			_kinds,
			_flashes,
			_strikes,
			_cull,
			_batch_count,
			_limit,
			false,
			world.tick
		)
		_world = world
		_tick = world.tick
		if measuring:
			staged_us.append(Time.get_ticks_usec() - t)

	func _regroup_select(
		art: SoldierArt, world: SimWorld, cull: Rect2, advance: bool, fresh: bool
	) -> bool:
		if not advance:
			return super._regroup_select(art, world, cull, advance, fresh)
		var t := Time.get_ticks_usec()
		var staged := _world
		_world = null
		var adopted := false
		if staged == null:
			unstaged += int(measuring)
		elif staged != world or fresh or _tick != world.tick:
			stale_other += int(measuring)
		elif _cull != cull:
			stale_cull += int(measuring)
		elif _flashes != art.flashes or _strikes != art.strikes:
			stale_events += int(measuring)
		elif _batch_count != art._batch_list.size() or _limit != art._instance_limit:
			stale_other += int(measuring)
		elif not _sprites.call(&"adopt_staged"):
			stale_other += int(measuring)
		else:
			adopted = true
			used += int(measuring)
		if not adopted:
			return super._regroup_select(art, world, cull, advance, fresh)
		var done := fill(art, _packet, world.units)
		if measuring:
			spent.append(Time.get_ticks_usec() - t)
		return done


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
	_main.call_deferred()


func _main() -> void:
	if _pair.size() != 2:
		printerr("--pair=old/one, one/old, old/old, one/ahead or ahead/one")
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
	quit()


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


func _art(path: String) -> SoldierArt:
	var art := SoldierArt.new()
	root.add_child(art)
	if not art.is_native() or not art._native.fused:
		printerr("needs a NativeSprites library with regroup_select (version 6)")
		return null
	var timed := Ahead.new() if path == "ahead" else Timed.new()
	timed._sprites = art._native._sprites
	timed.fused = path != "old"
	art._native = timed
	return art


static func _both_prepare(world: SimWorld, arts: Array[SoldierArt], runner: SimRunner) -> void:
	for art in arts:
		var ahead := art._native as Ahead
		if ahead != null:
			ahead.job_events = runner._job_events
		art.prepare(world)


func _run(camera: String, load: String) -> Dictionary:
	var world := _world(load)
	if world == null:
		return {}
	var arts: Array[SoldierArt] = [_art(_pair[0]), _art(_pair[1])]
	if arts[0] == null or arts[1] == null:
		return {}
	var sides: Array[Times] = [Times.new(), Times.new()]
	var runner := SimRunner.new(world)
	runner.after_job = _both_prepare.bind(arts, runner)
	var clock := 0.0
	var scheduled := 0  ## ticks handed to the runner
	var shown_tick := 0  ## the world's tick at the last collect, from SKIP
	var compared := 0
	var mismatched := 0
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
		for art in arts:
			(art._native as Timed).measuring = measured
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
			mismatched += int(not _same(arts[1], arts[0]))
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
	result["mismatched"] = mismatched
	result["fallbacks"] = int(not arts[0].is_native()) + int(not arts[1].is_native())
	for art in arts:
		art.free()
	return result


func _seconds() -> float:
	return float(_frames) / FPS


static func _same(art: SoldierArt, reference: SoldierArt) -> bool:
	if art.drawn != reference.drawn:
		return false
	for kind: StringName in reference._batches:
		var expected: SoldierArt.Batch = reference._batches[kind]
		var batch: SoldierArt.Batch = art._batches.get(kind)
		if batch == null:
			if expected.count == 0:
				continue
			return false
		if batch.count != expected.count or batch.ids != expected.ids:
			return false
		if batch.units != expected.units or batch.starts != expected.starts:
			return false
		if batch.frames != expected.frames or batch.facings != expected.facings:
			return false
		var used := expected.count * SoldierArt.STRIDE
		if batch.buffer.slice(0, used) != expected.buffer.slice(0, used):
			return false
	return true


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
		var ahead := arts[i]._native as Ahead
		if ahead != null:
			var staged := _stats(ahead.staged_us)
			var staged_sum: int = staged.get("sum_us", 0)
			result["side%d" % i]["worker"] = {
				"staged": staged,
				"worker_ms_per_s": snappedf(staged_sum / 1000.0 / _seconds(), 0.001),
				"used": ahead.used,
				"stale_cull": ahead.stale_cull,
				"stale_events": ahead.stale_events,
				"stale_other": ahead.stale_other,
				"unstaged": ahead.unstaged,
			}
	return result
