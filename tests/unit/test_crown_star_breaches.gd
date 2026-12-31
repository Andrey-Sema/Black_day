extends TestCase
## The two older outer wall bakes must be imported in the current castle registration.

const Breach = preload("res://src/view/art/castle_breach_art.gd")
const STAGE := StructureDamageArt.Stage
const DENSITY := 1.5


func before_each() -> void:
	StructureDamageArt.active = StructureDamageArt.Cache.new()


func after_each() -> void:
	CastleArt._castles.clear()
	StructureDamageArt.active = null


func test_crown_breach_sheets_follow_module_damage_and_repair() -> void:
	_castle(1)


func test_star_breach_sheets_follow_module_damage_and_repair() -> void:
	_castle(2)


func _castle(id: int) -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field(true, true))
	var wall := siege.fortress
	wall.reshape(db.siege, id)
	var art := CastleArt.of(wall)
	if art == null:
		fail("expected actual castle art")
		return
	var size := art._sheets[CastleArt.INTACT].get_size()
	assert_eq(CastleArt.density(), DENSITY)
	for source: int in [CastleArt.EVEN, CastleArt.ODD, CastleArt.ALL]:
		assert_eq(art._sheets[source].get_size(), size)
		assert_false(art._sheets[source].get_image().get_used_rect() == Rect2i())
	var runs: Array[Array] = [wall.segments, [], [], []]
	for module in wall.ring.pieces:
		runs[1 + wall.ring.run_of(module)].append(module)
	for run: Array in runs:
		_module_stages(art, wall, run)
	_directional_bank(siege, art, runs[0])
	_directional_bank(siege, art, runs[2])


func _module_stages(art: CastleArt, wall: SiegeFortress, run: Array) -> void:
	var block: SiegeSegment = run[run.size() / 2]
	var previous: SiegeSegment = run[run.size() / 2 - 1]
	assert_true(not art.areas(wall, block).is_empty())
	block.hp = block.max_hp - 1
	assert_eq(CastleArt.sheet_of(wall, block), CastleArt.INTACT)
	block.hp = block.max_hp / 2
	assert_eq(CastleArt.sheet_of(wall, block), CastleArt.INTACT)
	block.hp = 0
	var first := CastleArt.ODD if CastleArt.place(wall, block) % 2 == 1 else CastleArt.EVEN
	assert_eq(CastleArt.sheet_of(wall, block), first)
	previous.hp = 0
	assert_eq(CastleArt.sheet_of(wall, block), CastleArt.ALL)
	previous.hp = previous.max_hp
	block.hp = block.max_hp
	assert_eq(CastleArt.sheet_of(wall, block), CastleArt.INTACT)
	assert_eq(
		StructureDamageArt.texture(
			art.wall_damage_key(), STAGE.INTACT, art._sheets[CastleArt.INTACT].get_size()
		),
		null
	)


func _directional_bank(siege: SiegeBattle, art: CastleArt, run: Array) -> void:
	var wall := siege.fortress
	var index := run.size() / 2
	var first: SiegeSegment = run[index]
	var second: SiegeSegment = run[index + 1]
	var third: SiegeSegment = run[index + 2]
	first.hp = 0
	assert_false(is_finite(Breach.join(wall, first, CastleArt.WALK_LIFT)), "single breach")
	var isolated := CastleArt.sheet_of(wall, first)
	assert_true(isolated in [CastleArt.ODD, CastleArt.EVEN])
	var standing_key := FortressChunks._wall_row(siege, first, 0)
	second.hp = 0
	var split := Breach.join(wall, first, CastleArt.WALK_LIFT)
	assert_true(is_finite(split), "keep the leading bank only")
	assert_eq(CastleArt.sheet_of(wall, first), isolated)
	assert_true(standing_key != FortressChunks._wall_row(siege, first, 0))
	assert_false(is_finite(Breach.join(wall, second, CastleArt.WALK_LIFT)))
	assert_eq(CastleArt.sheet_of(wall, second), CastleArt.ALL)
	var owned := art.areas(wall, first)
	var actual: Array = []
	var expected: Array = []
	var record := func(area: Rect2, trailing: bool) -> void: actual.append([area, trailing])
	Breach.paint(wall, first, owned, CastleArt.WALK_LIFT, record)
	for area in owned:
		var parts := Breach.parts(area, split)
		for i in parts.size():
			assert_true(area.grow(0.0001).encloses(parts[i]))
			if parts[i].has_area():
				expected.append([parts[i], i == 1])
		assert_false(parts[0].intersects(parts[1]))
		assert_true(is_equal_approx(parts[0].get_area() + parts[1].get_area(), area.get_area()))
	assert_true(expected.size() > owned.size())
	assert_eq(actual, expected, "paint each owned part once, trailing parts on ALL")
	third.hp = 0
	assert_eq(Breach.join(wall, first, CastleArt.WALK_LIFT), split)
	assert_false(is_finite(Breach.join(wall, second, CastleArt.WALK_LIFT)))
	assert_false(is_finite(Breach.join(wall, third, CastleArt.WALK_LIFT)))
	assert_eq(CastleArt.sheet_of(wall, third), CastleArt.ALL)
	second.hp = second.max_hp
	third.hp = third.max_hp
	assert_false(is_finite(Breach.join(wall, first, CastleArt.WALK_LIFT)), "trailing bank restored")
	assert_eq(FortressChunks._wall_row(siege, first, 0), standing_key)
	first.hp = first.max_hp
