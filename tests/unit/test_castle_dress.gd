extends TestCase
## The castle towers of the nine acts (CastleDress): every design is baked and placed round
## the ring clear of its gates, and the act maps exist for every act of the story.

var _db: GameDB
var _siege: SiegeBattle


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_siege = SiegeBattle.new(_db.siege, _db.siege.march_field())


func test_every_act_has_its_own_baked_design() -> void:
	var names: Dictionary[String, bool] = {}
	for act in range(1, CastleDress.ACTS + 1):
		var plan := CastleDress.design(act)
		assert_true(plan.atlas != null, "act %d atlas" % act)
		if plan.atlas == null:
			continue
		assert_false(names.has(plan.name), "act %d repeats a design" % act)
		names[plan.name] = true
		var sheet := Rect2(Vector2.ZERO, plan.atlas.get_size())
		for cell: String in CastleDress.CORNER_CELLS + ["n", "s", "w"]:
			assert_true(plan.rects.has(cell), "act %d cell %s" % [act, cell])
			var rect: Rect2 = plan.rects.get(cell, Rect2())
			assert_true(rect.has_area() and sheet.encloses(rect), "act %d %s" % [act, cell])
			# The foot lies in the cell's lower part: the tower stands up from it.
			var foot: Vector2 = plan.feet.get(cell, Vector2.ZERO)
			assert_true(foot.y > rect.size.y * 0.5, "act %d %s foot" % [act, cell])
		for cell in CastleDress.CORNER_CELLS:
			# The curtain coming down the screen meets the tower at its front (SiegeView).
			var front: float = plan.fronts.get(cell, 0.0)
			assert_true(front > 20.0 and front < 100.0, "act %d %s front" % [act, cell])
	assert_eq(CastleDress.design(0), CastleDress.design(1))


func test_towers_stand_at_the_corners_and_clear_of_the_gates() -> void:
	var ring := _siege.fortress.ring
	for act in range(1, CastleDress.ACTS + 1):
		var plan := CastleDress.design(act)
		var placed := CastleDress.placements(_siege, plan)
		var corners := 0
		var flanks := 0
		for tower in placed:
			if tower.cell in CastleDress.CORNER_CELLS:
				corners += 1
				continue
			flanks += 1
			if tower.cell == "w":
				assert_true(tower.ground.x < ring.rear_x, "act %d rear tower outside" % act)
				for piece in ring.rear_sections():
					if piece.gate:
						var gap := absf(piece.center() - tower.ground.y)
						assert_true(gap >= CastleDress.GATE_CLEARANCE - 1.0, "act %d gate" % act)
			else:
				assert_true(ring.outside(tower.ground), "act %d %s outside" % [act, tower.cell])
		assert_eq(corners, 4, "act %d corners" % act)
		assert_true(flanks > 0 and flanks <= plan.sides * 2 + plan.rear, "act %d flanks" % act)


func test_the_far_curtains_come_out_of_their_corner_towers() -> void:
	var ring := _siege.fortress.ring
	for index in 2:
		var line := CastleDress.front_line(_siege, index)
		assert_true(line > ring.corners[index].y, "south of the corner %d" % index)
		assert_true(line < ring.corners[index].y + 100.0)
	for piece in ring.pieces:
		if ring.rect(piece).grow(1.0).has_point(ring.corners[1]):
			piece.hp = 0
	assert_true(is_inf(CastleDress.front_line(_siege, 1)), "a fallen corner has no tower")


func test_story_scenes_pick_their_act_and_others_the_first() -> void:
	assert_eq(CastleDress.act_of(_db.story, "raven_keep"), 1)
	assert_eq(CastleDress.act_of(_db.story, "dawn_citadel"), 9)
	assert_eq(CastleDress.act_of(_db.story, ""), 0)
	assert_eq(CastleDress.act_of(_db.story, "no_such_scene"), 0)


func test_every_act_has_a_painted_map() -> void:
	var acts: Dictionary[int, bool] = {}
	for id in _db.story.order:
		acts[DataConvert.to_int(_db.story.nodes[id]["act"])] = true
	for act: int in acts:
		var path := "res://assets/art/ui/map/act_%d.png" % act
		assert_true(ResourceLoader.exists(path, "Texture2D"), path)


func test_a_castle_with_bastions_has_no_other_rear_towers() -> void:
	var siege := SiegeBattle.new(_db.siege, _db.siege.march_field(true, true))
	for act in range(1, CastleDress.ACTS + 1):
		siege.fortress.reshape(_db.siege, act)
		var bastions := not siege.fortress.ring.bastion_blocks.is_empty()
		for tower in CastleDress.placements(siege, CastleDress.design(act)):
			assert_false(bastions and tower.cell == "w", "act %d rear tower" % act)
