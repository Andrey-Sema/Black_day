extends TestCase
## Only the authored directional E/W source uses a different lower slice
## when the next wall is also absent. The supported leading cap, other
## runs, ordinary isolated breaches and legacy castles remain unchanged.


func test_directional_end_split_depends_on_actual_neighbor_and_asset_contract() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var wall := SiegeFortress.new(db.siege, db.siege.march_field(true, true))
	wall.reshape(db.siege, 2)
	var runs: Array[Array] = [wall.segments.duplicate(), [], [], []]
	for piece in wall.ring.pieces:
		runs[wall.ring.run_of(piece) + 1].append(piece)
	for group in runs:
		var block: SiegeSegment = group[10]
		var next: SiegeSegment = group[11]
		var prev: SiegeSegment = group[9]
		var vertical := (
			block.index < wall.segments.size() or wall.ring.run_of(block) == SiegeRing.REAR
		)
		block.hp = 0
		assert_true(is_inf(CastleArt.directional_end_split(wall, block, true)))
		var isolated_neighbors := CastleArt.neighbours(wall, block)
		next.hp = 0
		assert_true(is_inf(CastleArt.directional_end_split(wall, block, false)))
		var split := CastleArt.directional_end_split(wall, block, true)
		if vertical:
			assert_eq(split, (block.center() - wall.bounds.position.y) * BattleSpace.DEPTH - 60.0)
			assert_true(CastleArt.sheet_of(wall, block) in [CastleArt.ODD, CastleArt.EVEN])
		else:
			assert_true(is_inf(split))
		assert_true(CastleArt.neighbours(wall, block) != isolated_neighbors)
		prev.hp = 0
		assert_true(is_inf(CastleArt.directional_end_split(wall, block, true)))
		assert_eq(CastleArt.sheet_of(wall, block), CastleArt.ALL)
		prev.hp = prev.max_hp
		next.hp = next.max_hp
		assert_true(is_inf(CastleArt.directional_end_split(wall, block, true)))
		assert_eq(CastleArt.neighbours(wall, block), isolated_neighbors)
		block.hp = block.max_hp
		assert_eq(CastleArt.sheet_of(wall, block), CastleArt.INTACT)
		# No actual previous standing module at the run boundary. The corner
		# geometry was not part of the mixed central gate source proof.
		var first: SiegeSegment = group[0]
		var second: SiegeSegment = group[1]
		first.hp = 0
		second.hp = 0
		assert_true(is_inf(CastleArt.directional_end_split(wall, first, true)))
		if vertical:
			assert_true(CastleArt.sheet_of(wall, first) in [CastleArt.ODD, CastleArt.EVEN])
		else:
			assert_eq(CastleArt.sheet_of(wall, first), CastleArt.ALL)
		first.hp = first.max_hp
		second.hp = second.max_hp


func test_directional_caps_are_explicit_asset_metadata() -> void:
	var raw: Variant = DataConvert.parse_json(
		FileAccess.get_file_as_string("res://assets/art/damage/keeps/castle_2_gate_pairs.json")
	)
	assert_true(raw is Dictionary)
	if not raw is Dictionary:
		return
	var doc: Dictionary = raw
	var original := doc.duplicate(true)
	original.erase("zero_end_contract")
	var legacy := CastleGatePairArt.decode(original, 1.5)
	assert_eq(legacy.size(), 4)
	for pair: CastleGatePairArt.Pair in legacy.values():
		assert_false(pair.directional_zero_caps)
	original["zero_end_contract"] = "previous_tall_next_low"
	var directional := CastleGatePairArt.decode(original, 1.5)
	assert_eq(directional.size(), 4)
	for pair: CastleGatePairArt.Pair in directional.values():
		assert_true(pair.directional_zero_caps)
