extends SceneTree
## SoldierPrefetch A/B on Raven Keep day 1 (tools/bench/saves/raven_keep_day1.json): what the
## soldiers' render() costs the main thread with the camera-only regroup on the main thread
## (off) and prepared on the WorkerThreadPool (on), with the camera still or scrolling, the
## save's army (normal) or about 1200 soldiers (heavy).
##
## Paired: every frame draws the same world twice, with two soldier paths, one with prefetch
## and one without, in random order, so the machine's drift (a cloud VM's neighbours, its
## clock) falls on both alike. Before the second path draws, a prefetch job that is running is
## let finish, so it does not share the CPU with the other path's measurement; a job still
## queued is left alone. Both paths' frames are compared (soldiers, order, poses, buffers).
## Frames are paced at 120 fps; the simulation runs in SimRunner on the pool at 20 ticks a
## second and packs both paths' columns after each job, as BattleSandbox does. The pool's
## size is the engine's (threading/worker_pool/max_threads; tools/profile_sprite_prefetch.sh
## runs 1 and 2).
##   godot --headless --path . -s res://tools/profile_sprite_prefetch.gd -- \
##     [--frames=2400] [--case=scroll/normal]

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

var _frames: int = 2400
var _only: String = ""


## One soldier path's measurements in a run.
class Times:
	var render := PackedInt64Array()  ## main thread, every frame that rendered
	var camera_only := PackedInt64Array()  ## main thread, camera-only regroup frames
	var new_tick := PackedInt64Array()  ## main thread, frames with a new tick
	var held := PackedInt64Array()  ## main thread, glide-only frames (job still running)


func _initialize() -> void:
	# Standalone A/B opts in; the playable game keeps the experiment off.
	SoldierPrefetch.enabled = true
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--frames="):
			_frames = maxi(240, arg.trim_prefix("--frames=").to_int())
		elif arg.begins_with("--case="):
			_only = arg.trim_prefix("--case=")
	_main.call_deferred()


func _main() -> void:
	for camera: String in ["still", "scroll"]:
		for load: String in ["normal", "heavy"]:
			if not _only.is_empty() and _only != "%s/%s" % [camera, load]:
				continue
			var result := _run(camera, load)
			if result.is_empty():
				quit(1)
				return
			print("SOLDIER_PREFETCH " + JSON.stringify(result))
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


func _art(prefetching: bool) -> SoldierArt:
	var art := SoldierArt.new()
	root.add_child(art)
	if not art.is_native():
		printerr("SoldierPrefetch needs NativeSprites")
		return null
	art._native.prefetching = prefetching
	return art


static func _both_prepare(world: SimWorld, arts: Array[SoldierArt]) -> void:
	for art in arts:
		art.prepare(world)


## Lets a running prefetch job finish (a queued one stays queued).
static func _quiet(art: SoldierArt) -> void:
	var prefetch := art._native._prefetch
	var job := prefetch._job
	if job == null:
		return
	for i in 10000:
		prefetch._lock.lock()
		var running := job.state == SoldierPrefetch.State.RUNNING
		prefetch._lock.unlock()
		if not running:
			return
		OS.delay_usec(20)


func _run(camera: String, load: String) -> Dictionary:
	var world := _world(load)
	if world == null:
		return {}
	var off := _art(false)
	var on := _art(true)
	if off == null or on == null:
		return {}
	var arts: Array[SoldierArt] = [off, on]
	var sides: Array[Times] = [Times.new(), Times.new()]
	var stats := on._native.prefetch_stats()
	var runner := SimRunner.new(world)
	runner.after_job = _both_prepare.bind(arts)
	var clock := 0.0
	var scheduled := 0  ## ticks handed to the runner
	var shown_tick := 0  ## the world's tick at the last collect, from SKIP
	var collect_wait := 0
	var compared := 0
	var mismatched := 0
	## Same frame, both paths: off - on (what prefetch saved), by kind of frame.
	var paired := PackedInt64Array()
	var paired_tick := PackedInt64Array()
	var paired_all := PackedInt64Array()
	var coin := RandomNumberGenerator.new()
	coin.seed = 1
	var warm := FPS
	for frame in warm + _frames:
		var begun := Time.get_ticks_usec()
		var measured := frame >= warm
		if frame == warm:
			stats.reset()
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
				_quiet(on)
		else:
			var waited := Time.get_ticks_usec()
			var events := runner.collect()
			if measured:
				collect_wait += Time.get_ticks_usec() - waited
			var ticked := world.tick - SKIP != shown_tick
			shown_tick = world.tick - SKIP
			# Drawn one tick behind, between the last two ticks, as BattleSession does.
			var alpha := clampf(clock * SimWorld.TICK_RATE - float(shown_tick) - 1.0, 0.0, 1.0)
			var spent: Array[int] = [0, 0]
			var camera_only: Array[bool] = [false, false]
			for i in order:
				var art := arts[i]
				art.events(events, world.tick)
				camera_only[i] = (
					art._grouped_world == world
					and art._grouped_tick == world.tick
					and art._grouped_cull != SoldierArt.cull_of(shown)
				)
				var t := Time.get_ticks_usec()
				art.render(world, alpha, shown, DELTA)
				spent[i] = Time.get_ticks_usec() - t
				_quiet(on)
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
			mismatched += int(not _same(on, off))
		# The rest of the frame: other work and presenting, on the main thread.
		var until := begun + int(1000000.0 * DELTA)
		while Time.get_ticks_usec() < until:
			OS.delay_usec(mini(500, maxi(0, until - Time.get_ticks_usec())))
	runner.collect()
	on._native.drain()
	var result := _summary(camera, load, world.units.size(), sides, stats)
	result["collect_wait_ms_per_s"] = snappedf(collect_wait / 1000.0 / _seconds(), 0.001)
	result["saved_camera_only"] = _stats(paired)
	result["saved_new_tick"] = _stats(paired_tick)
	result["saved_all"] = _stats(paired_all)
	result["compared"] = compared
	result["mismatched"] = mismatched
	off.free()
	on.free()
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
	camera: String, load: String, units: int, sides: Array[Times], stats: SoldierPrefetch.Stats
) -> Dictionary:
	var result := {
		"camera": camera,
		"load": load,
		"units": units,
		# -1: the engine's default (one thread per core).
		"pool_threads": ProjectSettings.get_setting("threading/worker_pool/max_threads", -1),
		"cores": OS.get_processor_count(),
		"frames": _frames,
	}
	for i in 2:
		var side := sides[i]
		var render := _stats(side.render)
		var main_sum: int = render.get("sum_us", 0)
		var worker := stats.work_usec if i == 1 else 0
		result["on" if i == 1 else "off"] = {
			"render": render,
			"camera_only": _stats(side.camera_only),
			"new_tick": _stats(side.new_tick),
			"held": _stats(side.held),
			"main_ms_per_s": snappedf(main_sum / 1000.0 / _seconds(), 0.001),
			"worker_ms_per_s": snappedf(worker / 1000.0 / _seconds(), 0.001),
			"total_ms_per_s": snappedf((main_sum + worker) / 1000.0 / _seconds(), 0.001),
		}
	result["jobs"] = {
		"offered": stats.offered,
		"hits": stats.hits,
		"unstarted": stats.unstarted,
		"stale": stats.stale,
		"busy": stats.busy,
		"waits": stats.waits,
		"wait_us": stats.wait_usec,
		"ready_us_mean": snappedf(float(stats.ready_usec) / maxi(stats.hits, 1), 0.1),
		"spare_us_mean": snappedf(float(stats.spare_usec) / maxi(stats.hits, 1), 0.1),
	}
	return result
