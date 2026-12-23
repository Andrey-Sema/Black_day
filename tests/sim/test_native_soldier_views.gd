extends TestCase
## Front and back views drawn by the C++ sprite kernels (NativeSprites) are the same as by the
## GDScript reference, bit for bit, climbers included. The atlases are generated
## (tests/view_atlas_fixture.gd). Without the library there is nothing to compare.

const Fixture := preload("res://tests/view_atlas_fixture.gd")


func after_each() -> void:
	Fixture.remove()


func test_native_views_are_drawn_exactly_like_the_reference() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	# Not the gendarme or the archer: their soldiers fall back beside the others.
	Fixture.install(
		["swordsman_front", "swordsman_back", "pikeman_front", "pikeman_back", "archer_back"]
	)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 21, Rect2(-900, -900, 1800, 1800))
	var kinds: Array[StringName] = [&"swordsman", &"pikeman", &"archer", &"gendarme"]
	for i in kinds.size():
		var x := -240.0 + 160.0 * i
		world.spawn_squad(kinds[i], 0, Vector2(x, -130), Vector2.DOWN)
		world.spawn_squad(kinds[kinds.size() - 1 - i], 1, Vector2(x, 130), Vector2.UP)
	world.set_team_advance(0, 0.0)
	var native := SoldierArt.new()
	var was := NativeBridge.enabled
	NativeBridge.enabled = false
	var reference := SoldierArt.new()
	NativeBridge.enabled = was
	tree.root.add_child(native)
	tree.root.add_child(reference)
	assert_true(native.is_native() and not reference.is_native())
	var arts: Array[SoldierArt] = [native, reference]
	var seen: Dictionary[String, int] = {}
	while world.tick < SimWorld.TICK_RATE * 20 and world.get_winner() == SimWorld.NO_WINNER:
		world.step()
		if world.tick % 45 == 0:
			_jump(world)
		elif world.tick % 2 == 1:
			native.prepare(world)
		# Part of the run also moves walkers in the shader (packed records).
		native._native.gpu_motion = (
			native._native.streaming and world.tick > SimWorld.TICK_RATE * 15
		)
		for art in arts:
			art.events(world.events, world.tick)
		# Two views of the field in turn: camera-only regroups between ticks too.
		var shift := 160.0 if world.tick % 3 == 0 else 0.0
		for f in 3:
			var shown := Rect2(-700 + shift * f, -700, 1300, 1400)
			for art in arts:
				art.render(world, 0.3 * f, shown, 0.007)
			if not _same(native, reference, world.tick):
				return
			_count(reference, seen)
	assert_true(native.is_native(), "no fallback to GDScript")
	for what: String in ["front", "back", "side", "climb front", "climb back"]:
		var times: int = seen.get(what, 0)
		assert_true(times > 0, "%s never drawn: %s" % [what, seen])
	native.free()
	reference.free()


## GPU motion packs walkers' records and skips their smoothing, so only the frame tiles
## compare there.
func _same(native: SoldierArt, reference: SoldierArt, tick: int) -> bool:
	var packed := native._native.gpu_motion
	if not packed and native.drawn != reference.drawn:
		fail("tick %d: soldiers drawn differ" % tick)
		return false
	for kind: StringName in reference._batches:
		var expected: SoldierArt.Batch = reference._batches[kind]
		var batch: SoldierArt.Batch = native._batches[kind]
		if (
			batch.count != expected.count
			or batch.ids != expected.ids
			or batch.views != expected.views
			or batch.frames != expected.frames
			or batch.facings != expected.facings
		):
			fail("tick %d batch %s: other sprites, views or frames" % [tick, kind])
			return false
		for i in expected.count:
			var at := i * SoldierArt.STRIDE
			var same := batch.buffer[at + 8] == expected.buffer[at + 8]
			if not packed:
				same = (
					batch.buffer.slice(at, at + SoldierArt.STRIDE)
					== expected.buffer.slice(at, at + SoldierArt.STRIDE)
				)
			if not same:
				fail("tick %d batch %s sprite %d: buffers differ" % [tick, kind, i])
				return false
	return true


func _count(art: SoldierArt, seen: Dictionary[String, int]) -> void:
	var names: Array[String] = ["side", "front", "back"]
	for batch: SoldierArt.Batch in art._batches.values():
		for i in batch.views.size():
			var view := batch.views[i]
			seen[names[view]] = seen.get(names[view], 0) + 1
			if view != SoldierViews.View.SIDE and art.crossing.climbing(batch.ids[i]):
				var what := "climb " + names[view]
				seen[what] = seen.get(what, 0) + 1


## What SiegeBattle.mount does to a squad: it moves in one tick, and the view draws its
## soldiers climbing.
func _jump(world: SimWorld) -> void:
	var squad := world.squads[(world.tick / 45) % world.squads.size()]
	for unit in squad.members:
		unit.pos = world.clamp_to_field(unit.pos + Vector2(0.0, 100.0))
		unit.prev_pos = unit.pos
		world.grid.move(unit)
