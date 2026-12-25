extends TestCase
## Each act's castle outline (data/siege.json "castles", SiegeFortress.reshape): its own rear
## gates and bastions standing out of the rear curtain, solid to bodies and sight, with ways
## round them, kept by the campaign's fort.

const ActOnePlayer = preload("res://tools/act1_play.gd")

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


func test_every_castle_has_an_outline_of_its_own() -> void:
	var outlines: Dictionary[String, bool] = {}
	for act in _db.siege.castles:
		var shape := _db.siege.castle(act)
		assert_true(shape != null, "castle %d has a castle" % act)
		if shape == null:
			continue
		outlines[str(shape.rear_gates) + str(shape.bastions)] = true
		assert_false(shape.bastions.is_empty(), "castle %d has a bastion" % act)
	assert_true(outlines.size() >= 7)
	assert_eq(outlines.size(), _db.siege.castles.size(), "no two castles share an outline")


func test_parse_rejects_bad_outlines() -> void:
	var cases: Array[Dictionary] = [
		{"rear_gates": []},
		{"rear_gates": [0]},
		{"rear_gates": [9, 9]},
		{"rear_gates": [9], "bastions": [{"from": 10, "depths": [128, 128]}]},
		{"rear_gates": [9], "bastions": [{"from": 12, "depths": [128, 400]}]},
		{"rear_gates": [9], "bastions": [{"from": 24, "depths": [128, 128, 128]}]},
		{
			"rear_gates": [4],
			"bastions": [{"from": 10, "depths": [96, 96]}, {"from": 12, "depths": [96]}],
		},
		{"rear_gates": [9], "places": {"rear": {"3": [16, 16]}}},
		{"rear_gates": [9], "places": {"north": {"3": [900, 16, 16, 16]}}},
	]
	for row in cases:
		var errors := PackedStringArray()
		assert_true(CastleShape.parse(row, 26, "castle", errors) == null, str(row))
		assert_false(errors.is_empty(), "%s explains itself" % str(row))
	var errors := PackedStringArray()
	var good := {"rear_gates": [17, 8], "bastions": [{"from": 11, "depths": [64, 128, 64]}]}
	var shape := CastleShape.parse(good, 26, "castle", errors)
	assert_empty(errors)
	assert_eq(shape.rear_gates, PackedInt32Array([8, 17]))
	assert_eq(shape.reach(12), 128.0)
	assert_eq(shape.reach(13), 64.0)
	assert_eq(shape.reach(15), 0.0)


## The front lane and both sides of a castle mirror one another (the author's word).
func test_castles_are_their_own_mirror_images() -> void:
	for id: int in _db.siege.castles:
		var siege := _west()
		var wall := siege.fortress
		wall.reshape(_db.siege, id)
		var ring := wall.ring
		var rear := ring.rear_sections()
		for i in rear.size():
			var twin := rear[rear.size() - 1 - i]
			assert_eq(rear[i].gate, twin.gate, "castle %d module %d" % [id, i])
			assert_near(ring.line_of(rear[i]), ring.line_of(twin), 4.01)
			assert_eq(rear[i].gate, wall.segments[i].gate, "the rear gates face the front ones")
		var postern := CampaignDeployment.north_postern(wall)
		assert_near(postern.x, ring.courtyard.get_center().x, 0.01, "the passages on the axis")


func test_reshape_sets_gates_and_returns_to_the_default() -> void:
	var siege := _west()
	var wall := siege.fortress
	var ring := wall.ring
	var default_gates := _rear_gates(ring)
	var front_gates := wall.gates.size() - default_gates.size()
	var gate_hp := roundi(_db.siege.number("gate_hp"))
	var wall_hp := roundi(_db.siege.number("wall_hp"))
	for act in _db.siege.castles:
		var shape := _db.siege.castle(act)
		for repeat in 2:  # idempotent
			wall.reshape(_db.siege, act)
			assert_eq(ring.shape_id, act)
			var gates := _rear_gates(ring)
			assert_eq(PackedInt32Array(gates), shape.rear_gates, "act %d gates" % act)
			assert_eq(wall.gates.size(), front_gates + gates.size(), "act %d gate list" % act)
			assert_true(ring.bastion_blocks.size() >= shape.bastions.size())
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
	wall.reshape(_db.siege, 3)
	var ring := wall.ring
	var middle := _db.siege.march_field(true, true).get_center().y - 1.0
	var block := Rect2()
	for step in ring.bastion_blocks:
		if step.position.y < middle and step.end.y > middle:
			block = step
	var piece := ring.rear_section_at(middle)
	var outer := ring.line_of(piece)
	var reach := ring.rear_x - wall.half_width - outer
	assert_true(reach >= CastleShape.DEPTHS.x, "the bastion stands out")
	assert_true(ring.rect(piece).encloses(Rect2(outer, piece.band.x, reach, 1.0)))
	var from := Vector2(block.position.x - 200.0, middle)
	var stop := wall.ground_step(from, Vector2(ring.rear_x - 60.0, middle), 8.0)
	assert_true(stop.x < block.position.x, "a body stops at the bastion's face")
	assert_true(wall.blocks_line(from, Vector2(ring.rear_x - 60.0, middle), 0.0))
	var past := Vector2(block.position.x - 20.0, block.end.y + 8.0)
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
	wall.reshape(_db.siege, 1)
	var ring := wall.ring
	var rear := ring.rear_sections()
	var gate := rear[_db.siege.castle(1).rear_gates[0]]
	gate.leaves_open = true
	gate.grate_raised = true
	var start := Vector2(ring.rear_x - 70.0, rear[1].center())
	# Along the outside of the curtain, past the bastion's outer corner.
	var along := Vector2(ring.rear_x - 70.0, rear[-2].center())
	assert_true(_walk(wall, start, along, 8.0).distance_to(along) <= 2.0, "round the bastion")
	# Into the courtyard through the gate between the bastions.
	var court := Vector2(ring.rear_x + 260.0, gate.center())
	assert_true(_walk(wall, start, court, 8.0).distance_to(court) <= 2.0, "in by the gate")


## Nobody hangs on a tooth, a petal or a spike: from any lee to any other, both ways.
func test_every_castle_can_be_walked_round() -> void:
	for id: int in _db.siege.castles:
		var wall := _west().fortress
		wall.reshape(_db.siege, id)
		var ring := wall.ring
		var stops: Array[Vector2] = []
		for piece in ring.rear_sections():
			if piece.index % 3 == 0:
				stops.append(Vector2(ring.line_of(piece) - 50.0, piece.center()))
		for from in stops:
			for to: Vector2 in [stops[0], stops[stops.size() / 2], stops[-1]]:
				var end := _walk(wall, from, to, 8.0)
				assert_true(
					end.distance_to(to) <= 2.0, "castle %d %s -> %s: %s" % [id, from, to, end]
				)


## The rooms of the swollen side walls are ground like the court; nobody walks behind them.
func test_the_rooms_of_the_side_walls_are_walked_like_the_court() -> void:
	for id: int in _db.siege.castles:
		var wall := _west().fortress
		wall.reshape(_db.siege, id)
		var ring := wall.ring
		var middle := wall.courtyard_bounds().get_center()
		var rooms: Array[Vector2] = [middle]
		for local in range(1, ring.side_pieces, 5):
			var piece := ring.pieces[local]
			var ground := ring.ground_band_of(local)
			for north: bool in [true, false]:
				var at := Vector2(piece.center(), ground.x + 20.0 if north else ground.y - 20.0)
				rooms.append(at)
				assert_true(ring.holds(Rect2(at, Vector2.ZERO).grow(8.0)), "%d %s" % [id, at])
				assert_false(ring.outside(at), "%d %s" % [id, at])
				var box := ring.rect(ring.side_section_at(at.x, north))
				var field := Vector2(at.x, box.position.y - 28.0 if north else box.end.y + 28.0)
				assert_true(ring.outside(field), "%d %s" % [id, field])
				var step := wall.ground_step(at, field, 8.0)
				assert_false(ring.outside(step), "castle %d: the wall at %s holds" % [id, at])
				var order := wall.ground_order_point(middle, field, 8.0)
				assert_true(ring.holds(Rect2(order, Vector2.ZERO).grow(8.0)), "%d %s" % [id, order])
				var post := CampaignDeployment.clamp_spot(wall, at)
				assert_true(ring.holds(Rect2(post, Vector2.ZERO).grow(8.0)), "%d %s" % [id, post])
				assert_true(
					post.distance_to(at) < 90.0, "castle %d posts at %s: %s" % [id, at, post]
				)
		for from in rooms:
			for to: Vector2 in [rooms[0], rooms[-1]]:
				var end := _walk(wall, from, to, 8.0)
				assert_true(
					end.distance_to(to) <= 2.0, "castle %d %s -> %s: %s" % [id, from, to, end]
				)


## The towers of a castle part its long walls into short runs: a big squad stands on both
## sides of one, wherever on the walls it was sent.
func test_a_big_shooter_squad_finds_places_on_every_wall() -> void:
	var empty: Dictionary[int, int] = {}
	for id in range(1, 8):
		var siege := SiegeBattle.new(_db.siege, _db.siege.march_field(true, true))
		siege.fortress.reshape(_db.siege, id)
		var wall := siege.fortress
		for piece in wall.ring.pieces:
			var seats := RangedWallSlots.plan(wall, piece.index, 16, empty)
			var name := "castle %d, module %d" % [id, piece.index]
			assert_eq(seats.size(), 16, name)
			assert_true(RangedWallSlots.valid(wall, seats, empty), name)
			for seat in seats:
				assert_false(wall.segment(RangedWallSlots.module_of(seat)).bare, name)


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


func test_the_powder_store_stands_clear_of_the_walls_in_the_court() -> void:
	for scene: String in ["raven_keep", "white_mill"]:
		var profile := StoryProfile.new()
		if scene != _db.story.start:
			profile.completed.append("salt_road")
		var state := profile.prepare(_db, scene)
		assert_true(CampaignBattle.begin(state, false), scene)
		var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
		var store := SiegeBuilding.footprint(world.siege.powder_position)
		assert_false(world.siege.works.walls.is_empty(), scene)
		for wall in world.siege.works.walls:
			assert_false(
				world.siege.works.wall_rect(wall).intersects(store),
				"%s: a wall through the store" % scene
			)


## Foot soldiers take whole modules side by side: the towers leave them room for that too.
func test_a_squad_of_foot_finds_places_near_the_module_it_was_sent_to() -> void:
	var taken: Dictionary[int, bool] = {}
	for id in range(1, 8):
		var siege := SiegeBattle.new(_db.siege, _db.siege.march_field(true, true))
		siege.fortress.reshape(_db.siege, id)
		for soldiers: int in [8, 12, 16, 20]:
			for piece in siege.fortress.ring.pieces:
				var found := WallPlaces.plan_modules(siege.fortress, piece.index, soldiers, taken)
				var name := "castle %d, module %d, %d men" % [id, piece.index, soldiers]
				assert_false(found.is_empty(), name)
				if not found.is_empty():
					assert_true(absi(found[0] - piece.index) <= 15, name)


## The walk goes on behind the towers of the rear wall, yet nobody could be posted there
## (playtest 0.34.0): a squad sent behind the great western tower stands on that very stretch.
func test_a_squad_stands_behind_the_great_tower_of_the_rear_wall() -> void:
	var siege := SiegeBattle.new(_db.siege, _db.siege.march_field(true, true))
	siege.fortress.reshape(_db.siege, 1)
	var wall := siege.fortress
	var empty: Dictionary[int, int] = {}
	for module: int in [11, 12]:
		var section := wall.ring.rear_sections()[module]
		assert_true(section.closed and not section.bare, "a ladder still finds the tower")
		var seats := RangedWallSlots.plan(wall, section.index, 8, empty)
		assert_true(section.index in RangedWallSlots.modules_of(seats), "module %d" % module)
		for place in 4:
			var at := wall.ring.seat(section, place)
			assert_true(at.x > wall.ring.rear_x and at.x < wall.ring.rear_x + wall.half_width)


## No ladder goes where a tower of the castle stands at the parapet.
func test_no_ladder_is_sent_against_a_tower_of_the_castle() -> void:
	var closed := 0
	for id in range(1, 8):
		var world := SimWorld.new(_db, 7, _db.siege.march_field(true, true))
		world.siege = SiegeBattle.new(_db.siege, world.bounds)
		var wall := world.siege.fortress
		wall.reshape(_db.siege, id)
		for section in wall.ring.rear_sections():
			closed += int(section.closed)
			var lane := WestAssault._ladder_lane(wall, section)
			if lane != null:
				assert_false(lane.closed or lane.gate, "castle %d, module %d" % [id, lane.index])
			# Even the weakest masonry of the wall does not draw a ladder there.
			section.hp = 1 if section.closed and not section.gate else section.max_hp
		var director := AssaultDirector.new(_db.rules.director, 0, 0, false)
		var chosen := WestAssault._choose_lane(world, director)
		var walk := chosen.gate or not chosen.closed
		assert_true(walk, "castle %d, module %d" % [id, chosen.index])
		# The gatehouse closes the walk over a gate, never the way through it.
		var gate := wall.ring.rear_sections().filter(
			func(section: SiegeSegment) -> bool: return section.gate
		)
		(gate[0] as SiegeSegment).hp = 0
		assert_eq(WestAssault._choose_lane(world, director), gate[0], "castle %d" % id)
	assert_true(closed > 0, "the castles do have such towers")


## Every measurement of the act rests on this garrison: once it silently stayed off the walls.
func test_the_scripted_garrison_puts_its_shooters_on_the_walls() -> void:
	var player := ActOnePlayer.new(_db)
	for id: String in ["salt_road", "white_mill", "bellfoundry"]:
		var state := player._story_from_predecessor(id).prepare(_db, id)
		assert_true(state != null, id)
		if state == null:
			continue
		StoryBot.post_unassigned_shooters(_db, state)
		var posted := 0
		for row in state.roster:
			posted += int(row.has(CampaignDeployment.WALL))
		assert_true(posted >= 4, "%s: %d squads on the walls" % [id, posted])


## The foot of a wall at the castle's corner lies under the other wall: squads sent up there
## used to stand below for ever.
func test_a_squad_climbs_at_the_corners_of_the_castle_and_comes_down_again() -> void:
	for id: int in _db.siege.castles:
		var world := SimWorld.new(_db, 7, _db.siege.march_field(true, true))
		world.siege = SiegeBattle.new(_db.siege, world.bounds)
		var wall := world.siege.fortress
		wall.reshape(_db.siege, id)
		var last := wall.segments.size() - 1
		var corners: Array[int] = [0, last, last + 1, last + wall.ring.side_pieces]
		for index in corners:
			var section := wall.segment(index)
			var foot := WallGarrison.foot(wall, section, 15.0)
			var name := "castle %d, module %d" % [id, index]
			assert_true(wall.ring.holds(Rect2(foot, Vector2.ZERO).grow(10.0)), name)
			if section.bare:
				continue
			var squad := world.spawn_squad(&"archer", 0, foot, Vector2.RIGHT, 8)
			SiegeCommand.create(1, SiegeCommand.Action.MOUNT, index, [squad.id]).apply(world)
			assert_true(SiegeOrders.prepare(world, squad), name)
			assert_true(squad.wall_section >= 0, "%s: climbs" % name)
			world.siege.dismount(world, squad, 0)
			assert_true(squad.wall_section < 0, "%s: comes down" % name)
			for member in squad.members:
				assert_true(wall.ring.holds(Rect2(member.pos, Vector2.ZERO)), name)
				member.hp = 0
				member.state = SimUnit.State.DEAD


## The author's screenshot: a squad on the ends of the front wall stood inside the corner towers.
func test_nobody_is_posted_inside_the_corner_towers_of_the_front() -> void:
	var catalog := GameDB.load_default(SimWorld.TICK_RATE).siege
	for act in range(1, 8):
		var wall := SiegeFortress.new(catalog, catalog.march_field(true, true))
		var last := wall.segments.size() - 1
		assert_false(wall.segments[0].bare, "the plain curtain is free to its ends")
		wall.reshape(catalog, act)
		for id: int in [0, last]:
			assert_false(WallPlaces.eligible(wall.segment(id)), "castle %d, module %d" % [act, id])
		assert_true(WallPlaces.eligible(wall.segment(1)), "castle %d: beside the tower" % act)
		wall.reshape(catalog, 0)
		assert_true(WallPlaces.eligible(wall.segment(last)))
