extends TestCase
## SoldierPrefetch: camera-only regroups worked out on the WorkerThreadPool draw exactly what
## the GDScript reference draws, through steady and sharp scrolling, reversals, held frames
## (glide without a render), new ticks before the predicted cell and resets. Without the
## library there is no kernel to prefetch with.


var _saved_prefetch_enabled: bool


func before_each() -> void:
	_saved_prefetch_enabled = SoldierPrefetch.enabled
	SoldierPrefetch.enabled = true


func after_each() -> void:
	SoldierPrefetch.enabled = _saved_prefetch_enabled


func _pair() -> Array[SoldierArt]:
	var native := SoldierArt.new()
	var was := NativeBridge.enabled
	NativeBridge.enabled = false
	var reference := SoldierArt.new()
	NativeBridge.enabled = was
	tree.root.add_child(native)
	tree.root.add_child(reference)
	return [native, reference]


func _same_frame(native: SoldierArt, reference: SoldierArt, label: String) -> bool:
	if native.drawn != reference.drawn:
		fail(
			(
				"%s: %d soldiers drawn, expected %d (or other places)"
				% [label, native.drawn.size(), reference.drawn.size()]
			)
		)
		return false
	for kind: StringName in reference._batches:
		var expected: SoldierArt.Batch = reference._batches[kind]
		var batch: SoldierArt.Batch = native._batches[kind]
		if batch.count != expected.count or batch.ids != expected.ids:
			fail("%s batch %s: other sprites or order" % [label, kind])
			return false
		if batch.frames != expected.frames or batch.facings != expected.facings:
			fail("%s batch %s: other poses" % [label, kind])
			return false
		var used := expected.count * SoldierArt.STRIDE
		if batch.buffer.slice(0, used) != expected.buffer.slice(0, used):
			fail("%s batch %s: buffers differ" % [label, kind])
			return false
	return true


## Lets the queued prefetch job run to its end, as a frame's worth of time would.
func _let_run(native: SoldierArt) -> void:
	var prefetch := native._native._prefetch
	for i in 500:
		var job := prefetch._job
		if job == null:
			return
		prefetch._lock.lock()
		var state := job.state
		prefetch._lock.unlock()
		if state == SoldierPrefetch.State.DONE or state == SoldierPrefetch.State.CANCELLED:
			return
		OS.delay_usec(200)


## [param count] renders from [param shown], one [param step] apart, without letting the
## pool run in between.
func _scroll(
	native: SoldierArt,
	reference: SoldierArt,
	world: SimWorld,
	shown: Rect2,
	step: Vector2,
	count: int
) -> void:
	for f in count:
		native.render(world, 0.0, Rect2(shown.position + step * float(f), shown.size), 0.002)
		reference.render(world, 0.0, Rect2(shown.position + step * float(f), shown.size), 0.002)


func _battle() -> SimWorld:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	return BattleSetup.from_replay(
		db, BattleSetup.commander_replay(4, AssaultDirector.Difficulty.VETERAN, 0)
	)


func test_prefetched_regroups_draw_like_the_reference_while_scrolling() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var arts := _pair()
	var native := arts[0]
	var reference := arts[1]
	var stats := native._native.prefetch_stats()
	stats.reset()
	var world := _battle()
	var size := Vector2(1100.0, 640.0)
	var at := Vector2(-1200.0, -200.0)
	var velocity := Vector2(9.0, 0.0)
	var frames_per_tick := 6
	var frame := 0
	while world.tick < SimWorld.TICK_RATE * 30 and world.get_winner() == SimWorld.NO_WINNER:
		world.step()
		if world.tick % 2 == 1:
			native.prepare(world)
		native.events(world.events, world.tick)
		reference.events(world.events, world.tick)
		for f in frames_per_tick:
			frame += 1
			var alpha := float(f) / float(frames_per_tick)
			var delta := 1.0 / float(SimWorld.TICK_RATE * frames_per_tick)
			# Back and forth along the field, now and then a sharp jump or a turn upwards.
			if at.x > 1400.0 or at.x < -1600.0:
				velocity.x = -velocity.x
			at += velocity
			if frame % 97 == 0:
				at.x += 700.0 * signf(velocity.x)
			if frame % 41 == 0:
				velocity.y = -velocity.y if velocity.y != 0.0 else 5.0
			if absf(at.y + 200.0) > 300.0:
				velocity.y = -velocity.y
			var shown := Rect2(at, size)
			if frame % 13 == 0:
				# A held frame: the background tick is late, only glide runs.
				native.glide(alpha, delta)
				reference.glide(alpha, delta)
			else:
				native.render(world, alpha, shown, delta)
				reference.render(world, alpha, shown, delta)
			if not _same_frame(native, reference, "tick %d frame %d" % [world.tick, frame]):
				native.free()
				reference.free()
				return
			if frame % 5 != 0:
				_let_run(native)  # one frame in five the job is still queued when needed
	print(
		(
			"prefetch: offered %d, hits %d, unstarted %d, stale %d, busy %d, waits %d"
			% [stats.offered, stats.hits, stats.unstarted, stats.stale, stats.busy, stats.waits]
		)
	)
	assert_true(stats.offered > 50, "jobs offered: %d" % stats.offered)
	assert_true(stats.hits > 20, "regroups taken from the pool: %d" % stats.hits)
	assert_true(stats.stale + stats.unstarted > 0, "some jobs were dropped")
	native.free()
	reference.free()


func test_a_job_for_an_old_tick_or_cell_is_never_used() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var arts := _pair()
	var native := arts[0]
	var reference := arts[1]
	var stats := native._native.prefetch_stats()
	stats.reset()
	var world := _battle()
	for i in 40:
		world.step()
	var shown := Rect2(Vector2(-600.0, -200.0), Vector2(1100.0, 640.0))
	var step := Vector2(30.0, 0.0)
	_scroll(native, reference, world, shown, step, 3)
	shown.position += step * 3.0
	_let_run(native)
	assert_true(native._native._prefetch._job != null, "a job is ready for the next cell")
	var hits := stats.hits
	var stale := stats.stale
	# A new tick arrives before the camera reaches the prepared cell.
	world.step()
	native.events(world.events, world.tick)
	reference.events(world.events, world.tick)
	shown.position += step * 6.0
	native.render(world, 0.0, shown, 0.002)
	reference.render(world, 0.0, shown, 0.002)
	assert_true(_same_frame(native, reference, "after a new tick"))
	assert_eq(stats.hits, hits)
	assert_eq(stats.stale, stale + 1)
	# A sharp turn: the camera goes the other way, into a cell no job was made for.
	_scroll(native, reference, world, shown, step, 2)
	shown.position += step * 2.0
	_let_run(native)
	assert_true(native._native._prefetch._job != null, "a job is ready for the next cell")
	hits = stats.hits
	shown.position -= Vector2(900.0, 300.0)
	native.render(world, 0.0, shown, 0.002)
	reference.render(world, 0.0, shown, 0.002)
	assert_true(_same_frame(native, reference, "after a sharp turn"))
	assert_eq(stats.hits, hits)
	native.free()
	reference.free()


func test_scene_changes_and_teardown_settle_the_job() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var arts := _pair()
	var native := arts[0]
	var reference := arts[1]
	var world := _battle()
	for i in 20:
		world.step()
	var shown := Rect2(Vector2(-600.0, -200.0), Vector2(1100.0, 640.0))
	for f in 3:
		native.render(world, 0.0, shown, 0.002)
		reference.render(world, 0.0, shown, 0.002)
		shown.position += Vector2(40.0, 0.0)
	# A reset (scene change) while the job may still be queued or running.
	native.reset()
	reference.reset()
	var other := _battle()
	other.tick = world.tick
	native.render(other, 0.0, shown, 0.002)
	reference.render(other, 0.0, shown, 0.002)
	assert_true(_same_frame(native, reference, "new scene"))
	shown.position += Vector2(40.0, 0.0)
	native.render(other, 0.0, shown, 0.002)
	reference.render(other, 0.0, shown, 0.002)
	# Freed with a job in flight: it is waited for, nothing is left behind.
	var prefetch := native._native._prefetch
	native.free()
	assert_true(prefetch._job == null and prefetch._retired.is_empty())
	reference.free()


func test_disabled_prefetch_offers_nothing() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var arts := _pair()
	var native := arts[0]
	var reference := arts[1]
	var stats := native._native.prefetch_stats()
	stats.reset()
	var world := _battle()
	world.step()
	SoldierPrefetch.enabled = false
	var shown := Rect2(Vector2(-600.0, -200.0), Vector2(1100.0, 640.0))
	for f in 40:
		native.render(world, 0.0, shown, 0.002)
		reference.render(world, 0.0, shown, 0.002)
		shown.position += Vector2(20.0, 0.0)
	assert_true(_same_frame(native, reference, "prefetch off"))
	assert_eq(stats.offered, 0)
	native.free()
	reference.free()


func test_frames_to_the_next_cell_match_stepping_frame_by_frame() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 2000:
		var shown := Rect2(
			Vector2(rng.randf_range(-3000.0, 3000.0), rng.randf_range(-800.0, 800.0)),
			Vector2(rng.randf_range(400.0, 2600.0), rng.randf_range(300.0, 1500.0))
		)
		if i % 5 == 0:
			shown.position = (shown.position / SoldierArt.CULL_GRID).round() * SoldierArt.CULL_GRID
			shown.position -= Vector2.ONE * SoldierArt.CULL_MARGIN
		var step := Vector2(rng.randf_range(-40.0, 40.0), rng.randf_range(-40.0, 40.0))
		if i % 3 == 0:
			step.y = 0.0
		if step == Vector2.ZERO:
			continue
		var cull := SoldierArt.cull_of(shown)
		var exact := SoldierPrefetch.LOOKAHEAD + 1
		for k in range(1, SoldierPrefetch.LOOKAHEAD + 1):
			if SoldierArt.cull_of(Rect2(shown.position + step * float(k), shown.size)) != cull:
				exact = k
				break
		var guess := SoldierArtNative._frames_to_edge(shown, step)
		if exact <= SoldierPrefetch.LOOKAHEAD and (guess > exact or guess + 1 < exact):
			fail("%s by %s: cell changes after %d frames, guessed %d" % [shown, step, exact, guess])
			return
		if exact > SoldierPrefetch.LOOKAHEAD and guess <= SoldierPrefetch.LOOKAHEAD - 1:
			fail("%s by %s: no change in sight, guessed %d" % [shown, step, guess])
			return
