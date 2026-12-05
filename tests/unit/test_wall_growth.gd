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


func test_long_runs_mix_bare_stone_and_two_layouts() -> void:
	var worn: Array[int] = [0, 0, 0]
	for i in 200:
		worn[WallGrowth.dress(1, Vector2(900.0, 64.0 * i)) + 1] += 1
	assert_true(worn[0] > 20 and worn[0] < 100, "bare %d of 200" % worn[0])
	assert_true(worn[1] > 30 and worn[2] > 30, "layouts %d and %d" % [worn[1], worn[2]])
	assert_eq(WallGrowth.dress(0, Vector2.ZERO), -1)
	var runs: Array[Texture2D] = [
		MarchFortress.ATLAS, MarchFortress.RING_CURTAIN, MarchFortress.RING_SIDE_64
	]
	for atlas in runs:
		for look in range(1, WallGrowth.LOOKS):
			var second := WallGrowth.sheet(atlas, look, 1)
			assert_true(second != null and second != WallGrowth.sheet(atlas, look), "no b layout")
	assert_true(
		(
			WallGrowth.sheet(MarchFortress.RING_FRONT_64, 2, 1)
			!= WallGrowth.sheet(MarchFortress.RING_FRONT_64, 2)
		)
	)
	# Atlases of single pieces have one layout: the second falls back to it.
	assert_eq(
		WallGrowth.sheet(MarchFortress.GATEHOUSE, 1, 1),
		WallGrowth.sheet(MarchFortress.GATEHOUSE, 1)
	)
