extends TestCase

const ART: String = "res://assets/art/"


func test_fortress_dimensions_and_anchor_metadata() -> void:
	_family("bld_wall_segment", 4, Vector2i(256, 640))
	_family("bld_gate", 5, Vector2i(384, 640))
	_family("bld_tower", 4, Vector2i(320, 900))
	_family("siege_ram", 4, Vector2i(480, 300))
	for id: String in ["bld_wall", "bld_gate", "bld_tower", "siege_ram"]:
		var data := _json(ART + "fortress/" + id + ".json")
		var size := SliceRig.point(data["size"])
		var foot := SliceRig.point(data["foot"])
		assert_true(foot.x == size.x * 0.5 and foot.y > 0.0 and foot.y <= size.y, id)
	var wall := _json(ART + "fortress/bld_wall.json")
	var gate := _json(ART + "fortress/bld_gate.json")
	assert_eq(wall["walk"], gate["walk"])


func test_cutouts_and_baked_frames_have_matching_alpha() -> void:
	for kind in SliceRig.KINDS:
		var path := SliceRig.ROOT + kind
		var json := _json(path + "_parts.json")
		var size := Vector2i(SliceRig.point(json["size"]))
		var atlas := _image(path + "_atlas.png")
		var mask := _image(path + "_atlas_mask.png")
		var parts := _image(path + "_parts.png")
		var expected := Vector2i(size.x * SliceRig.FRAMES, size.y * SliceRig.Pose.size())
		assert_eq(atlas.get_size(), expected)
		assert_eq(mask.get_size(), expected)
		var used := {}
		var entries: Array = json["pieces"]
		for piece: Dictionary in entries:
			var rect := SliceRig.source_rect(piece["rect"])
			var pivot := SliceRig.point(piece["pivot"])
			var parent := str(piece["parent"])
			assert_true(parent.is_empty() or used.has(parent))
			assert_true(Rect2i(Vector2i.ZERO, parts.get_size()).encloses(rect))
			assert_true(Rect2(Vector2.ZERO, Vector2(rect.size)).has_point(pivot))
			used[str(piece["id"])] = true
		for pose in SliceRig.Pose.size():
			var clip := Rect2i(Vector2i(0, pose * size.y), size)
			var frame := atlas.get_region(clip)
			assert_true(frame.get_used_rect().size.y > 30)
			assert_eq(frame.get_pixel(0, 0).a, 0.0)
			var team := mask.get_region(clip)
			assert_eq(frame.get_used_rect(), team.get_used_rect(), kind)
		var reference := _image(path + "_ref.png")
		assert_eq(reference.get_data(), atlas.get_region(Rect2i(Vector2i.ZERO, size)).get_data())


func _family(prefix: String, count: int, expected: Vector2i) -> void:
	for i in count:
		var asset := _image(ART + "fortress/%s_%d.png" % [prefix, i])
		assert_eq(asset.get_size(), expected, prefix)
		assert_eq(asset.get_pixel(0, 0).a, 0.0, "transparent corner")
		assert_true(asset.get_used_rect().size.x > expected.x / 2)


static func _image(path: String) -> Image:
	var asset := load(path) as Texture2D
	return asset.get_image()


static func _json(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path)) as Dictionary


func test_new_sprite_atlases_have_eight_distinct_transparent_frames() -> void:
	_strip(ART + "vfx/fx_arquebus_muzzle.png", Vector2i(128, 128))
	_strip(ART + "vfx/fx_siege_ram_flame.png", Vector2i(128, 128))
	_strip(ART + "fortress/siege_ram_crew.png", Vector2i(256, 64))
	assert_eq(SiegeEffects.muzzle_index(0.0), 0)
	assert_eq(SiegeEffects.muzzle_index(0.06), 1)
	assert_eq(SiegeEffects.muzzle_index(SiegeEffects.FLASH_TIME), 2)
	assert_eq(SiegeEffects.muzzle_index(SiegeEffects.MUZZLE_LIFETIME), 7)


func test_flyers_have_distinct_silhouettes_at_32_pixels() -> void:
	var shapes: Array[Image] = []
	for path: String in ["harpy", "wyvern", "dragon"]:
		var sprite := _image(ART + "units/unit_%s_ref.png" % path)
		assert_true(sprite.get_size().x >= 256)
		var padding := Rect2i(Vector2i(2, 2), sprite.get_size() - Vector2i(4, 4))
		assert_true(padding.encloses(sprite.get_used_rect()), path)
		sprite.resize(32, 32, Image.INTERPOLATE_LANCZOS)
		for other in shapes:
			var different := 0
			for y in 32:
				for x in 32:
					var first := sprite.get_pixel(x, y).a >= 0.5
					var second := other.get_pixel(x, y).a >= 0.5
					different += int(first != second)
			assert_true(different >= 108, path)
		shapes.append(sprite)


func _strip(path: String, cell: Vector2i) -> void:
	var atlas := _image(path)
	assert_eq(atlas.get_size(), Vector2i(cell.x * SiegeEffects.FRAMES, cell.y))
	var seen: Array[PackedByteArray] = []
	for i in SiegeEffects.FRAMES:
		var frame := atlas.get_region(Rect2i(Vector2i(i * cell.x, 0), cell))
		assert_eq(frame.get_pixel(0, 0).a, 0.0)
		assert_true(frame.get_used_rect().has_area())
		var bytes := frame.get_data()
		assert_true(not seen.has(bytes), path)
		seen.append(bytes)
