extends TestCase
## The new outer plates are logical atlases, not replacement geometry. A section owns
## its existing screen area and only changes its art when it crosses an authored HP band.
const STAGE := StructureDamageArt.Stage
const SIZES := {
	1: Vector2(2560, 1832),
	2: Vector2(2560, 1824),
}


func before_each() -> void:
	StructureDamageArt.active = StructureDamageArt.Cache.new()


func after_each() -> void:
	CastleArt._castles.clear()
	StructureDamageArt.active = null


func test_crown_outer_atlas_and_stage_cache() -> void:
	_check_castle(1)


func test_star_outer_atlas_and_stage_cache() -> void:
	_check_castle(2)


func _check_castle(id: int) -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var bounds := db.siege.march_field(true, true)
	var world := SimWorld.new(db, 52, bounds)
	var siege := SiegeBattle.new(db.siege, bounds)
	world.siege = siege
	siege.fortress.reshape(db.siege, id)
	RingTurrets.install(siege, id)
	var wall := siege.fortress
	var art := CastleArt.of(wall)
	if art == null:
		fail("original whole castle is absent")
		return
	var size: Vector2 = SIZES[id]
	for sheet in art._sheets:
		assert_eq(sheet.get_size(), size, "original packed dimensions cannot shift")
	for damage: StructureDamageArt.Stage in [STAGE.LIGHT, STAGE.HEAVY]:
		var texture := StructureDamageArt.texture(art.wall_damage_key(), damage, size)
		assert_true(texture != null, "both exact-size painted outer stages must exist")
		if texture != null:
			assert_eq(texture.get_size(), size)
	var runs: Array[Array] = [[], [], [], []]
	for block in wall.segments:
		if not block.gate:
			runs[0].append(block)
	for block in wall.ring.pieces:
		if not block.gate:
			runs[wall.ring.run_of(block) + 1].append(block)
	for run in runs:
		assert_true(run.size() > 2, "all four walls have an interior module")
		if run.size() > 2:
			_stages(world, art, run[run.size() / 2] as SiegeSegment)
	for block in wall.segments:
		if block.gate:
			_stages(world, art, block)


func _stages(world: SimWorld, art: CastleArt, block: SiegeSegment) -> void:
	var full := block.max_hp
	var siege := world.siege
	var owned := art.areas(siege.fortress, block)
	var intact := FortressChunks.key(world)
	block.hp = full - 1
	var light := FortressChunks.key(world)
	assert_true(light != intact, "first hit changes the outer plate")
	block.hp = full * 3 / 5
	assert_eq(FortressChunks.key(world), light, "crossing the old two-thirds border keeps light")
	assert_eq(art.areas(siege.fortress, block), owned, "the plate keeps its owned rect")
	block.hp = full / 2
	var heavy := FortressChunks.key(world)
	assert_true(heavy != light, "half health changes the plate")
	block.hp = maxi(1, full / 5)
	assert_eq(FortressChunks.key(world), heavy, "crossing the old one-third border keeps heavy")
	block.hp = 0
	assert_true(FortressChunks.key(world) != heavy, "the breach uses its own picture")
	assert_true(block.passable(), "the painted gap is not an obstruction")
	assert_eq(art.areas(siege.fortress, block), owned)
	block.hp = full
	assert_eq(FortressChunks.key(world), intact, "repair returns the original picture")


func test_layered_pairs_compose_straight_alpha_and_hide_behind_wall() -> void:
	var actor := PackedByteArray([200, 20, 50, 255, 8, 10, 20, 255, 150, 10, 20, 255])
	var underlay := PackedByteArray([23, 180, 45, 255, 12, 45, 200, 255, 0, 0, 0, 0])
	var visibility := PackedByteArray([255, 0, 128])
	var result := CastleGatePairArt.compose(actor, underlay, visibility, 0)
	assert_eq(result.slice(0, 4), underlay.slice(0, 4))
	assert_eq(result.slice(4, 8), actor.slice(4, 8))
	assert_eq(result.slice(8, 12), PackedByteArray([150, 10, 20, 127]))


func test_crown_four_gate_pairs_and_mixed_damage() -> void:
	_gate_castle(1)


func test_star_four_gate_pairs_and_mixed_damage() -> void:
	_gate_castle(2)


func _gate_castle(id: int) -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var bounds := db.siege.march_field(true, true)
	var world := SimWorld.new(db, 193, bounds)
	var siege := SiegeBattle.new(db.siege, bounds)
	world.siege = siege
	siege.fortress.reshape(db.siege, id)
	RingTurrets.install(siege, id)
	var art := CastleArt.of(siege.fortress)
	assert_eq(art._gates.size(), 4, "each castle owns four real pairs")
	var atlas := CastleGatePairArt.sheet(id)
	assert_true(atlas != null)
	var modules: Array[SiegeSegment] = siege.fortress.segments.duplicate()
	modules.append_array(siege.fortress.ring.pieces)
	for name in art._gates:
		var pair := art._gates[name]
		assert_true(pair.layered)
		assert_true(pair.fits(atlas))
		# The original failing test used this exact containment assertion.
		assert_true(art._whole.encloses(pair.area), name)
		var near: SiegeTower
		var far: SiegeTower
		for row in siege.ring_turrets.plan:
			if row.pennon or CastleArt.tower_key(siege.fortress, row) != name:
				continue
			var center := siege.fortress.center(siege.fortress.segment(row.section))
			var tower := siege.ring_turrets.towers[row.phase]
			if row.ground.y > center.y:
				near = tower
			else:
				far = tower
		assert_true(near != null and far != null, name)
		if near == null or far == null:
			continue
		_pair_stage_key(world, near)
		_pair_stage_key(world, far)
		_gate_states(siege, art, name, pair, near, far, modules)


func _pair_stage_key(world: SimWorld, tower: SiegeTower) -> void:
	var full := tower.max_hp(world.siege.catalog)
	var pristine := FortressChunks.key(world)
	tower.hp = full - 1
	var light := FortressChunks.key(world)
	assert_true(light != pristine)
	tower.hp = full / 2
	var heavy := FortressChunks.key(world)
	assert_true(heavy != light)
	for hp: int in [full / 2 - 1, full / 5 + 1, maxi(1, full / 5)]:
		tower.hp = hp
		assert_eq(
			FortressChunks.key(world), heavy, "legacy fifth-HP thresholds do not redraw a pair"
		)
	tower.hp = 0
	assert_true(FortressChunks.key(world) != heavy)
	tower.hp = full
	assert_eq(FortressChunks.key(world), pristine)


func _gate_states(
	siege: SiegeBattle,
	art: CastleArt,
	name: String,
	pair: CastleGatePairArt.Pair,
	near: SiegeTower,
	far: SiegeTower,
	modules: Array[SiegeSegment]
) -> void:
	var n := near.max_hp(siege.catalog)
	var f := far.max_hp(siege.catalog)
	var nh: Array[int] = [n, n - 1, n / 2, 0]
	var fh: Array[int] = [f, f - 1, f / 2, 0]
	var owned: Array[Rect2] = [pair.area]
	for a in 4:
		for b in 4:
			near.hp = nh[a]
			far.hp = fh[b]
			var index := a * 4 + b
			assert_eq(CastleArt._gate_damage(siege, name), index)
			var patches: Array[CastleArt.TowerPatch] = []
			art._gate_patches(siege, owned, patches, "intact", true)
			assert_eq(patches.size(), int(index > 0))
			if index > 0 and not patches.is_empty():
				var expected := CastleGatePairArt.mixed_patch(
					art._shape_id, name, pair, "intact", index
				)
				assert_eq(patches[0].sheet, expected)
				assert_eq(patches[0].source, Rect2(Vector2.ZERO, pair.cells[index].size))
	# Each plate source is a different wall portrait, not an intact-wall overlay.
	for wall in CastleGatePairArt.WALLS:
		var zero := CastleGatePairArt.mixed_patch(art._shape_id, name, pair, wall, 0)
		var both := CastleGatePairArt.mixed_patch(art._shape_id, name, pair, wall, 15)
		assert_true(zero != null and both != null)
		assert_true(zero != both)
		assert_eq(CastleGatePairArt.mixed_patch(art._shape_id, name, pair, wall, 15), both)
	var touched := 0
	for module in modules:
		var boxes := art.areas(siege.fortress, module)
		if not CastleArt._paints(boxes, pair.area):
			continue
		touched += 1
		var full := module.hp
		for hp: int in [module.max_hp - 1, module.max_hp / 2, 0]:
			module.hp = hp
			var patches := art._module_tower_patches(siege, module, boxes)
			var matching := patches.filter(
				func(patch: CastleArt.TowerPatch) -> bool: return patch.area == pair.area
			)
			assert_eq(matching.size(), 1, "damaged adjacent masonry keeps independent towers")
			if hp == 0:
				assert_true(module.passable())
		module.hp = full
	assert_true(touched > 0)
	near.hp = n
	far.hp = f
