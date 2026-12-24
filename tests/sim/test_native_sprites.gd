extends TestCase
## The C++ sprite kernels (NativeSprites: SoldierArt.glide and _regroup) draw exactly
## what the GDScript reference draws: the same feet, the same MultiMesh buffers, frame after
## frame, through a siege where squads climb onto the wall. Without the library there is
## nothing to compare.


class GatherProbe:
	extends SoldierArtNative
	var gathers: int = 0  ## on the main thread (regroup)
	var prepared: int = 0  ## on the worker (prepare)

	func _gather(art: SoldierArt, world: SimWorld, worker: bool = false) -> bool:
		if worker:
			prepared += 1
		else:
			gathers += 1
		return super._gather(art, world, worker)


## Counts which regroup path ran, so a test can tell the one call from a fallback.
class PathProbe:
	extends SoldierArtNative
	var one_calls: int = 0
	var two_calls: int = 0

	func _regroup_select(
		art: SoldierArt, world: SimWorld, cull: Rect2, advance: bool, fresh: bool
	) -> bool:
		one_calls += 1
		return super._regroup_select(art, world, cull, advance, fresh)

	func _regroup_then_select(
		art: SoldierArt, world: SimWorld, cull: Rect2, advance: bool, fresh: bool
	) -> bool:
		two_calls += 1
		return super._regroup_then_select(art, world, cull, advance, fresh)


static func _probe_path(art: SoldierArt, fused: bool) -> PathProbe:
	var probe := PathProbe.new()
	probe._sprites = art._native._sprites
	probe.fused = fused
	art._native = probe
	return probe


func _pair() -> Array[SoldierArt]:
	var native := SoldierArt.new()
	var was := NativeBridge.enabled
	NativeBridge.enabled = false
	var reference := SoldierArt.new()
	NativeBridge.enabled = was
	tree.root.add_child(native)
	tree.root.add_child(reference)
	return [native, reference]


func _same_frame(native: SoldierArt, reference: SoldierArt, tick: int) -> bool:
	if native.drawn != reference.drawn:
		for id: int in reference.drawn:
			if native.drawn.get(id, Vector2.INF) != reference.drawn[id]:
				fail(
					(
						"tick %d soldier %d: %s != %s"
						% [tick, id, native.drawn.get(id), reference.drawn[id]]
					)
				)
				return false
		fail(
			(
				"tick %d: %d soldiers drawn, expected %d"
				% [tick, native.drawn.size(), reference.drawn.size()]
			)
		)
		return false
	for kind: StringName in reference._batches:
		var expected: SoldierArt.Batch = reference._batches[kind]
		var batch: SoldierArt.Batch = native._batches[kind]
		if batch.count != expected.count or batch.ids != expected.ids:
			fail("tick %d batch %s: other sprites or order" % [tick, kind])
			return false
		var used := expected.count * SoldierArt.STRIDE
		if batch.buffer.slice(0, used) != expected.buffer.slice(0, used):
			fail("tick %d batch %s: buffers differ" % [tick, kind])
			return false
	return true


## A copy of the soldiers' sprite path with GatherProbe in place of its kernel wrapper.
func _probed(native: SoldierArt) -> GatherProbe:
	var probe := GatherProbe.new()
	probe._sprites = native._native._sprites
	probe.fused = native._native.fused
	native._native = probe
	return probe


func test_native_soldiers_are_drawn_exactly_like_the_reference() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var arts := _pair()
	var native := arts[0]
	var reference := arts[1]
	assert_true(native.is_native() and not reference.is_native())
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.from_replay(
		db, BattleSetup.commander_replay(4, AssaultDirector.Difficulty.VETERAN, 0)
	)
	var view := Rect2(-4000, -4000, 12000, 10000)
	var frames := 0
	var climbed := 0
	while world.tick < SimWorld.TICK_RATE * 50 and world.get_winner() == SimWorld.NO_WINNER:
		world.step()
		if world.tick % 60 == 0:
			_jump(world)
		elif world.tick % 2 == 1:
			# Every other tick the columns come packed by SimRunner.after_job, as in the game.
			native.prepare(world)
		native.events(world.events, world.tick)
		reference.events(world.events, world.tick)
		native.render(world, 0.0, view, 0.016)
		reference.render(world, 0.0, view, 0.016)
		if not _same_frame(native, reference, world.tick):
			return
		for f in 3:
			var alpha := 0.3 * float(f + 1)
			native.glide(alpha, 0.007)
			reference.glide(alpha, 0.007)
			frames += 1
			if not _same_frame(native, reference, world.tick):
				return
		for id: int in reference.drawn:
			climbed += int(reference.crossing.climbing(id))
	assert_true(frames > 1000, "frames compared: %d" % frames)
	assert_true(climbed > 0, "soldiers climbed the wall while compared")
	native.reset()
	reference.reset()
	assert_true(native.drawn.is_empty())
	native.free()
	reference.free()


## What SiegeBattle.mount does to a squad: it moves in one tick (both ends of its step), and the
## view draws its soldiers climbing.
func _jump(world: SimWorld) -> void:
	var squad := world.squads[(world.tick / 60) % world.squads.size()]
	for unit in squad.members:
		unit.pos = world.clamp_to_field(unit.pos + Vector2(0.0, 90.0))
		unit.prev_pos = unit.pos
		world.grid.move(unit)


func test_camera_only_regroups_preserve_batches_and_refresh_on_world_changes() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var arts := _pair()
	var native := arts[0]
	var reference := arts[1]
	assert_true(native.is_native() and not reference.is_native())
	var probe := _probed(native)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var bounds := Rect2(-2000, -600, 4000, 1200)
	var world := SimWorld.new(db, 9, bounds)
	var left := world.spawn_squad(&"swordsman", 0, Vector2(-750, 0), Vector2.RIGHT)
	var right := world.spawn_squad(&"gendarme", 1, Vector2(750, 0), Vector2.LEFT)
	var left_id := left.members[0].id
	var right_id := right.members[0].id
	var views: Array[Rect2] = [
		Rect2(-1000, -250, 500, 500),
		Rect2(495, -250, 500, 500),
		Rect2(-935, -250, 1850, 500),
	]
	for index: int in [0, 1, 0, 2, 1, 2, 0]:
		native.render(world, 0.25, views[index], 0.007)
		reference.render(world, 0.25, views[index], 0.007)
		assert_true(_same_frame(native, reference, world.tick))
		assert_eq(native.drawn.has(left_id), index != 1)
		assert_eq(native.drawn.has(right_id), index != 0)
	assert_eq(probe.gathers, 1, "camera changes do not gather again")
	# A new tick in the same view must pick up a fresh position.
	world.tick += 1
	var moved := left.members[0]
	moved.pos += Vector2(24, 4)
	moved.prev_pos = moved.pos
	native.render(world, 1.0, views[0])
	reference.render(world, 1.0, views[0])
	assert_true(_same_frame(native, reference, world.tick))
	assert_eq(native.drawn.get(left_id), BattleSpace.project(moved.pos))
	assert_eq(probe.gathers, 2)
	# Equal tick, different world with reused ids but different unit types.
	var other := SimWorld.new(db, 10, bounds)
	other.tick = world.tick
	var replacement := other.spawn_squad(&"pikeman", 1, Vector2(750, 0), Vector2.LEFT)
	native.render(other, 1.0, views[1])
	reference.render(other, 1.0, views[1])
	assert_true(_same_frame(native, reference, other.tick))
	assert_eq(native.drawn.size(), replacement.members.size())
	assert_eq(probe.gathers, 3)
	# A scene reset invalidates batch indices even when the world and tick are reused.
	native.reset()
	reference.reset()
	native.render(other, 1.0, views[1])
	reference.render(other, 1.0, views[1])
	assert_true(_same_frame(native, reference, other.tick))
	assert_eq(native.drawn.size(), replacement.members.size())
	assert_eq(probe.gathers, 4)
	native.free()
	reference.free()


## Every column regroup leaves in the batches, the world units too.
## New soldiers without a new tick used to switch the kernel off for the whole session.
func test_soldiers_added_between_ticks_keep_the_kernel() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var arts := _pair()
	var native := arts[0]
	var field := Rect2(0, 0, 4000, 1200)
	var world := SimWorld.new(GameDB.load_default(SimWorld.TICK_RATE), 9, field)
	_add_capacity_soldiers(world, 8)
	native.render(world, 0.0, field)
	_add_capacity_soldiers(world, 5)
	native.render(world, 0.5, field.grow(1000))  # the camera moved: the soldiers are regrouped
	assert_true(native.is_native(), "the kernel was switched off")
	assert_eq(native.drawn.size(), world.units.size())
	for art in arts:
		art.queue_free()


func _same_batches(art: SoldierArt, expected_art: SoldierArt, tick: int) -> bool:
	for kind: StringName in expected_art._batches:
		var expected: SoldierArt.Batch = expected_art._batches[kind]
		var batch: SoldierArt.Batch = art._batches[kind]
		if (
			batch.units != expected.units
			or batch.ids != expected.ids
			or batch.starts != expected.starts
			or batch.ends != expected.ends
			or batch.heights != expected.heights
			or batch.slots != expected.slots
			or batch.teams != expected.teams
			or batch.sizes != expected.sizes
			or batch.facings != expected.facings
			or batch.frames != expected.frames
		):
			fail("tick %d batch %s: columns differ" % [tick, kind])
			return false
	return true


## NativeSprites.regroup_select (one call) and the version 5 path (regroup, then select per
## atlas) leave the same batches as the reference, through ticks, a scrolling camera with
## camera-only regroups between ticks, hits and strikes, and squads moved in one tick.
func test_one_call_regroup_matches_two_calls_and_the_reference() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var arts := _pair()
	var native := arts[0]
	var reference := arts[1]
	var two_calls := SoldierArt.new()
	tree.root.add_child(two_calls)
	assert_true(native.is_native() and native._native.fused, "the library has regroup_select")
	assert_eq(
		native._native._sprites.call(&"version") as int,
		SoldierArtNative.VERSION,
		"the committed library is the version the GDScript side drives"
	)
	var one_path := _probe_path(native, true)
	var two_path := _probe_path(two_calls, false)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.open_field(
		db,
		11,
		{&"pikeman": 4, &"arquebusier": 3, &"gendarme": 2},
		{&"swordsman": 4, &"archer": 3, &"scout_rider": 2}
	)
	var size := Vector2(1400, 900)
	var all: Array[SoldierArt] = [native, two_calls, reference]
	var camera_only := 0
	var shown := 0
	var hits := 0
	var frame := 0
	while world.tick < SimWorld.TICK_RATE * 30 and world.get_winner() == SimWorld.NO_WINNER:
		world.step()
		if world.tick % 60 == 0:
			_jump(world)
		for art in all:
			art.events(world.events, world.tick)
		hits += int(not native.flashes.is_empty() or not native.strikes.is_empty())
		# Several frames per tick: the camera sweeps the field, crossing cull cells.
		for f in 4:
			var x := pingpong(frame * 37.0, 3600.0) - 1600.0
			var view := Rect2(Vector2(x, -450.0), size)
			var same_tick := native._grouped_tick == world.tick
			var cull := native._grouped_cull
			for art in all:
				art.render(world, 0.25 * f, view, 0.007)
			camera_only += int(same_tick and native._grouped_cull != cull)
			shown += native.drawn.size()
			frame += 1
			if not (
				_same_frame(native, reference, world.tick)
				and _same_frame(two_calls, reference, world.tick)
				and _same_batches(native, reference, world.tick)
				and _same_batches(two_calls, reference, world.tick)
			):
				for art in all:
					art.free()
				return
	assert_true(native.is_native() and two_calls.is_native(), "no fallback to GDScript")
	assert_true(
		one_path.one_calls > 0 and one_path.two_calls == 0,
		"one-call path ran: %d one, %d two calls" % [one_path.one_calls, one_path.two_calls]
	)
	assert_true(
		two_path.two_calls > 0 and two_path.one_calls == 0,
		"two-call path ran: %d one, %d two calls" % [two_path.one_calls, two_path.two_calls]
	)
	assert_true(camera_only > 100, "camera-only regroups compared: %d" % camera_only)
	assert_true(hits > 0, "ticks with hit or strike frames: %d" % hits)
	assert_true(shown > frame * 20, "soldiers in view per frame: %d" % (shown / maxi(frame, 1)))
	for art in all:
		art.free()


func test_select_columns_are_checked_from_an_offset() -> void:
	var columns: Array = [PackedInt32Array([1])]
	(
		columns
		. append_array(
			[
				PackedInt32Array(),
				PackedVector2Array(),
				PackedVector2Array(),
				PackedFloat32Array(),
				PackedInt32Array(),
				PackedInt32Array(),
				PackedFloat32Array(),
				PackedFloat32Array(),
				PackedColorArray(),
			]
		)
	)
	assert_true(SoldierArtNative.valid_columns(columns, 0, 1))
	assert_false(SoldierArtNative.valid_columns(columns, 1, 1))
	assert_false(SoldierArtNative.valid_columns(columns, 0, 2), "one column short")
	assert_false(SoldierArtNative.valid_columns(columns, 0), "the whole array is not 9 columns")


func test_experimental_capacity_preserves_legacy_frames_until_cap() -> void:
	var native := SoldierArt.new(SoldierArt.EXPERIMENT_LIMIT)
	var was := NativeBridge.enabled
	NativeBridge.enabled = false
	var reference := SoldierArt.new(SoldierArt.EXPERIMENT_LIMIT)
	var legacy := SoldierArt.new()
	NativeBridge.enabled = was
	var arts: Array[SoldierArt] = [native, reference, legacy]
	for art in arts:
		tree.root.add_child(art)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var bounds := Rect2(0, 0, 10000, 10000)
	var world := SimWorld.new(db, 17, bounds)
	var def := db.get_unit(&"swordsman")
	var kind := ArmySpriteCatalog.model(def)
	var full_view := Rect2(-300, -300, 10400, 10400)
	_add_capacity_soldiers(world, 1200)
	for art in arts:
		art.render(world, 0.2, full_view)
	_same_frame(native, reference, world.tick)
	_same_frame(legacy, reference, world.tick)
	assert_eq(legacy._batches[kind].buffer, reference._batches[kind].buffer)

	_add_capacity_soldiers(world, 250)
	for i in 37:
		world.corpses.append(SimCorpse.new(Vector2(120 + 20 * i, 125), def, 1, world.tick))
	world.tick += 1
	for art in arts:
		art.render(world, 0.8, full_view)
	_same_frame(native, reference, world.tick)
	var large: SoldierArt.Batch = native._batches[kind]
	var stock: SoldierArt.Batch = legacy._batches[kind]
	assert_eq(large.ids.size(), 1450, "all living sprites reached the selected batch")
	assert_eq(large.count, 1487, "37 corpses and 1450 living sprites reached the draw buffer")
	assert_eq(large.node.multimesh.visible_instance_count, 1487)
	assert_eq(stock.count, 1400)
	assert_eq(stock.ids, large.ids.slice(0, stock.ids.size()))
	assert_eq(stock.buffer, large.buffer.slice(0, stock.buffer.size()))

	var smaller_view := Rect2(0, 0, 1024, 1024)
	for art in arts:
		art.render(world, 0.8, smaller_view)
	_same_frame(native, reference, world.tick)
	_same_frame(legacy, reference, world.tick)
	assert_true(large.count < SoldierArt.LIMIT, "camera pan reduces the active instance count")
	native.free()
	reference.free()
	legacy.free()


func _add_capacity_soldiers(world: SimWorld, count: int) -> void:
	var remaining := count
	while remaining > 0:
		var idx := world.squads.size()
		var point := Vector2(120.0 + 110.0 * (idx % 26), 150.0 + 140.0 * (idx / 26))
		var squad := world.spawn_squad(&"swordsman", 0, point, Vector2.RIGHT, remaining)
		remaining -= squad.members.size()


func test_worker_gather_skips_the_main_thread_one_and_never_makes_batches() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var arts := _pair()
	var native := arts[0]
	var reference := arts[1]
	var probe := _probed(native)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.open_field(
		db, 5, {&"pikeman": 3, &"arquebusier": 2}, {&"swordsman": 3, &"gendarme": 2}
	)
	var view := Rect2(-4000, -4000, 8000, 8000)
	# No batch yet: the worker must not create one (nodes are made on the main thread).
	native.prepare(world)
	assert_true(native._batches.is_empty(), "prepare made no batches")
	native.render(world, 0.0, view)
	reference.render(world, 0.0, view)
	assert_true(_same_frame(native, reference, world.tick))
	assert_eq(probe.gathers, 1, "unprepared tick gathers on the main thread")
	for i in 40:
		world.step()
		native.prepare(world)
		native.render(world, 0.5, view, 0.007)
		reference.render(world, 0.5, view, 0.007)
		if not _same_frame(native, reference, world.tick):
			return
	assert_eq(probe.gathers, 1, "prepared ticks skip the main-thread gather")
	assert_eq(probe.prepared, 41)
	# A reset between prepare and render: batch indices changed, so gather again.
	world.step()
	native.prepare(world)
	native.reset()
	reference.reset()
	native.render(world, 0.5, view)
	reference.render(world, 0.5, view)
	assert_true(_same_frame(native, reference, world.tick))
	assert_eq(probe.gathers, 2, "a reset drops the prepared columns")
	native.free()
	reference.free()


func test_threaded_runner_prepares_sprites_without_changing_the_battle() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var arts := _pair()
	var native := arts[0]
	var reference := arts[1]
	var probe := _probed(native)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var army_a := {&"pikeman": 4, &"arquebusier": 3, &"gendarme": 2}
	var army_b := {&"swordsman": 4, &"archer": 3, &"scout_rider": 2}
	var plain := BattleSetup.open_field(db, 11, army_a, army_b)
	var world := BattleSetup.open_field(db, 11, army_a, army_b)
	var runner := SimRunner.new(world)
	runner.after_job = native.prepare
	var view := Rect2(-4000, -4000, 8000, 8000)
	for frame in 120:
		var ticks := 1 + frame % 2
		for i in ticks:
			plain.step()
		runner.start(ticks)
		var messages := runner.collect()
		native.events(messages, world.tick)
		reference.events(messages, world.tick)
		native.render(world, 0.5, view, 0.007)
		reference.render(world, 0.5, view, 0.007)
		if not _same_frame(native, reference, world.tick):
			return
	assert_eq(world.checksum(), plain.checksum(), "preparing reads the world only")
	assert_true(probe.prepared >= 119, "prepared on the worker: %d" % probe.prepared)
	assert_true(probe.gathers <= 1, "main-thread gathers: %d" % probe.gathers)
	native.free()
	reference.free()


func test_corpse_prefix_survives_glides_and_updates_on_camera_or_tick() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var view := Rect2(-1000, -500, 2000, 1000)
	var away := Rect2(5000, 5000, 2000, 1000)
	var def := db.get_unit(&"swordsman")
	var kind := ArmySpriteCatalog.model(def)
	for art in _pair():
		var world := SimWorld.new(db, 9, view)
		world.corpses.append(SimCorpse.new(Vector2.ZERO, def, 1, 0))
		art.render(world, 0.0, view)
		var batch: SoldierArt.Batch = art._batches[kind]
		var mesh := batch.node.multimesh
		assert_eq(mesh.visible_instance_count, 1)
		var first := batch.buffer.slice(0, SoldierArt.STRIDE)
		art.glide(0.75, 0.007)
		assert_eq(batch.buffer.slice(0, SoldierArt.STRIDE), first)
		art.render(world, 0.0, away)
		assert_eq(mesh.visible_instance_count, 0)
		assert_eq(batch.count, 0)
		art.render(world, 0.0, view)
		assert_eq(mesh.visible_instance_count, 1)
		world.tick += 2
		var squad := world.spawn_squad(&"swordsman", 0, Vector2.ZERO, Vector2.RIGHT)
		art.render(world, 0.0, view)
		var next := batch.buffer.slice(0, SoldierArt.STRIDE)
		assert_true(first[8] != next[8], "the death animation advanced")
		art.glide(0.75, 0.007)
		assert_eq(batch.buffer.slice(0, SoldierArt.STRIDE), next)
		assert_eq(mesh.visible_instance_count, 1 + squad.members.size())
		world.corpses.clear()
		world.tick += 1
		art.render(world, 0.0, view)
		assert_eq(mesh.visible_instance_count, squad.members.size())
		art.free()


func test_stream_uploads_and_shader_motion() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var art := SoldierArt.new()
	tree.root.add_child(art)
	var db := GameDB.load_default(20)
	var view := Rect2(-1000, -500, 2000, 1000)
	var world := SimWorld.new(db, 9, view)
	var squad := world.spawn_squad(&"swordsman", 1, Vector2.ZERO, Vector2.LEFT)
	art.render(world, 0.0, view)
	var uploads := art._native.uploads
	assert_true(uploads > 0)
	art.glide(0.5)
	assert_eq(art._native.uploads, uploads)
	art._native.gpu_motion = true
	for unit in squad.members:
		unit.prev_pos = unit.pos
		unit.pos += Vector2(6, 3)
	world.tick += 1
	art.render(world, 0.0, view)
	var batch := art._moving[0]
	var packed := batch.buffer
	uploads = art._native.uploads
	art.glide(0.75, 0.008)
	assert_eq(art._native.uploads, uploads)
	assert_eq(batch.buffer, packed)
	for i in batch.ids.size():
		var at := i * SoldierArt.STRIDE
		var position := Vector2(packed[at + 3], packed[at + 7])
		var shift := Vector2(packed[at + 10], packed[at + 11])
		var scale := Vector2(packed[at], packed[at + 5])
		var foot := position + (shift * 0.75 - batch.center) * scale
		assert_true(foot.is_equal_approx(art.drawn[batch.ids[i]]))
		assert_eq(roundi(packed[at + 9] * 10.0) - 1, 1)
	art.free()


func test_live_sprite_rows_match_worker_gather() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var play := preload("res://tools/act1_play.gd").new(db)
	var story := play._story_from_predecessor("bellfoundry")
	var state := story.prepare(db, "bellfoundry")
	StoryBot.prepare(db, state)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(world, false)
	assert_true(runner.begin_defense(state, 62432))
	var art := SoldierArt.new()
	var reference := SoldierArt.new()
	tree.root.add_child(art)
	tree.root.add_child(reference)
	var view := Rect2(-100000, -100000, 200000, 200000)
	art.render(world, 0, view)
	reference.render(world, 0, view)
	runner.after_job = art.prepare.bind(runner.live)
	for ticks: int in [1, 25, 1, 500, 1, 1500, 1, 600, 1]:
		runner.start(ticks)
		runner.collect()
		reference.prepare(world)
		art.render(world, 0.5, view, 0.008)
		reference.render(world, 0.5, view, 0.008)
		if not _same_frame(art, reference, world.tick):
			break
	assert_true(art._native.row_frames >= 4)
	art.free()
	reference.free()
