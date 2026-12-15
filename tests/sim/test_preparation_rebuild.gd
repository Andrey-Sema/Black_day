extends TestCase
## Preparation requests invalidate the world only when an order actually changed it.

const ACTION := SiegeCommand.Action


func _campaign() -> CampaignFlow:
	var flow := CampaignFlow.new()
	flow.db = GameDB.load_default(SimWorld.TICK_RATE)
	flow.state = CampaignState.start(flow.db, 1337, 1, 0)
	return flow


func _world(flow: CampaignFlow) -> SimWorld:
	return BattleSetup.from_replay(flow.db, CampaignBattle.scenario(flow.state, flow.db))


func test_repeated_refusals_keep_the_world_and_show_the_reason() -> void:
	var flow := _campaign()
	var world := _world(flow)
	var gold := flow.state.gold
	var requests := SiegeRequests.new()
	requests.placing.arm(ACTION.BUILD_BUILDING, &"house")
	for i in 3:
		assert_true(requests.place(world, BattleSpace.project(Vector2(50, 50))))
		assert_false(requests.flush(world, flow, true, Callable()))
		assert_false(flow.notice.is_empty())
		assert_eq(flow.state.gold, gold)
		assert_true(requests.placing.active)
		assert_true(requests.pending.is_empty())
	requests.pending.append(SiegeCommand.create(0, ACTION.DEMOLISH, -1, [], &""))
	assert_false(requests.flush(world, flow, true, Callable()))
	assert_false(flow.notice.is_empty())


func test_mixed_queue_preserves_success_and_still_executes_later_orders() -> void:
	var flow := _campaign()
	var world := _world(flow)
	var requests := SiegeRequests.new()
	requests.history = FrameHistory.new()
	requests.history.observe(0)
	var before := flow.state.building_count("house")
	var gold := flow.state.gold
	for point: Vector2 in [Vector2(50, 50), Vector2.INF, Vector2(50, 50)]:
		var command := SiegeCommand.create(0, ACTION.BUILD_BUILDING, 0, [], &"house")
		command.point = point
		requests.pending.append(command)
	assert_true(requests.flush(world, flow, true, Callable()))
	assert_false(flow.notice.is_empty())
	assert_eq(flow.state.building_count("house"), before + 1)
	assert_true(flow.state.gold < gold)
	assert_false(requests.flush(world, flow, true, Callable()))
	assert_empty(flow.state.audit())
	requests.history.observe(5000)
	var row: Dictionary = requests.history.snapshot(5000).partial
	var activity: Dictionary = row.activity
	assert_eq(activity, {"accepted": {"n": 1}, "rejected": {"n": 2}})


func test_a_paid_sale_needs_a_rebuild_despite_its_success_message() -> void:
	var flow := _campaign()
	var world := _world(flow)
	var tower: SiegeTower = world.siege.towers.values()[0]
	var requests := SiegeRequests.new()
	requests.placing.arm(ACTION.DEMOLISH, &"")
	assert_true(requests.place(world, MarchFortress.tower_foot(world.siege, tower.site)))
	var gold := flow.state.gold
	assert_true(requests.flush(world, flow, true, Callable()))
	assert_true(flow.notice.begins_with("Demolished"))
	assert_true(flow.state.gold > gold)


func test_reset_reuses_only_the_atlas_not_the_batch_or_material() -> void:
	var art := SoldierArt.new()
	tree.root.add_child(art)
	var old := art._batch(&"pikeman").node
	var texture := old.texture
	var material := old.material
	art.reset()
	var fresh := art._batch(&"pikeman").node
	assert_true(old.is_queued_for_deletion())
	assert_true(fresh != old)
	assert_true(fresh.material != material)
	assert_true(fresh.texture == texture)
	assert_true(art._batch(&"arquebusier").node.texture != texture)
	art.free()


func test_mount_waits_for_campaign_processing_and_never_rebuilds_twice() -> void:
	var flow := _campaign()
	var world := _world(flow)
	var requests := SiegeRequests.new()
	var squads := PackedInt32Array([world.supplies.deployment.values()[0]])
	var section := world.siege.fortress.gate_index + 4
	requests.pending.append(SiegeCommand.create(0, ACTION.MOUNT, section, squads))
	assert_false(requests.flush(world, flow, true, Callable()))
	assert_eq(flow.requests.size(), 1)
	assert_true(flow.process(world, null))
	assert_true(flow.requests.is_empty())


func test_unused_textures_are_released_after_first_regroup() -> void:
	var art := SoldierArt.new()
	tree.root.add_child(art)
	art._batch(&"pikeman")
	art.reset()
	var world := _world(_campaign())
	art.render(world, 0.0, world.bounds)
	assert_true(art._previous_atlases.is_empty())
	art.free()


func test_village_changes_reuse_scenery_without_leaking_old_houses_or_fire() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var wall := SiegeFortress.new(db.siege, db.siege.march_field())
	var view := Countryside.new()
	var scene := "white_mill"
	var moat := Vector4.ZERO
	var court := Vector2(700, 500)
	assert_true(view.set_scene(wall, "plain", scene, moat, court, Vector2i(1, 0)))
	var base := view._base
	var original := view.plan
	var count := original.items.size()
	var details := original.details.size()
	assert_false(view.set_scene(wall, "plain", scene, moat, court, Vector2i(1, 0)))
	var rebuilt := SiegeFortress.new(db.siege, db.siege.march_field())
	assert_true(view.set_scene(rebuilt, "plain", scene, moat, court, Vector2i(4, 1)))
	assert_true(view._base == base)
	assert_true(view.plan.village.plundered)
	assert_true(view.set_scene(rebuilt, "plain", scene, moat, court, Vector2i(1, 0)))
	assert_eq(view.plan.village.homes, original.village.homes)
	assert_false(view.plan.village.plundered)
	assert_eq(view.plan.items.size(), count)
	assert_eq(view.plan.details.size(), details)
	assert_true(view.set_scene(rebuilt, "plain", scene, Vector4(1, 2, 3, 4)))
	assert_true(view._base != base)
	view.clear()
	assert_true(view._base == null and view.plan == null)
	view.free()


func test_village_reuses_detail_draw_but_moves_and_clear_repaint_it() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var field := db.siege.march_field(true)
	var wall := SiegeFortress.new(db.siege, field)
	var view := Countryside.new()
	var draws: Array[int] = [0, 0]
	view._details.draw.connect(func() -> void: draws[0] += 1)
	view.draw.connect(func() -> void: draws[1] += 1)
	tree.root.add_child(view)
	var court := Vector2(700, 500)
	var scene := "raven_keep"
	var moat := Vector4.ZERO
	view.set_scene(wall, "plain", scene, moat, court, Vector2i(0, 0))
	await frames(2)
	var original := view.plan
	var before: Array[int] = draws.duplicate()
	assert_true(before[0] > 0 and before[1] > 0)
	wall = SiegeFortress.new(db.siege, field)
	assert_true(view.set_scene(wall, "plain", scene, moat, court, Vector2i(1, 0)))
	await frames(2)
	assert_true(draws[1] > before[1], "new houses need fresh draw commands")
	assert_eq(draws[0], before[0], "the same field and yard keep their detail canvas")
	assert_true(view.plan.details == original.details, "order and object identities are retained")
	assert_true(view.plan != original and view.plan.village != original.village)
	assert_true(view.life._plan == view.plan and view.villagers._places == view.plan.village)
	_check_against_fresh_yard(view, wall, scene, court)
	var base := view._base
	court += Vector2(350, 100)
	assert_true(view.set_scene(wall, "plain", scene, moat, court, Vector2i(1, 0)))
	await frames(2)
	assert_true(view._base == base and draws[0] > before[0])
	_check_against_fresh_yard(view, wall, scene, court)
	before = draws.duplicate()
	view.clear()
	assert_true(view.set_scene(wall, "plain", scene, moat, court, Vector2i(1, 0)))
	await frames(2)
	assert_true(view._base != base and draws[0] > before[0])
	_check_against_fresh_yard(view, wall, scene, court)
	view.free()


func _check_against_fresh_yard(
	view: Countryside, wall: SiegeFortress, scene: String, court: Vector2
) -> void:
	var fresh := Countryside.new()
	fresh.set_scene(wall, "plain", scene, Vector4.ZERO, court, Vector2i(1, 0))
	assert_eq(view.plan.parcels, fresh.plan.parcels)
	assert_eq(view.plan.kinds, fresh.plan.kinds)
	assert_eq(view.plan.village.homes, fresh.plan.village.homes)
	assert_eq(view.plan.herds, fresh.plan.herds)
	assert_true(_ordered(view.plan.details) == _ordered(fresh.plan.details))
	assert_true(_ordered(view.plan.items) == _ordered(fresh.plan.items))
	fresh.free()


func _ordered(items: Array[CountrysideLayout.Item]) -> Array:
	var rows := []
	for item in items:
		rows.append(
			[item.sheet, item.cell, item.foot, item.size, item.tint, item.life, item.anchor]
		)
	return rows
