extends TestCase

const ATLASES: Array[Texture2D] = [
	MarchFortress.ATLAS,
	MarchFortress.GATEHOUSE,
	MarchFortress.RING_CURTAIN,
	MarchFortress.RING_SIDE_64,
	MarchFortress.RING_FRONT_64,
	MarchFortress.RING_REAR_GATEHOUSE,
	MarchFortress.RING_FRONT_GATE_64,
	MarchFortress.RING_REAR_GATE_64,
	MarchFortress.RING_CORNERS,
]


func test_every_ring_atlas_has_both_looks_baked_to_its_size() -> void:
	for atlas in ATLASES:
		for look in range(1, WallGrowth.LOOKS):
			var sheet := WallGrowth.sheet(atlas, look)
			assert_true(sheet != null, "no growth %d for %s" % [look, atlas.resource_path])
			if sheet != null:
				assert_eq(sheet.get_size(), atlas.get_size(), atlas.resource_path)
		assert_true(WallGrowth.sheet(atlas, 0) == null, "bare stone has no sheet")


func test_growth_stays_on_the_masonry_of_its_cell() -> void:
	# Leaves grow on stone the camera sees: no growth where the cell has no masonry at all.
	var atlas := MarchFortress.RING_CURTAIN
	var stone := atlas.get_image()
	var growth := WallGrowth.sheet(atlas, 2).get_image()
	var cell := Vector2i(MarchFortress.CELL * 2.0)
	for index in 3:
		var rect := Rect2i(Vector2i(index % 4, index / 4) * cell, cell)
		var under := stone.get_region(rect).get_used_rect().grow(8)
		var leaves := growth.get_region(rect).get_used_rect()
		assert_true(leaves.has_area(), "no growth in cell %d" % index)
		assert_true(under.encloses(leaves), "growth off the wall in cell %d" % index)


## A module is one sprite: the stone with its growth laid over it, as the growth drawn over the
## stone would show; made once.
func test_dressed_atlas_is_the_stone_under_its_growth() -> void:
	var atlas := MarchFortress.RING_CURTAIN
	assert_true(WallGrowth.dressed(atlas, 0) == atlas, "bare stone: the atlas itself")
	var dressed := WallGrowth.dressed(atlas, 2, 1)
	assert_true(dressed != atlas, "a look dresses the stone")
	WallGrowth.keep_only(2)
	dressed = WallGrowth.dressed(atlas, 2, 1)
	WallGrowth.keep_only(2)
	assert_true(WallGrowth.dressed(atlas, 2, 1) == dressed, "made once")
	assert_eq(dressed.get_width(), atlas.get_width())
	assert_eq(
		dressed.get_height(), atlas.get_height() + WallGrowth.SEAM_ROWS, "a strip for the seams"
	)
	var stone := atlas.get_image()
	stone.convert(Image.FORMAT_RGBA8)
	var growth := WallGrowth.sheet(atlas, 2, 1).get_image()
	growth.convert(Image.FORMAT_RGBA8)
	var both := dressed.get_image()
	var leaves := growth.get_used_rect()
	var checked := 0
	for y in range(leaves.position.y, leaves.end.y, 37):
		for x in range(leaves.position.x, leaves.end.x, 41):
			var over := growth.get_pixel(x, y)
			var want := stone.get_pixel(x, y).blend(over)
			var got := both.get_pixel(x, y)
			# Colour where nothing shows does not count: compare premultiplied.
			var off := Vector4(got.r * got.a, got.g * got.a, got.b * got.a, got.a)
			off -= Vector4(want.r * want.a, want.g * want.a, want.b * want.a, want.a)
			assert_true(_largest(off) < 2.5 / 255.0, "%d, %d: %s" % [x, y, off])
			checked += int(over.a > 0.0)
	assert_true(checked > 50, "the growth was sampled: %d" % checked)


func _largest(off: Vector4) -> float:
	var most := off.abs()
	return maxf(maxf(most.x, most.y), maxf(most.z, most.w))


func test_a_battle_keeps_its_look_and_looks_vary_between_battles() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var seen := {}
	for seed in 12:
		var world := SimWorld.new(db, seed, Rect2(0, 0, 100, 100))
		var look := WallGrowth.look_of(world)
		assert_true(look >= 0 and look < WallGrowth.LOOKS)
		assert_eq(WallGrowth.look_of(world), look)
		seen[look] = true
	assert_eq(seen.size(), WallGrowth.LOOKS, "twelve battles should show every look")


func test_a_run_wears_its_strip_module_by_module() -> void:
	# Consecutive modules wear consecutive pieces of the strip, wrapping round: the growth
	# carries on over every joint (no clump cut straight where the next module starts).
	for i in 12:
		var spot := Vector2(64.0 * i + 32.0, 900.0)
		assert_eq(WallGrowth.dress(2, spot, 64.0), i % WallGrowth.RUN)
	assert_eq(WallGrowth.dress(0, Vector2.ZERO, 64.0), -1)
	var runs: Array[Texture2D] = [
		MarchFortress.ATLAS,
		MarchFortress.RING_CURTAIN,
		MarchFortress.RING_SIDE_64,
		MarchFortress.RING_FRONT_64,
	]
	for atlas in runs:
		for look in range(1, WallGrowth.LOOKS):
			var seen := {}
			for piece in WallGrowth.RUN:
				var sheet := WallGrowth.sheet(atlas, look, piece)
				assert_true(sheet != null, "%s %d %d" % [atlas.resource_path, look, piece])
				seen[sheet] = true
			assert_eq(seen.size(), WallGrowth.RUN, "a piece of the strip is missing")
	# Gates and corners stand alone: one layout, thinning out before their ends.
	assert_eq(
		WallGrowth.sheet(MarchFortress.GATEHOUSE, 1, 1),
		WallGrowth.sheet(MarchFortress.GATEHOUSE, 1)
	)


## Every look kept from an earlier battle held about 190 MB of video memory for good.
func test_a_battle_lets_go_of_the_look_of_the_last_one() -> void:
	WallGrowth.keep_only(1)
	var old: WeakRef = weakref(WallGrowth.dressed(MarchFortress.GATEHOUSE, 1))
	assert_true(old.get_ref() != null)
	WallGrowth.keep_only(2)
	assert_true(old.get_ref() == null, "the old look is freed")
	WallGrowth.keep_only(-1)
