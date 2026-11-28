extends SceneTree
## Graphical checks for atlas playback and renderer capacity at a 1920 × 1080 viewport.

const Gallery := preload("res://scenes/dev/army_art_acceptance.gd")
const VIEW := Rect2(0, 0, 1200, 1080)

var _output: String = "user://army-art-proof"
var _failed: bool = false
var _capture_frames: bool = false


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--art-output="):
			_output = arg.trim_prefix("--art-output=")
		elif arg == "--capture-frames":
			_capture_frames = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_output))
	call_deferred("_verify")


func _verify() -> void:
	var scene := preload("res://scenes/dev/army_art_acceptance.tscn").instantiate() as Gallery
	root.add_child(scene)
	scene.set_process(false)
	var layer: SoldierArt = scene.get("_layer")
	for page in scene.page_count():
		scene.set_page(page)
		await _verify_page(scene, layer, page)
	if _capture_frames:
		await _animation(scene)
	scene.set_page(0)
	layer.scale = Vector2.ONE
	await _verify_many_instances(layer)
	if not _failed:
		print(
			(
				"Graphical verification passed for %d atlas types and 600 live sprites."
				% ArmySpriteCatalog.KINDS.size()
			)
		)
	quit(1 if _failed else 0)


func _verify_page(scene: ArmyArtAcceptance, layer: SoldierArt, page: int) -> void:
	var count := scene.page_kinds().size()
	print("Gallery page %d: %d units" % [page + 1, count])
	layer.visible = false
	var empty := await _snapshot()
	layer.visible = true
	var idle := await _pose_image(scene, SliceRig.Pose.IDLE, 0)
	idle.save_png(_output.path_join("page_%d.png" % (page + 1)))
	if page == 0:
		_verify_orientation(empty, idle)
		_verify_shadow_direction(empty, idle)
	verify_tiles(empty, idle, count, "visible atlas count")
	var walk := await _pose_image(scene, SliceRig.Pose.WALK, 4)
	verify_tiles(idle, walk, count, "walk poses")
	var mounted := 0
	for kind in scene.page_kinds():
		mounted += int(kind in ArmySpriteCatalog.CAVALRY)
	scene.show_pose(SliceRig.Pose.WALK, 4, true)
	var gallop := await _snapshot()
	verify_tiles(walk, gallop, mounted, "mounted gallop poses")
	var ready := await _pose_image(scene, SliceRig.Pose.READY, 0)
	verify_tiles(idle, ready, count, "ready poses")
	await _verify_reload(scene)
	var attack := await _pose_image(scene, SliceRig.Pose.ATTACK, 5)
	attack.save_png(_output.path_join("page_%d_attack.png" % (page + 1)))
	verify_tiles(walk, attack, count, "attack poses")
	var hit := await _pose_image(scene, SliceRig.Pose.HIT, 3)
	verify_tiles(attack, hit, count, "hit poses")
	var death := await _pose_image(scene, SliceRig.Pose.DEATH, 9)
	verify_tiles(hit, death, count, "death poses")
	layer.palettes(0, 1, true)
	var palette := await _pose_image(scene, SliceRig.Pose.IDLE, 0)
	verify_tiles(idle, palette, count, "accessible palette")
	layer.palettes(0, 1)


func _pose_image(scene: ArmyArtAcceptance, pose: SliceRig.Pose, tick: int) -> Image:
	scene.show_pose(pose, tick)
	return await _snapshot()


func _snapshot() -> Image:
	await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func verify_tiles(before: Image, after: Image, expected: int, label: String) -> void:
	var changed := 0
	for i in ArmyArtAcceptance.PAGE_SIZE:
		var clip := Rect2i(54 + i % 6 * 304, 85 + (i / 6) * 185, 286, 123)
		if before.get_region(clip).get_data() != after.get_region(clip).get_data():
			changed += 1
	_check(changed == expected, "%s: %d/%d" % [label, changed, expected])
	print(label, ": ", changed, "/", expected)


func _verify_reload(scene: ArmyArtAcceptance) -> void:
	scene.show_pose(SliceRig.Pose.IDLE, 21)
	await process_frame
	await RenderingServer.frame_post_draw
	var idle := root.get_texture().get_image()
	scene.show_pose(SliceRig.Pose.RELOAD, 45)
	await process_frame
	await RenderingServer.frame_post_draw
	var reload := root.get_texture().get_image()
	var ranged := 0
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for kind in scene.page_kinds():
		ranged += int(db.get_unit(kind).is_ranged())
	verify_tiles(idle, reload, ranged, "ranged reload poses")


func _verify_many_instances(layer: SoldierArt) -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 666, Rect2(0, 0, 1920, 2160))
	var index := 0
	var other_types := ArmySpriteCatalog.KINDS.size() - 1
	var base := 540 / other_types
	var remainder := 540 % other_types
	for kind: StringName in ArmySpriteCatalog.KINDS:
		var count := 60 if index == 0 else base + int(index <= remainder)
		for i in count:
			var foot := Vector2(
				48 + index % 6 * 145 + (i % 5) * 13, 64.0 + (index / 6) * 100 + (i / 5) * 15
			)
			var at := BattleSpace.PROJECTION.affine_inverse() * foot
			var team := i % 2
			world.spawn_squad(kind, team, at, Vector2.RIGHT if team == 0 else Vector2.LEFT, 1)
		index += 1
	layer.render(world, 1.0, VIEW)
	_check(
		_visible(layer) == 600,
		(
			"Expected 600 visible instances, got %d for %d units."
			% [_visible(layer), world.units.size()]
		)
	)
	await process_frame
	await RenderingServer.frame_post_draw
	# Growing the first batch past its initial capacity must still allow clean culling.
	layer.render(world, 1.0, Rect2(9000, 9000, 100, 100))
	_check(_visible(layer) == 0, "Off-camera sprites remain visible.")
	layer.render(world, 1.0, VIEW)
	_check(_visible(layer) == 600, "The return restored %d of 600 sprites." % _visible(layer))
	layer.reset()
	_check(_visible(layer) == 0, "A previous battle left visible sprites.")


func _visible(layer: SoldierArt) -> int:
	var amount := 0
	for child in layer.get_children():
		var batch := child as MultiMeshInstance2D
		if batch != null and batch.visible:
			amount += batch.multimesh.visible_instance_count
	return amount


func _verify_orientation(empty: Image, shown: Image) -> void:
	# The first militia faces right at idle tick zero. Check its drawn coverage against the PNG.
	var atlas := ArmySpriteCatalog.texture(&"militia", false).get_image()
	var cell := Vector2i(ArmySpriteCatalog.CELL)
	var scale := ArmyArtAcceptance.ZOOM * ArmySpriteCatalog.SCALE
	var pixels := Rect2(
		Vector2(54 + 68, 83 + 107) - ArmySpriteCatalog.FOOT * scale, ArmySpriteCatalog.CELL * scale
	)
	var matches := 0
	var combined := 0
	for y in range(floori(pixels.position.y), ceili(pixels.end.y)):
		for x in range(floori(pixels.position.x), ceili(pixels.end.x)):
			var sample := (Vector2(x + 0.5, y + 0.5) - pixels.position) / scale
			var texel := Vector2i(floori(sample.x), floori(sample.y))
			if not Rect2i(Vector2i.ZERO, cell).has_point(texel):
				continue
			var source := atlas.get_pixelv(texel).a >= 0.55
			var before := empty.get_pixel(x, y)
			var after := shown.get_pixel(x, y)
			var distance := absf(before.r - after.r) + absf(before.g - after.g)
			distance += absf(before.b - after.b)
			var rendered := distance > 0.11
			matches += int(source and rendered)
			combined += int(source or rendered)
	var score := float(matches) / maxi(combined, 1)
	_check(score >= 0.79, "Atlas coordinates or foot anchor do not match (%.2f)." % score)
	print("Upright idle frame coverage: %.0f%%" % (score * 100.0))


func _verify_shadow_direction(empty: Image, shown: Image) -> void:
	for foot_x: int in [54 + 68, 54 + 68 + 140]:
		var right := Vector2i(foot_x + 15, 83 + 107 + 4)
		var left := Vector2i(foot_x - 15, right.y)
		var shade_right := (
			empty.get_pixelv(right).get_luminance() - shown.get_pixelv(right).get_luminance()
		)
		var shade_left := (
			empty.get_pixelv(left).get_luminance() - shown.get_pixelv(left).get_luminance()
		)
		_check(shade_right > 0.018, "Missing foot shadow at %s" % right)
		_check(
			shade_right > shade_left + 0.01, "Cast shadow mirrored with the soldier at %s" % right
		)


func _animation(scene: ArmyArtAcceptance) -> void:
	var folder := _output.path_join("frames")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	var next := 0
	for pose: SliceRig.Pose in [SliceRig.Pose.WALK, SliceRig.Pose.ATTACK, SliceRig.Pose.DEATH]:
		for i in 8:
			scene.show_pose(pose, i * 2)
			await process_frame
			await RenderingServer.frame_post_draw
			var file := folder.path_join("%02d.png" % next)
			root.get_texture().get_image().save_png(file)
			next += 1


func _check(condition: bool, explanation: String) -> void:
	if not condition:
		push_error(explanation)
		_failed = true
