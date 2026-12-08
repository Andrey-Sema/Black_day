extends SceneTree
## Pixel and instance-count check in a real Compatibility viewport.
## godot --rendering-method gl_compatibility -s res://tools/check_sprite_capacity.gd

const SIZE := Vector2i(1280, 720)
const VIEW := Rect2(Vector2.ZERO, Vector2(SIZE))
var _passes: bool = true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Sprite capacity pixel check needs a rendering display")
		quit(1)
		return
	if not NativeBridge.available() or not NativeBridge.enabled:
		push_error("Sprite capacity pixel check requires NativeSprites")
		quit(1)
		return
	var legacy_view := _viewport()
	var expanded_view := _viewport()
	var legacy := SoldierArt.new()
	var expanded := SoldierArt.new(SoldierArt.EXPERIMENT_LIMIT)
	legacy_view.add_child(legacy)
	expanded_view.add_child(expanded)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 17, VIEW)
	_add_soldiers(world, 1200)
	for alpha: float in [0.2, 0.6, 0.9]:
		await _check(
			legacy_view, expanded_view, legacy, expanded, world, alpha, Vector2i(1200, 1200)
		)
	_add_soldiers(world, 250)
	for i in 37:
		var def := db.get_unit(&"swordsman")
		world.corpses.append(SimCorpse.new(Vector2(120.0 + 20.0 * i, 125.0), def, 1, world.tick))
	world.tick += 1
	await _check(legacy_view, expanded_view, legacy, expanded, world, 0.4, Vector2i(1400, 1487))
	quit(int(not _passes))


func _viewport() -> SubViewport:
	var viewport := SubViewport.new()
	viewport.size = SIZE
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	return viewport


func _check(
	a: SubViewport,
	b: SubViewport,
	legacy: SoldierArt,
	expanded: SoldierArt,
	world: SimWorld,
	alpha: float,
	expected: Vector2i
) -> void:
	legacy.render(world, alpha, VIEW, 1.0 / 60.0)
	expanded.render(world, alpha, VIEW, 1.0 / 60.0)
	await RenderingServer.frame_post_draw
	var legacy_pixels := a.get_texture().get_image().get_data()
	var expanded_pixels := b.get_texture().get_image().get_data()
	var live_old := _drawn(legacy)
	var live_new := _drawn(expanded)
	var equal := legacy_pixels == expanded_pixels
	var aim := expected.x == expected.y
	_passes = (
		_passes
		and legacy.is_native()
		and expanded.is_native()
		and not legacy_pixels.is_empty()
		and not expanded_pixels.is_empty()
		and live_old == expected.x
		and live_new == expected.y
		and equal == aim
	)
	print("CAPACITY ", live_old, " -> ", live_new, " | pixel equality: ", equal)


func _drawn(art: SoldierArt) -> int:
	var count := 0
	for batch: SoldierArt.Batch in art._batches.values():
		count += batch.node.multimesh.visible_instance_count
	return count


func _add_soldiers(world: SimWorld, count: int) -> void:
	var left := count
	while left > 0:
		var idx := world.squads.size()
		var point := Vector2(75.0 + 62.0 * (idx % 18), 76.0 + 56.0 * (idx / 18))
		var squad := world.spawn_squad(&"swordsman", 0, point, Vector2.RIGHT, left)
		left -= squad.members.size()
