extends TestCase
## The fallback has no say in health, gate state or paths through a breach.


func test_valid_damage_plate_and_real_breach_suppress_fallback() -> void:
	var old_cache := StructureDamageArt.active
	StructureDamageArt.active = StructureDamageArt.Cache.new()
	var block := SiegeSegment.new(1, Vector2(0, 64), 100, false)
	var expected := Vector2(12, 14)
	var key := "walls/test_size_checked"
	var image := Image.create_empty(12, 14, false, Image.FORMAT_RGBA8)
	var tex := ImageTexture.create_from_image(image)
	var path := StructureDamageArt.ROOT + key
	StructureDamageArt.active.textures[path + "_light.png"] = tex
	StructureDamageArt.active.textures[path + "_heavy.png"] = tex
	assert_eq(CastleArt.fallback_crack_marks(block, null), 0, "fully repaired is clean")
	block.hp = 60
	var light := StructureDamageArt.texture(key, StructureDamageArt.Stage.LIGHT, expected)
	assert_true(light != null, "same-size light plate")
	assert_eq(CastleArt.fallback_crack_marks(block, light), 0)
	assert_eq(CastleArt.fallback_crack_marks(block, null), 1)
	block.hp = 21
	var heavy := StructureDamageArt.texture(key, StructureDamageArt.Stage.HEAVY, expected)
	assert_true(heavy != null, "same-size heavy plate")
	assert_eq(CastleArt.fallback_crack_marks(block, heavy), 0)
	var wrong := StructureDamageArt.texture(key, StructureDamageArt.Stage.HEAVY, Vector2(14, 12))
	assert_eq(wrong, null, "a found texture of wrong size is not painted")
	assert_eq(CastleArt.fallback_crack_marks(block, wrong), 2)
	assert_eq(block.hp, 21)
	assert_false(block.passable())
	block.hp = 0
	assert_eq(CastleArt.fallback_crack_marks(block, null), 0, "authored/open breach stays clear")
	assert_true(block.passable())
	block.hp = block.max_hp
	assert_eq(CastleArt.fallback_crack_marks(block, null), 0)
	assert_false(block.passable())
	StructureDamageArt.active = old_cache


func test_fallback_is_short_reproducible_and_inside_its_module() -> void:
	for area: Rect2 in [Rect2(25, 30, 71, 54), Rect2(-45, 80, 44, 16), Rect2(60, -40, 16, 64)]:
		const HEIGHT := 80.0
		var min_at := BattleSpace.project(area.position, HEIGHT)
		var max_at := BattleSpace.project(area.end, HEIGHT)
		var walk := Rect2(min_at, max_at - min_at).grow(-1.0)
		for seed in range(32):
			for mark in range(2):
				var line := CastleDamageMarks.line_for(area, HEIGHT, seed, mark)
				assert_eq(line, CastleDamageMarks.line_for(area, HEIGHT, seed, mark))
				assert_eq(line.size(), 4)
				var length := 0.0
				for i in line.size():
					assert_true(walk.has_point(line[i]))
					if i > 0:
						length += line[i - 1].distance_to(line[i])
				assert_true(length > 0.0 and length < 14.0)
