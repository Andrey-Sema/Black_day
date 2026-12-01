extends TestCase
## The C++ sprite kernels (NativeSprites: SoldierArt.glide and _regroup) draw exactly
## what the GDScript reference draws: the same feet, the same MultiMesh buffers, frame after
## frame, through a siege where squads climb onto the wall. Without the library there is
## nothing to compare.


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
