extends TestCase
## A packet's row count is not proof that each physical installation was accounted for.

const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Field = preload("res://src/sim/siege/siege_session_field.gd")
var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func _world() -> SimWorld:
	var state := StoryProfile.new().prepare(db, "raven_keep")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	world.siege.build_trap(0, &"stakes")
	world.siege.build_trap(1, &"stakes")
	return world


func _receipt(world: SimWorld) -> Dictionary:
	var siege := world.siege
	var walls := PackedInt64Array()
	for row: SiegeSegment in siege.fortress.segments + siege.fortress.ring.pieces:
		walls.append(row.hp)
	var towers := PackedInt64Array()
	for t: SiegeTower in siege.ring_turrets.towers + siege.works.towers:
		towers.append_array(PackedInt64Array([t.site, t.hp, t.aim]))
	for t: SiegeTower in siege.towers.values():
		towers.append_array(PackedInt64Array([t.site, t.hp, t.aim]))
	var traps := PackedInt64Array()
	for id: int in siege.traps:
		var trap: SiegeTrap = siege.traps[id]
		traps.append_array(PackedInt64Array([id, trap.hp]))
	for i in siege.works.traps.size():
		traps.append_array(
			PackedInt64Array([SiegeSession.Towers.FIELD_TRAP + i, siege.works.traps[i].hp])
		)
	var field := PackedInt64Array()
	for wall: FieldWall in siege.works.walls:
		field.append_array(PackedInt64Array([wall.id, wall.hp]))
	return {
		"keep_hp": siege.keep.hp,
		"keep_max_hp": siege.keep.max_hp,
		"walls": walls,
		"towers": towers,
		"traps": traps,
		"field_walls": field,
		"warehouse": siege.powder_hp,
	}


func test_receipt_rejects_duplicate_towers_even_with_the_right_row_count() -> void:
	var world := _world()
	var receipt := _receipt(world)
	var before := CampaignFort.snapshot(world.siege)
	var towers: PackedInt64Array = receipt["towers"]
	assert_true(towers.size() >= 6, "two towers are required")
	towers[1] = 0
	towers[3] = towers[0]
	towers[4] = 0
	receipt["towers"] = towers
	assert_false(Day._fort(world, receipt))
	assert_eq(CampaignFort.snapshot(world.siege), before, "neither tower changed")


func test_late_bad_trap_row_does_not_commit_prior_fort_damage() -> void:
	var world := _world()
	var receipt := _receipt(world)
	var before := CampaignFort.snapshot(world.siege)
	var walls: PackedInt64Array = receipt["walls"]
	var towers: PackedInt64Array = receipt["towers"]
	var traps: PackedInt64Array = receipt["traps"]
	assert_true(traps.size() >= 4, "two traps are required")
	walls[0] = 0
	towers[1] = 0
	traps[1] = 0
	traps[2] = traps[0]
	traps[3] = 0
	receipt["walls"] = walls
	receipt["towers"] = towers
	receipt["traps"] = traps
	assert_false(Day._fort(world, receipt))
	assert_eq(CampaignFort.snapshot(world.siege), before, "no partial castle or tower damage")


func test_valid_receipt_keeps_a_destroyed_tower_as_ruins() -> void:
	var world := _world()
	var receipt := _receipt(world)
	var towers: PackedInt64Array = receipt["towers"]
	var tower := SiegeSession.Towers.tower_of(world.siege, towers[0])
	towers[1] = 0
	receipt["towers"] = towers
	assert_true(Day._fort(world, receipt))
	assert_eq(tower.hp, 0)
	assert_true(SiegeSession.Towers.tower_of(world.siege, tower.site) == tower)


func _field() -> FieldWorks:
	var works := _world().siege.works
	works.walls.clear()
	works.walls.append(FieldWall.new(10, Vector2(20.0, 30.0), true, 100))
	works.walls.append(FieldWall.new(12, Vector2(40.0, 50.0), true, 100))
	return works


func test_bad_then_fallen_field_wall_cannot_partially_modify_a_frame() -> void:
	var works := _field()
	var revision := works.revision
	assert_false(Field.apply(works, [10, 101, 12, 0]))
	assert_eq(works.walls.size(), 2)
	assert_eq(works.walls[0].hp, 100)
	assert_eq(works.revision, revision)


func test_field_projection_refuses_duplicate_or_fractional_rows() -> void:
	var works := _field()
	var invalid: Array = [
		[10.0, 80.0, 10.0, 70.0, 12.0, 60.0],
		[10.0, 80.5, 12.0, 70.0],
		[10.0, 80.0, 12.0, 70.0, 15.0, 90.0],
	]
	for rows: Array in invalid:
		assert_false(Field.project(works, {"field_walls": PackedFloat64Array(rows)}))
		assert_eq(works.walls[0].hp, 100)
		assert_eq(works.walls[1].hp, 100)


func test_the_native_stream_repeats_previously_fallen_walls_at_zero_hp() -> void:
	var works := _field()
	assert_true(Field.project(works, {"field_walls": PackedFloat64Array([10, 50, 12, 0])}))
	assert_eq(works.walls.size(), 1)
	assert_eq(works.walls[0].hp, 50)
	assert_true(Field.project(works, {"field_walls": PackedFloat64Array([10, 25, 12, 0])}))
	assert_eq(works.walls[0].hp, 25)


func test_receipt_rejects_missing_or_malformed_rows_without_mutating_assets() -> void:
	var world := _world()
	var original := _receipt(world)
	var before := CampaignFort.snapshot(world.siege)
	for row: Dictionary in [
		{"warehouse": -1}, {"warehouse": 1000000}, {"warehouse": 1.5}, {"towers": []}, {"traps": {}}
	]:
		assert_false(Day._fort(world, original.merged(row, true)))
		assert_eq(CampaignFort.snapshot(world.siege), before)
	var invalid := original.duplicate(true)
	var towers: PackedInt64Array = invalid["towers"]
	towers[2] = 2147483647
	invalid["towers"] = towers
	assert_false(Day._fort(world, invalid), "angle outside a complete turn")
	assert_eq(CampaignFort.snapshot(world.siege), before)


func test_terminal_field_receipt_needs_every_original_id_once() -> void:
	var works := _field()
	assert_false(Field.settle(works, {"field_walls": PackedInt64Array([10, 0, 10, 0])}))
	assert_eq(works.walls.size(), 2)
	assert_eq(works.walls[0].hp, 100)
	assert_false(Field.settle(works, {"field_walls": PackedInt64Array([10, 0, 99, 0])}))
	assert_eq(works.walls.size(), 2)
	assert_true(Field.settle(works, {"field_walls": PackedInt64Array([12, 0, 10, 30])}))
	assert_eq(works.walls.size(), 1)
	assert_eq(works.walls[0].id, 10)
	assert_eq(works.walls[0].hp, 30)
