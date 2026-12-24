extends TestCase
## Published health, particle budgets, physical material and persistent local ground marks.

var _world: SimWorld
var _skin: StructureDebris


func before_each() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	_world = SimWorld.new(db, 123, BattleSetup.FIELD)
	_world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	_skin = StructureDebris.new()
	tree.root.add_child(_skin)


func after_each() -> void:
	_skin.queue_free()
	await frames(1)


func test_one_published_hit_not_one_per_frame_and_no_repair_or_reload_burst() -> void:
	var wall := _world.siege.fortress.segments[0]
	wall.hp -= 10
	_skin.collect(_world, Rect2())
	assert_eq(_skin._chips.size(), 0, "an already damaged save is a baseline")
	_world.tick += 1
	wall.hp -= 12
	var signature := _world.checksum()
	_skin.collect(_world, Rect2())
	var count := _skin._chips.size()
	assert_true(count > 0)
	assert_eq(_skin._marks.size(), 1)
	assert_eq(_world.checksum(), signature, "presentation cannot mutate battle")
	for i in 4:
		_skin.collect(_world, Rect2())
	assert_eq(_skin._chips.size(), count, "held/repeated frames cannot re-emit")
	_world.tick += 6
	wall.hp += 10
	_skin.collect(_world, Rect2())
	assert_eq(_skin._chips.size(), count, "repair cannot emit")
	_world.tick = 0
	_skin.collect(_world, Rect2())
	assert_true(_skin._chips.is_empty() and _skin._marks.is_empty(), "rewind clears old effects")


func test_destroyed_field_work_leaves_ground_mark_but_removal_of_healthy_work_does_not() -> void:
	var first := FieldWall.new(1, Vector2(800.0, 480.0), false, 120)
	var second := FieldWall.new(2, Vector2(800.0, 620.0), false, 120)
	_world.siege.works.walls.assign([first, second])
	_skin.collect(_world, Rect2())
	first.hp = 0
	_world.siege.works.walls.clear()
	_world.tick += 1
	_skin.collect(_world, Rect2())
	assert_eq(_skin._marks.size(), 1)
	assert_true(_skin._marks.has(first.get_instance_id()))
	assert_false(_skin._marks.has(second.get_instance_id()))
	var position_key := first.get_instance_id()
	var first_at := _skin._marks[position_key].at
	_skin.advance(10.0, true, Rect2())
	assert_true(not _skin._chips.is_empty(), "pause does not age effects")
	_skin.advance(10.0, false, Rect2())
	assert_true(_skin._chips.is_empty(), "all flying debris expires")
	assert_eq(_skin._marks[position_key].at, first_at, "settled mark stays anchored")


func test_church_glass_is_local_and_stone_does_not_emit_glass() -> void:
	var church := SiegeBuilding.new("cathedral", Vector2(930.0, 560.0), 150)
	_world.siege.works.buildings.append(church)
	_skin.collect(_world, Rect2())
	church.hp -= 65
	_world.tick += 1
	_skin.collect(_world, Rect2())
	assert_eq(_skin._watch.hits.size(), 1)
	if _skin._watch.hits.is_empty():
		return
	var hit := _skin._watch.hits[0]
	assert_eq(hit.surface, StructureDamageWatch.Surface.STONE_GLASS)
	assert_eq(hit.foot, BattleSpace.project(church.point))
	var glass := false
	for chip in _skin._chips:
		glass = glass or chip.row == 2
		assert_true(chip.stop.distance_to(hit.foot) <= StructureDebris.LAND_LIMIT)
		assert_eq(chip.point(chip.span), chip.stop)
	assert_true(glass)
	for i in 16:
		assert_true(StructureDebris.fragment_row(StructureDamageWatch.Surface.STONE, i) != 2)


func test_many_hits_limit_transient_work_and_cull_offscreen_but_keep_ground() -> void:
	for i in StructureDebris.MAX_MARKS + 20:
		var at := Vector2(440.0 + float(i * 8), 530.0)
		_world.siege.works.buildings.append(SiegeBuilding.new("house", at, 100))
	_skin.collect(_world, Rect2())
	for building in _world.siege.works.buildings:
		building.hp = 35
	_world.tick += 1
	_skin.collect(_world, Rect2(8000.0, 8000.0, 130.0, 130.0))
	assert_eq(_skin._chips.size(), 0, "skip offscreen animation")
	assert_eq(_skin._marks.size(), StructureDebris.MAX_MARKS)
	_world.tick += StructureDamageWatch.PULSE_TICKS
	for building in _world.siege.works.buildings:
		building.hp = 0
	_skin.collect(_world, Rect2())
	assert_true(_skin._chips.size() <= StructureDebris.MAX_CHIPS)
	assert_true(_skin._chips.size() <= StructureDebris.MAX_BURSTS_PER_TICK * 11)
	assert_eq(_skin._marks.size(), StructureDebris.MAX_MARKS)


func test_three_presets_have_distinct_counts_or_dust_and_same_seed() -> void:
	var hit := StructureDamageWatch.Hit.new()
	hit.seed = 123
	hit.surface = StructureDamageWatch.Surface.STONE_GLASS
	hit.away = Vector2.DOWN
	hit.height = 50.0
	hit.force = 1.0
	var counts := PackedInt32Array()
	for style: StructureDebris.Look in [
		StructureDebris.Look.CHIPS, StructureDebris.Look.FRACTURE, StructureDebris.Look.DUST
	]:
		counts.append(StructureDebris.count_for(style, hit.force, false))
		var first := StructureDebris.chip_for(hit, style, 0, 0.0)
		var same := StructureDebris.chip_for(hit, style, 0, 0.0)
		assert_eq(first.stop, same.stop)
		assert_eq(first.row, same.row)
		assert_true(first.stop.length() <= StructureDebris.LAND_LIMIT)
	assert_eq(counts, PackedInt32Array([6, 9, 7]))


func test_three_mixes_emit_only_their_own_material_and_match_marks() -> void:
	var kinds: Array[String] = ["smithy", "school", "cathedral", "quarry", "market"]
	var pairs: Array[Array] = [[0, 1], [1, 2], [0, 2], [0], [1]]
	for i in kinds.size():
		var surface := StructureDamageWatch.building_surface(kinds[i])
		assert_eq(int(surface), i)
		var expected: Array = pairs[i]
		var actual: Array[int] = []
		for j in 9:
			var row := StructureDebris.fragment_row(surface, j)
			assert_true(expected.has(row))
			if row not in actual:
				actual.append(row)
		assert_eq(actual.size(), expected.size())
		var mark := StructureDebris.mark_source(surface)
		assert_true(Rect2(0.0, 0.0, 192.0, 192.0).encloses(mark))
	assert_eq(
		StructureDamageWatch.building_surface("chapel"), StructureDamageWatch.Surface.STONE_GLASS
	)


func test_mix_runtime_uses_same_budget_and_slighter_wider_landing() -> void:
	var hit := StructureDamageWatch.Hit.new()
	hit.seed = 431
	hit.away = Vector2.DOWN
	hit.force = 0.8
	hit.height = 55.0
	hit.surface = StructureDamageWatch.Surface.TIMBER_GLASS
	var counts := StructureDebris.count_for(StructureDebris.Look.FRACTURE, hit.force, false)
	assert_eq(counts, 8)
	for i in counts:
		var chip := StructureDebris.chip_for(hit, StructureDebris.Look.FRACTURE, i, 0.0)
		assert_true(chip.row in [1, 2])
		var weight := StructureDebris._sample(hit.seed, i, 1)
		var side := StructureDebris._sample(hit.seed, i, 0)
		var pilot_radius := (
			Vector2((side - 0.5) * 55.0, 14.0 + 28.0 * weight + 6.0 * hit.force).length()
		)
		assert_true(absf(pilot_radius * 1.12 - chip.stop.length()) < 0.01)
		assert_true(chip.stop.length() <= StructureDebris.LAND_LIMIT)
	assert_eq(StructureDebris.MAX_CHIPS, 64)
	assert_eq(StructureDebris.MAX_MARKS, 96)


func test_off_clears_effects_and_first_enabled_snapshot_does_not_replay() -> void:
	var wall := _world.siege.fortress.segments[0]
	_skin.collect(_world, Rect2())
	_world.tick += 1
	wall.hp -= 10
	_skin.collect(_world, Rect2())
	assert_true(not _skin._chips.is_empty() and not _skin._marks.is_empty())
	_skin.set_level(0)
	assert_true(_skin._chips.is_empty() and _skin._marks.is_empty())
	var before := _world.checksum()
	_skin.collect(_world, Rect2())
	assert_eq(before, _world.checksum())
	_world.tick += 6
	wall.hp -= 10
	_skin.collect(_world, Rect2())
	assert_true(_skin._chips.is_empty() and _skin._marks.is_empty())
	assert_true(_skin._watch._snapshot.is_empty(), "off incurs no observer scan")
	_skin.set_level(2)
	_skin.collect(_world, Rect2())
	assert_true(_skin._chips.is_empty() and _skin._marks.is_empty())
	_world.tick += 6
	wall.hp -= 10
	_skin.collect(_world, Rect2())
	assert_true(not _skin._chips.is_empty() and not _skin._marks.is_empty())
	var anchor: Vector2 = _skin._marks[wall.get_instance_id()].at
	_skin.set_level(1)
	assert_true(_skin._chips.is_empty(), "quality downgrade clears previous transients")
	assert_eq(_skin._marks[wall.get_instance_id()].at, anchor)
	_skin.collect(_world, Rect2())
	assert_true(_skin._chips.is_empty(), "held frames do not replay on quality change")
	_skin.set_level(0)
	assert_true(_skin._marks.is_empty())
	_skin.set_level(8)
	assert_eq(_skin.level, 2)


func test_high_profile_bigger_debris_bounded_mixes_and_local_piles() -> void:
	var hit := StructureDamageWatch.Hit.new()
	hit.seed = 718
	hit.away = Vector2.DOWN
	hit.height = 50.0
	hit.force = 1.0
	hit.collapsed = true
	for material: StructureDamageWatch.Surface in [
		StructureDamageWatch.Surface.STONE_TIMBER,
		StructureDamageWatch.Surface.TIMBER_GLASS,
		StructureDamageWatch.Surface.STONE_GLASS
	]:
		hit.surface = material
		var normal_count := StructureDebris.count_for(StructureDebris.Look.FRACTURE, 1.0, true)
		var high_count := StructureDebris.count_for(StructureDebris.Look.FRACTURE, 1.0, true, 2)
		assert_eq(normal_count, 11)
		assert_eq(high_count, 17)
		for i in high_count:
			var normal := StructureDebris.chip_for(hit, StructureDebris.Look.FRACTURE, i, 0.0)
			var high := StructureDebris.chip_for(hit, StructureDebris.Look.FRACTURE, i, 0.0, 2)
			var again := StructureDebris.chip_for(hit, StructureDebris.Look.FRACTURE, i, 0.0, 2)
			assert_eq(high.row, normal.row)
			assert_eq(high.stop, again.stop)
			assert_eq(high.start, normal.start)
			assert_true(high.size > normal.size and high.bounce > normal.bounce)
			assert_true(absf(high.stop.length() - normal.stop.length() * 1.34) < 0.01)
			assert_true(high.stop.length() <= StructureDebris.HIGH_LAND_LIMIT)
		var base := StructureDebris.mark_box(Vector2.ZERO, 1.0)
		var rich := StructureDebris.mark_box(Vector2.ZERO, 1.0, 2)
		assert_true(rich.get_area() > base.get_area() * 1.7)
		assert_eq(base.get_center(), rich.get_center())
		var region := StructureDebris.mark_source(material, 2)
		assert_true(Rect2(0.0, 192.0, 192.0, 96.0).encloses(region))


func test_high_many_hits_capped_and_rewind_clears_without_repeat() -> void:
	_skin.set_level(2)
	for i in StructureDebris.MAX_MARKS + 20:
		var at := Vector2(440.0 + float(i * 8), 530.0)
		_world.siege.works.buildings.append(SiegeBuilding.new("school", at, 150))
	_skin.collect(_world, Rect2())
	for stage in 2:
		_world.tick += 6
		for building in _world.siege.works.buildings:
			building.hp -= 60
		_skin.collect(_world, Rect2())
		assert_true(_skin._chips.size() <= StructureDebris.HIGH_MAX_CHIPS)
		assert_eq(_skin._marks.size(), StructureDebris.MAX_MARKS)
	assert_true(_skin._chips.size() > StructureDebris.MAX_CHIPS)
	_world.tick = 0
	_skin.collect(_world, Rect2())
	assert_true(_skin._chips.is_empty() and _skin._marks.is_empty())
