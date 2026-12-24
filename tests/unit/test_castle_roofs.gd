extends TestCase
## The towers of a castle hide who stands behind them (CastleRoofs, CastleArt.tops), and the
## garrison has no places there.

var _wall: SiegeFortress
var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_wall = SiegeBattle.new(_db.siege, _db.siege.march_field(true, true)).fortress


func test_every_castle_has_the_tops_of_its_towers() -> void:
	for id in range(1, 8):
		_wall.reshape(_db.siege, id)
		var art := CastleArt.of(_wall)
		assert_true(art._roofs.size() >= 12, "castle %d" % id)
		for key: String in RingTurretLayout.CORNER_CELLS:
			assert_true(key in art._roof_keys, "castle %d %s" % [id, key])
		for roof in art._roofs:
			assert_false(Geometry2D.triangulate_polygon(roof).is_empty(), "castle %d" % id)
			for point in roof:
				assert_true(art._whole.grow(12.0).has_point(point), "castle %d %s" % [id, point])


func test_nobody_is_posted_behind_a_roof() -> void:
	for id in range(1, 8):
		_wall.reshape(_db.siege, id)
		var roofs := CastleArt.of(_wall)._roofs
		var start := CastleArt.origin(_wall)
		for section in _wall.ring.pieces:
			if section.bare:
				continue
			for i in WallPlaces.MODULE_POSITIONS:
				var feet := BattleSpace.project(_wall.ring.seat(section, i), _wall.height) - start
				for roof in roofs:
					assert_false(
						Geometry2D.is_point_in_polygon(feet, roof),
						"castle %d module %d place %d" % [id, section.index, i]
					)


## The west flank of White Mill's upper ward stood empty for half its length (playtest 0.37.3).
func test_a_long_flank_is_manned_from_end_to_end() -> void:
	_wall.reshape(_db.siege, 3)
	var ring := _wall.ring
	var rows: Array[float] = []
	for module in 2:
		for i in WallPlaces.MODULE_POSITIONS:
			rows.append(ring.north_y - ring.seat(ring.pieces[module], i).y)
	rows.sort()
	for i in range(1, rows.size()):
		assert_true(rows[i] - rows[i - 1] < 90.0, "a gap of %d" % (rows[i] - rows[i - 1]))
	assert_true(rows[0] < 240.0 and rows[-1] > 450.0)
