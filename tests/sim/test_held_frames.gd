extends TestCase
## Frames that skip the world while the background job runs (BattleSession._hold_frame) still
## move what was copied at the last tick: soldiers (SoldierArt.glide), marks, arrows and
## flyers (BattleSnapshot, BattleFeedback.hold). Nothing they draw may come from the world,
## which the job is writing meanwhile.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_soldiers_glide_from_their_copy_while_the_world_changes() -> void:
	var world := BattleSetup.open_field(db, 7, {&"pikeman": 3, &"archer": 2}, {&"swordsman": 3})
	for i in 30:
		world.step()
	var art := SoldierArt.new()
	tree.root.add_child(art)
	var view := Rect2(-2000, -2000, 8000, 6000)
	art.glide(0.5)  # nothing grouped yet: draws nothing, reads nothing
	assert_true(art.drawn.is_empty())
	art.render(world, 0.0, view)
	var ends: Dictionary[int, Vector2] = {}
	var moving := 0
	for unit in world.units:
		ends[unit.id] = BattleSpace.project(unit.pos, unit.z)
		if unit.pos.distance_to(unit.prev_pos) > 0.1:
			moving += 1
	assert_true(moving > 0, "the armies are marching")
	# What the background job would do meanwhile: move and even replace every soldier.
	for unit in world.units:
		unit.pos += Vector2(500.0, 500.0)
		unit.prev_pos = unit.pos
	world.units.clear()
	art.glide(1.0)
	assert_eq(art.drawn.size(), ends.size(), "every soldier is still drawn")
	for id: int in ends:
		assert_true(art.drawn[id].distance_to(ends[id]) < 0.01, "soldier %d ends its step" % id)
	art.queue_free()
	await frames(1)


func test_snapshot_copies_what_the_simulation_changes_later() -> void:
	var world := BattleSetup.open_field(db, 3, {&"archer": 3}, {&"swordsman": 2})
	Combat.fire(world, world.squads[0].members[0], world.squads[1].members[0])
	assert_false(world.projectiles.active.is_empty(), "an arrow in flight")
	var hurt := world.units[world.units.size() - 1]
	hurt.hp = hurt.def.max_hp / 2
	var far := world.units[0]
	var everywhere := Rect2(-100000, -100000, 200000, 200000)
	var snapshot := BattleSnapshot.new()
	assert_true(snapshot.stale(world.tick, everywhere))
	snapshot.capture(world, everywhere)
	assert_false(snapshot.stale(world.tick, everywhere))
	assert_true(snapshot.stale(world.tick + 1, everywhere), "a new tick needs a new copy")
	assert_eq(snapshot.ids.size(), world.units.size())
	var index := snapshot.ids.find(hurt.id)
	assert_near(snapshot.health[index], 0.5, 0.02, "health share")
	assert_eq(snapshot.health[snapshot.ids.find(far.id)], 1.0, "unhurt: no bar")
	var arrow := world.projectiles.active[0]
	var copy := snapshot.arrows[0]
	assert_eq(snapshot.arrow_count, world.projectiles.active.size())
	var landing := copy.position_at(float(arrow.arrive_tick))
	assert_eq(landing, arrow.target)
	arrow.reset()  # the pool recycles it for another shot
	assert_eq(copy.position_at(float(copy.arrive_tick)), landing, "the copy keeps its flight")
	var stood := BattleSpace.project(far.pos, far.z)
	far.pos += Vector2(300.0, 0.0)
	assert_eq(snapshot.mark_position(snapshot.ids.find(far.id), 1.0), stood, "a copied position")
	var narrow := Rect2(BattleSpace.project(far.pos) - Vector2(5, 5), Vector2(10, 10))
	snapshot.capture(world, narrow)
	assert_eq(snapshot.ids, PackedInt32Array([far.id]), "marks only around the view")


func test_held_frames_run_on_to_the_end_of_the_step() -> void:
	var ticker := FixedTicker.new(SimWorld.TICK_RATE)
	var frame := 1.0 / 60.0
	assert_near(BattleSession.held_alpha(0.2, ticker, frame), 0.2 + 20.0 / 60.0, 0.0001)
	assert_eq(BattleSession.held_alpha(0.9, ticker, frame), 1.0, "and wait there")
	ticker.time_scale = 3.0
	assert_eq(BattleSession.held_alpha(0.2, ticker, frame), 1.0)
	ticker.paused = true
	assert_eq(BattleSession.held_alpha(0.2, ticker, frame), 0.2, "paused: still")


func test_feedback_draws_held_frames_from_the_snapshot() -> void:
	var world := BattleSetup.open_field(db, 3, {&"archer": 3}, {&"swordsman": 2})
	for i in 80:
		world.step()
	var camera := BattleCamera.new()
	camera.field = Rect2(-4000, -4000, 8000, 8000)
	var art := SoldierArt.new()
	var feedback := BattleFeedback.new()
	feedback.soldiers = art
	tree.root.add_child(camera)
	tree.root.add_child(art)
	tree.root.add_child(feedback)
	camera.make_current()
	var ticker := FixedTicker.new(SimWorld.TICK_RATE)
	var selection := Selection.new(0)
	selection.select_ids(PackedInt32Array([world.squads[0].id]))
	art.render(world, 0.0, camera.visible_area())
	feedback.update(world, selection, ticker, camera, 0.016)
	await frames(1)
	var marks := feedback._snapshot.ids.size()
	assert_true(marks > 0, "marks taken")
	# Held frames: the world changes under them, they draw only from the copies.
	world.units.clear()
	world.projectiles.active.clear()
	art.glide(0.6, 0.016)
	feedback.hold(0.6, ticker, camera, 0.016)
	await frames(1)
	art.glide(1.0, 0.016)
	feedback.hold(1.0, ticker, camera, 0.016)
	await frames(1)
	assert_eq(feedback._snapshot.ids.size(), marks)
	feedback.queue_free()
	art.queue_free()
	camera.queue_free()
	await frames(1)
