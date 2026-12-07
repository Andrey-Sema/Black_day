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


func test_rear_towers_keep_off_bastions_but_a_long_bastion_has_its_own() -> void:
	var siege := SiegeBattle.new(_db.siege, _db.siege.march_field(true, true))
	for act in range(1, CastleDress.ACTS + 1):
		siege.fortress.reshape(_db.siege, act)
		var ring := siege.fortress.ring
		var plan := CastleDress.design(act)
		var own := 0
		for tower in CastleDress.placements(siege, plan):
			if tower.cell != "w":
				continue
			var block := Rect2()
			for candidate in ring.bastion_blocks:
				if tower.ground.y >= candidate.position.y and tower.ground.y <= candidate.end.y:
					block = candidate
			if tower.edge != null:
				own += 1
				assert_true(block.has_area(), "act %d bastion tower on its bastion" % act)
				assert_true(tower.ground.x < block.position.x + siege.fortress.half_width)
			else:
				assert_false(block.has_area(), "act %d flank tower inside a bastion" % act)
		var long := 0
		for block in ring.bastion_blocks:
			if block.size.y >= ring.module_span * CastleDress.BASTION_TOWER_MODULES:
				long += 1
		assert_eq(own, long, "act %d bastion towers" % act)
