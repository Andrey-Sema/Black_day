extends SceneTree
## godot --headless -s res://tools/bake_slice.gd

const COLUMNS: int = 6


func _initialize() -> void:
	call_deferred("_bake")


func _bake() -> void:
	for kind in SliceRig.KINDS:
		var rig := SliceRig.new()
		root.add_child(rig)
		if not rig.assemble(kind) or not _unit(rig):
			rig.free()
			quit(1)
			return
		rig.free()
	quit()


func _unit(rig: SliceRig) -> bool:
	var path := SliceRig.ROOT + rig.kind
	var source := Image.load_from_file(path + "_parts.png")
	var mask := Image.load_from_file(path + "_parts_mask.png")
	var size := Vector2i(SliceRig.point(rig.data["size"]))
	var sprites := Image.create_empty(
		size.x * COLUMNS, size.y * SliceRig.Pose.size(), false, Image.FORMAT_RGBA8
	)
	var colors := Image.create_empty(
		sprites.get_width(), sprites.get_height(), false, Image.FORMAT_RGBA8
	)
	for action in SliceRig.Pose.size():
		for frame in SliceRig.FRAMES:
			rig.pose(action, frame)
			var target := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
			var team := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
			for piece in rig.parts:
				_piece(rig, piece, source, mask, target, team)
			var offset := Vector2i(frame * size.x, action * size.y)
			var region := Rect2i(Vector2i.ZERO, size)
			sprites.blit_rect(target, region, offset)
			colors.blit_rect(team, region, offset)
			if action == 0 and frame == 0:
				if (
					target.save_png(path + "_ref.png") != OK
					or team.save_png(path + "_teammask.png") != OK
				):
					return false
	return (
		sprites.save_png(path + "_atlas.png") == OK
		and colors.save_png(path + "_atlas_mask.png") == OK
	)


func _piece(
	rig: SliceRig, piece: Dictionary, source: Image, mask: Image, target: Image, team: Image
) -> void:
	var bone: Bone2D = rig.bones[str(piece["id"])]
	var pivot := SliceRig.point(piece["pivot"])
	var rect := SliceRig.source_rect(piece["rect"])
	var transform := bone.transform
	transform = bone.get_global_transform() * Transform2D(0.0, -pivot)
	var inverse := transform.affine_inverse()
	var area := transform * Rect2(Vector2.ZERO, Vector2(rect.size))
	var low := Vector2i(area.position.floor()).clamp(Vector2i.ZERO, target.get_size())
	var high := Vector2i(area.end.ceil()).clamp(Vector2i.ZERO, target.get_size())
	for y in range(low.y, high.y):
		for x in range(low.x, high.x):
			var local := Vector2i((inverse * Vector2(x + 0.5, y + 0.5)).floor())
			if not Rect2i(Vector2i.ZERO, rect.size).has_point(local):
				continue
			var coord := rect.position + local
			var pixel := source.get_pixelv(coord)
			if pixel.a > 0.0:
				target.set_pixel(x, y, pixel)
				team.set_pixel(x, y, mask.get_pixelv(coord))
