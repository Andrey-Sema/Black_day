extends TestCase
## Each act's castle outline (data/siege.json "castles", SiegeFortress.reshape): its own rear
## gates and bastions standing out of the rear curtain, solid to bodies and sight, with ways
## round them, kept by the campaign's fort.

var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func _west() -> SiegeBattle:
	return SiegeBattle.new(_db.siege, _db.siege.march_field(true, true))


static func _rear_gates(ring: SiegeRing) -> Array[int]:
	var gates: Array[int] = []
	var rear := ring.rear_sections()
	for local in rear.size():
		if rear[local].gate:
			gates.append(local)
	return gates


func test_every_act_has_a_shape_and_the_acts_differ() -> void:
	var counts: Dictionary[int, bool] = {}
	var outlines: Dictionary[String, bool] = {}
	for act in range(1, CastleDress.ACTS + 1):
		var shape := _db.siege.castle(act)
		assert_true(shape != null, "act %d has a castle" % act)
		if shape == null:
			continue
		counts[shape.rear_gates.size()] = true
		outlines[str(shape.rear_gates) + str(shape.bastions)] = true
		assert_false(shape.bastions.is_empty(), "act %d has a bastion" % act)
	assert_true(counts.size() >= 3, "one, two and three rear gates")
	assert_eq(outlines.size(), CastleDress.ACTS, "no two acts share an outline")


func test_parse_rejects_bad_outlines() -> void:
	var cases: Array[Dictionary] = [
		{"rear_gates": []},
		{"rear_gates": [0]},
		{"rear_gates": [9, 9]},
		{"rear_gates": [9], "bastions": [{"from": 10, "to": 12, "depth": 128}]},
		{"rear_gates": [9], "bastions": [{"from": 11, "to": 14, "depth": 128}]},
		{"rear_gates": [9], "bastions": [{"from": 12, "to": 14, "depth": 400}]},
		{"rear_gates": [9], "bastions": [{"from": 12, "to": 24, "depth": 128}]},
		{
			"rear_gates": [4],
			"bastions": [{"from": 10, "to": 12, "depth": 96}, {"from": 13, "to": 15, "depth": 96}],
		},
	]
	for row in cases:
		var errors := PackedStringArray()
		assert_true(CastleShape.parse(row, 26, "castle", errors) == null, str(row))
		assert_false(errors.is_empty(), "%s explains itself" % str(row))
	var errors := PackedStringArray()
	var good := {"rear_gates": [17, 8], "bastions": [{"from": 11, "to": 14, "depth": 128}]}
	var shape := CastleShape.parse(good, 26, "castle", errors)
	assert_empty(errors)
	assert_eq(shape.rear_gates, PackedInt32Array([8, 17]))
	assert_eq(shape.reach(12), 128.0)
	assert_eq(shape.reach(15), 0.0)


func test_reshape_sets_gates_and_returns_to_the_default() -> void:
	var siege := _west()
	var wall := siege.fortress
	var ring := wall.ring
	var default_gates := _rear_gates(ring)
	var front_gates := wall.gates.size() - default_gates.size()
	var gate_hp := roundi(_db.siege.number("gate_hp"))
	var wall_hp := roundi(_db.siege.number("wall_hp"))
	for act in range(1, CastleDress.ACTS + 1):
		var shape := _db.siege.castle(act)
		for repeat in 2:  # idempotent
			wall.reshape(_db.siege, act)
			assert_eq(ring.shape_id, act)
			var gates := _rear_gates(ring)
			assert_eq(PackedInt32Array(gates), shape.rear_gates, "act %d gates" % act)
			assert_eq(wall.gates.size(), front_gates + gates.size(), "act %d gate list" % act)
			assert_eq(ring.bastion_blocks.size(), shape.bastions.size())
			for piece in ring.rear_sections():
				assert_eq(piece.max_hp, gate_hp if piece.gate else wall_hp)
				assert_eq(piece.hp, piece.max_hp)
	wall.reshape(_db.siege, 0)
	assert_eq(_rear_gates(ring), default_gates)
	assert_eq(ring.shape_id, 0)
	assert_true(ring.bastion_blocks.is_empty())
	for piece in ring.rear_sections():
		assert_eq(ring.line_of(piece), ring.rear_x)


func test_bastion_masonry_blocks_bodies_and_sight() -> void:
	var siege := _west()
	var wall := siege.fortress
	wall.reshape(_db.siege, 5)
	var ring := wall.ring
	var block := ring.bastion_blocks[0]
	var piece := ring.rear_section_at(block.get_center().y)
	var outer := ring.line_of(piece)
	assert_near(outer, ring.rear_x - 192.0, 0.01)
	assert_true(ring.rect(piece).encloses(Rect2(outer, piece.band.x, 192.0, 1.0)))
	var middle := block.get_center().y
	var from := Vector2(block.position.x - 200.0, middle)
	var stop := wall.ground_step(from, Vector2(ring.rear_x - 60.0, middle), 8.0)
	assert_true(stop.x < block.position.x, "a body stops at the bastion's face")
	assert_true(wall.blocks_line(from, Vector2(ring.rear_x - 60.0, middle), 0.0))
	var past := Vector2(block.position.x - 20.0, block.end.y + 40.0)
	assert_false(wall.blocks_line(from, past, 0.0), "the field west of it is open")
	# Orders into the bastion end on the mover's side of its masonry.
	var order := wall.ground_order_point(from, Vector2(ring.rear_x - 100.0, middle), 8.0)
	assert_true(order.x < block.position.x)
	var inside := Vector2(ring.rear_x + 300.0, middle)
	order = wall.ground_order_point(inside, Vector2(ring.rear_x - 100.0, middle), 8.0)
	assert_true(order.x > ring.rear_x + wall.half_width)
	# Defenders face the courtyard side of the bastion, attackers its outer face.
	assert_true(wall.face(piece, 0, 10.0).x > ring.rear_x + wall.half_width)
	assert_true(wall.face(piece, 1, 10.0).x < block.position.x)


func _walk(wall: SiegeFortress, from: Vector2, to: Vector2, radius: float) -> Vector2:
	var at := from
	for step in 3000:
		if at.distance_to(to) <= 2.0:
			break
		var goal := wall.ground_goal(at, to, radius)
		at = wall.ground_step(at, at.move_toward(goal, 6.0), radius)
	return at


func test_soldiers_walk_round_bastions_and_through_a_gate_beyond() -> void:
	var siege := _west()
	var wall := siege.fortress
	wall.reshape(_db.siege, 2)
	var ring := wall.ring
	var rear := ring.rear_sections()
	var gate := rear[12]
	gate.leaves_open = true
	gate.grate_raised = true
	var north := ring.bastion_blocks[0]
	var start := Vector2(ring.rear_x - 70.0, rear[2].center())
	assert_true(start.x > north.position.x, "the start is in the bastion's lee")
	# Along the outside of the curtain, past the bastion's outer corner.
	var along := Vector2(ring.rear_x - 70.0, rear[10].center())
	assert_true(_walk(wall, start, along, 8.0).distance_to(along) <= 2.0, "round the bastion")
	# Into the courtyard through the gate between the bastions.
	var court := Vector2(ring.rear_x + 260.0, gate.center())
	assert_true(_walk(wall, start, court, 8.0).distance_to(court) <= 2.0, "in by the gate")


func test_the_campaign_fort_keeps_its_castle() -> void:
	var profile := StoryProfile.new()
	var state := profile.prepare(_db, _db.story.start)
	var act := DataConvert.to_int(_db.story.nodes[_db.story.start]["act"])
	assert_eq(DataConvert.to_int(state.fort.get(CampaignFort.CASTLE)), act)
	state.fort[CampaignFort.CASTLE] = 3
	CampaignFort.refit(state, _db)
	var siege := SiegeBattle.new(_db.siege, CampaignFort.field_for(_db, state.fort))
	CampaignFort.restore(siege, state.fort)
	var ring := siege.fortress.ring
	assert_eq(PackedInt32Array(_rear_gates(ring)), _db.siege.castle(3).rear_gates)
	for piece in ring.rear_sections():
		assert_eq(piece.hp, piece.max_hp, "a fresh castle stands whole")
	var saved := CampaignFort.snapshot(siege)
	assert_eq(DataConvert.to_int(saved.get(CampaignFort.CASTLE)), 3)
	var again := SiegeBattle.new(_db.siege, CampaignFort.field_for(_db, saved))
	CampaignFort.restore(again, saved)
	assert_eq(_rear_gates(again.fortress.ring), _rear_gates(ring))
	assert_true(CampaignFort.valid_field_flags(saved))
	saved[CampaignFort.CASTLE] = "three"
	assert_false(CampaignFort.valid_field_flags(saved))
