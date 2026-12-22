extends TestCase
## The west field and curtain use the same projection, screen picks and landmarks as the east.

var _world: SimWorld
var _siege: SiegeBattle
var _wall: SiegeFortress
var _east: SiegeSegment
var _west: SiegeSegment


func before_each() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var bounds := db.siege.march_field(true)
	_world = SimWorld.new(db, 23, bounds)
	_siege = SiegeBattle.new(db.siege, bounds)
	_world.siege = _siege
	_wall = _siege.fortress
	_east = _wall.segments[_wall.gate_index + 3]
	_west = _wall.ring.rear_section_at(_east.center())


func test_west_tower_preview_uses_the_drawn_rampart_and_points_outside() -> void:
	var placement := BuildPlacement.new()
	placement.arm(SiegeCommand.Action.BUILD_TOWER, &"cannon")
	for block: SiegeSegment in [_east, _west]:
		var at := _wall.center(block)
		var walk := BattleSpace.project(at, _wall.height)
		assert_eq(SiegeView.pick_wall(_siege, walk), block.index)
		assert_eq(placement.tower_wall(_siege, walk), block)
		assert_eq(placement.preview_operation(_siege, walk), SiegeCommand.Action.BUILD_WALL_TOWER)
		placement.cancel()
		assert_eq(
			placement.preview_operation(_siege, walk),
			SiegeCommand.Action.BUILD_TOWER,
			"nothing armed: no wall pick on every frame"
		)
		placement.arm(SiegeCommand.Action.BUILD_TOWER, &"cannon")
		var order := placement.command(_world, walk)
		assert_eq(order.operation, SiegeCommand.Action.BUILD_WALL_TOWER)
		assert_eq(order.target, block.index)
		var rings := RangeRings.rings(_world, Selection.new(0), at, false, &"cannon", null, block)
		assert_eq(rings.size(), 1)
		assert_eq(rings[0][0], at)
		var angle := DataConvert.to_float(rings[0][3])
		assert_true(Vector2.from_angle(angle).is_equal_approx(_wall.outward(block)))
	var west_gate := _wall.ring.rear_section_at(_wall.segments[_wall.gate_index].center())
	west_gate.leaves_open = true
	west_gate.grate_raised = true
	assert_eq(
		SiegeView.pick_wall(_siege, BattleSpace.project(_wall.center(west_gate), _wall.height)), -1
	)


func test_visible_return_walk_accepts_a_mount_order_in_two_horizontal_ranks() -> void:
	var art := SoldierArt.new()
	tree.root.add_child(art)
	for run: int in [SiegeRing.TOP, SiegeRing.BOTTOM]:
		var offset := (
			_wall.ring.pieces.size() - _wall.ring.side_pieces if run == SiegeRing.BOTTOM else 0
		)
		var piece := _wall.ring.pieces[offset + 3]
		var walk := BattleSpace.project(_wall.center(piece), _wall.height)
		var squad := _world.spawn_squad(
			&"swordsman", 0, _wall.courtyard_bounds().get_center(), Vector2.RIGHT, 8
		)
		var order := OrderGesture.siege_order_at(_world, walk, [squad.id])
		assert_true(order != null, "a click on the deck requests a wall post, not ground")
		if order == null:
			continue
		assert_eq(order.target, piece.index)
		assert_true(_siege.mount(_world, squad, piece))
		art.render(_world, 1.0, Rect2(-1000.0, -1000.0, 9000.0, 9000.0))
		var rows: Dictionary[float, int] = {}
		var columns: Dictionary[float, int] = {}
		for member in squad.members:
			var deck := BattleSpace.rampart_deck_offset(member, squad, _wall)
			var foot: Vector2 = art.drawn.get(member.id, Vector2.INF)
			assert_true(foot.is_equal_approx(BattleSpace.project(member.pos + deck, member.z)))
			rows[foot.y] = rows.get(foot.y, 0) + 1
			columns[foot.x] = columns.get(foot.x, 0) + 1
			assert_true(absf(foot.y - walk.y) < BattleSpace.RETURN_DECK_HALF * BattleSpace.DEPTH)
		assert_eq(rows.size(), 2)
		assert_eq(columns.size(), 4)
		for count: int in rows.values():
			assert_eq(count, 4)
		for id in squad.wall_modules:
			assert_eq(_siege.works.rampart_capacity(_wall.segment(id)), 4)
			assert_eq(_siege.works.defenders_on(_world, id), 4)
		_siege.damage_wall(_world, piece, piece.hp)
		assert_eq(SiegePicking.pick_garrison_wall(_siege, walk), -1, "a breach has no deck")
		art.reset()
	art.free()


## A bastion stands out of the west curtain: a click anywhere on its body, the salient's
## parapet included, posts the squad on its module (it used to read as ground inside masonry,
## and the squad stopped at the courtyard's edge).
func test_a_click_on_a_bastion_posts_the_squad_on_its_parapet() -> void:
	_wall.reshape(_siege.catalog, 1)
	var ring := _wall.ring
	assert_false(ring.bastion_blocks.is_empty(), "act 1 has a bastion")
	var block := ring.bastion_blocks[0]
	for other in ring.bastion_blocks:
		if other.size.x > block.size.x:
			block = other
	var piece := ring.rear_section_at(block.get_center().y)
	assert_true(ring.line_of(piece) < ring.rear_x - 60.0, "the module stands out of the curtain")
	var squad := _world.spawn_squad(
		&"swordsman", 0, _wall.courtyard_bounds().get_center(), Vector2.RIGHT, 8
	)
	var y := _wall.center(piece).y
	for x: float in [ring.line_of(piece), block.get_center().x, ring.rear_x]:
		var deck := BattleSpace.project(Vector2(x, y), _wall.height)
		var order := OrderGesture.siege_order_at(_world, deck, [squad.id])
		assert_true(order != null, "x %.0f on the bastion requests a wall post" % x)
		if order != null:
			assert_eq(order.operation, SiegeCommand.Action.MOUNT)
			assert_eq(order.target, piece.index, "x %.0f" % x)
	var outside := BattleSpace.project(Vector2(ring.line_of(piece) - 80.0, y), _wall.height)
	assert_eq(SiegePicking.pick_garrison_wall(_siege, outside), -1, "the field beyond is ground")
	var place := WallPlaces.pick(_world, squad, piece.index)  # beside a tower that takes the walk
	assert_true(absi(place.x - piece.index) <= 5)
	assert_true(_siege.mount(_world, squad, _wall.segment(place.x), place.y))
	for member in squad.members:
		assert_true(
			ring.pieces.any(
				func(own: SiegeSegment) -> bool:
					return ring.rect(own).grow(1.0).has_point(member.pos)
			),
			"%s stands on the masonry" % member.pos
		)


func test_a_click_on_a_swollen_side_wall_posts_the_squad_there() -> void:
	for id: int in _siege.catalog.castles:
		_wall.reshape(_siege.catalog, id)
		var ring := _wall.ring
		for north: bool in [true, false]:
			for local in range(3, ring.side_pieces - 3):
				var x := _wall.center(ring.pieces[local]).x
				var piece := ring.side_section_at(x, north)
				var deck := BattleSpace.project(Vector2(x, ring.wall_line(piece)), _wall.height)
				assert_eq(
					SiegePicking.pick_garrison_wall(_siege, deck),
					piece.index,
					"castle %d, module %d" % [id, piece.index]
				)


func test_artillery_shares_its_horizontal_mirror_with_cannon_launches_and_picking() -> void:
	for block: SiegeSegment in [_east, _west]:
		assert_true(WallTowerWorks.build(_siege, block.index, &"cannon"))
	var east := _siege.tower_on(_east.index)
	var west := _siege.tower_on(_west.index)
	assert_true(east != null and west != null)
	if east == null or west == null:
		return
	assert_true(east.site != west.site)
	var mouths := PackedVector2Array()
	for entry: SiegeTower in [east, west]:
		var origin := entry.point(_wall)
		var foot := MarchFortress.tower_foot(_siege, entry.site)
		assert_eq(foot, BattleSpace.project(_wall.center(_wall.segment(entry.section))))
		assert_eq(MarchFortress.pick_tower_body(_siege, foot - Vector2(0.0, 65.0)), entry)
		var bearing := TowerArt.bearing(_wall, entry)
		assert_eq(bearing, signf(entry.facing().x))
		var target := origin + Vector2(bearing * 130.0, -18.0)
		var shot := SiegeShot.new(SiegeShot.Target.AREA, 0, origin, target, 6, 5, 20)
		shot.elevation = _wall.height
		shot.look = &"cannon"
		shot.bounces = true
		var muzzle := SiegeFlightArt.muzzle_offset(_siege, shot)
		assert_false(muzzle.is_zero_approx())
		var fit := FortressArtillery.fit(0, TowerArt.module_width(_siege, entry))
		var mouth := SiegeFlightArt.flight(shot, 6, muzzle)
		assert_eq(mouth, foot + Vector2(38.0 * fit.x * bearing, -99.0 - 47.0 / 3.0))
		mouths.append(mouth - foot)
		assert_eq(SiegeFlightArt.flight(shot, 11, muzzle), BattleSpace.project(shot.point))
		shot.kind = SiegeShot.Target.RICOCHET
		assert_eq(SiegeFlightArt.muzzle_offset(_siege, shot), Vector2.ZERO)
	assert_true(mouths[0].is_equal_approx(mouths[1] * Vector2(-1.0, 1.0)))


func test_catapult_cup_and_ballista_bolt_mirror_around_the_tower_pivot() -> void:
	var foot := Vector2(360.0, 440.0)
	for kind: StringName in [&"ballista", &"catapult"]:
		var body := TowerArt.artillery_body(foot, kind, TowerArt.own_picture(kind))
		var east := TowerWeaponArt.launch(kind, body)
		var west := TowerWeaponArt.launch(kind, body, foot.x, -1.0)
		assert_near(east.x + west.x, 2.0 * foot.x)
		assert_eq(east.y, west.y)
	assert_eq(SiegeView.machine_bearing(_wall, _east), 1.0)
	assert_eq(SiegeView.machine_bearing(_wall, _west), -1.0)


func test_new_west_field_moves_outskirts_but_does_not_stretch_the_existing_ground_art() -> void:
	var db := _world.db
	var original := db.siege.march_field()
	var world := SimWorld.new(db, 1907, db.siege.march_field(true, true))
	world.siege = SiegeBattle.new(db.siege, world.bounds)
	assert_near(
		original.position.x - world.bounds.position.x, 300.0 + SiegeCatalog.WEST_MARCH_EXTRA
	)
	assert_eq(original.end, world.bounds.end)
	var projected := BattleSpace.PROJECTION * world.bounds
	# The countryside begins beside the castle: the field's room north and south is its meadow.
	var band := BattleSpace.PROJECTION * world.siege.fortress.bounds
	assert_true(projected.encloses(band) and projected.size.y > band.size.y)
	var ground := StonewatchGround.new()
	ground._ready()
	ground.render_battle(projected, world, 0.0)
	var surface := ground.material as ShaderMaterial
	assert_eq(surface.get_shader_parameter("extent"), Vector2(original.size.x, band.size.y))
	assert_eq(
		surface.get_shader_parameter("field_rect"),
		Vector4(band.position.x, band.position.y, band.size.x, band.size.y)
	)
	for way in CastleWays.of(world.siege.fortress, world.siege.court):
		if way.from.x == world.siege.fortress.ring.rear_x and not way.paved:
			assert_true(way.to.x <= projected.position.x, "the west road leaves the field")
	for house in ground._country.plan.village.houses:
		assert_false(band.has_point(house.foot), "the village is not a hidden field obstacle")
	ground.free()
	var camera := BattleCamera.new()
	tree.root.add_child(camera)
	camera.field = projected
	camera.center_on(Vector2(projected.position.x - 100.0, projected.get_center().y))
	assert_eq(camera.position.x, projected.position.x)
	camera.free()


func test_minimap_and_night_light_track_actual_west_gates() -> void:
	var west_gate := _wall.ring.rear_section_at(_wall.segments[_wall.gate_index].center())
	var point := _wall.center(west_gate)
	var begin := _wall.position_on(west_gate, west_gate.band.x)
	var end := _wall.position_on(west_gate, west_gate.band.y)
	var map := Minimap.new()
	map.update_map(_world, _world.bounds, PackedInt32Array())
	assert_true(_map_segment(map, begin, end))
	assert_eq(map._bounds, _world.bounds)
	var lights := BattleAtmosphere.west_entrances(_siege)
	assert_eq(lights.x, point.x)
	assert_near(lights.y, BattleSpace.project(point).y)
	west_gate.leaves_open = true
	west_gate.grate_raised = true
	_world.tick += 1
	map.update_map(_world, _world.bounds, PackedInt32Array())
	assert_false(_map_segment(map, begin, end), "an open rear gate is not drawn as a closed wall")
	west_gate.hp = 0
	assert_eq(BattleAtmosphere.west_entrances(_siege).y, 0.0)
	assert_true(BattleAtmosphere.west_entrances(_siege).z > 0.0)
	map.free()


func test_minimap_does_not_smear_the_valley_past_its_edge() -> void:
	var map := Minimap.new()
	map.update_map(_world, _world.bounds, PackedInt32Array())
	var uv: Rect2 = map._terrain_uv
	assert_true(uv.position.x < 0.0, "the west field reaches past the valley picture")
	var area := Rect2(7, 7, 300, 180)
	var part := Minimap.terrain_part(uv, area)
	assert_eq(part.size(), 2)
	assert_true(Rect2(0, 0, 1, 1).encloses(part[1]), "only the picture's own pixels are read")
	assert_true(part[0].position.x > area.position.x, "the picture itself stops at its edge")
	assert_near(part[0].end.x, area.end.x, 0.01)
	var whole := Minimap.terrain_part(Rect2(0.2, 0.1, 0.5, 0.6), area)
	assert_eq(whole[0], area, "a field inside the picture still fills the map")
	assert_eq(Minimap.terrain_part(Rect2(1.2, 0.1, 0.5, 0.6), area).size(), 0)
	# The strip west of the picture is not a flat block: the valley goes on, reflected.
	var strips := Minimap.terrain_strips(uv, area)
	assert_true(strips.size() >= 4, "the courtyard strip is painted")
	var covered := 0.0
	for i in range(0, strips.size(), 2):
		assert_true(Rect2(0, 0, 1, 1).encloses(strips[i + 1]), "only the picture's own pixels")
		assert_near(strips[i].abs().size.x / area.size.x, strips[i + 1].size.x / uv.size.x, 0.001)
		covered += strips[i].abs().size.x
	assert_near(covered, area.size.x, 0.01)
	var west := strips[2]
	assert_true(west.size.x < 0.0, "the strip next to the edge is mirrored")
	assert_near(west.position.x, part[0].position.x, 0.01)
	assert_near(strips[3].position.x, part[1].position.x, 0.0001)
	var wide := Minimap.terrain_strips(Rect2(-1.5, 0.0, 2.0, 1.0), area)
	assert_eq(wide.size(), 8, "the picture, then mirrored, plain and mirrored again")
	assert_true(wide[4].size.x > 0.0)
	assert_near(wide[5].end.x, 0.5, 0.0001, "the plain strip continues from the far end")
	map.free()


static func _map_segment(map: Minimap, begin: Vector2, end: Vector2) -> bool:
	for i in range(0, map._wall_lines.size(), 2):
		if map._wall_lines[i] == begin and map._wall_lines[i + 1] == end:
			return true
	return false


func test_real_west_cannon_has_an_outward_shot_only_with_powder_and_a_target() -> void:
	var economy := _world.db.rules.economy
	var cost := economy.powder_per_cannon
	_world.db.rules.misfortune.jam_chance = 0.0
	_world.supplies = BattleSupplies.new({"powder": cost}, economy)
	assert_true(WallTowerWorks.build(_siege, _west.index, &"cannon"))
	var origin := _wall.center(_west)
	_world.spawn_squad(&"militia", 1, origin + Vector2(130.0, 0.0), Vector2.LEFT)
	SiegeWarfare.update(_world, _siege)
	assert_eq(_siege.shots.size(), 0, "an enemy inside the castle is outside the cannon arc")
	assert_eq(_world.supplies.powder, cost)
	_world.spawn_squad(&"militia", 1, origin + Vector2(-207.0, 0.0), Vector2.RIGHT)
	_world.supplies.powder = 0
	SiegeWarfare.update(_world, _siege)
	assert_eq(_siege.shots.size(), 0, "the visible target cannot be fired on without powder")
	_world.supplies.powder = cost
	SiegeWarfare.update(_world, _siege)
	assert_eq(_siege.shots.size(), 1, "the same cannon fires once the powder is restored")
	assert_eq(_world.supplies.powder, 0)
	if _siege.shots.is_empty():
		return
	var shot := _siege.shots[0]
	assert_eq(shot.look, &"cannon")
	assert_true(shot.point.x < origin.x)
	assert_false(SiegeFlightArt.muzzle_offset(_siege, shot).is_zero_approx())
	assert_eq(SiegeFlightArt.launch_bearing(_siege, shot), -1.0)


func test_no_dead_rampart_rows_behind_a_ring_wall() -> void:
	# Behind a ring's wall a row gave no places on the wall walk: a dead block (playtest 0.26.0).
	var works := _siege.works
	var behind := _wall.center(_east) - Vector2(_wall.half_width * 2.0, 0.0)
	assert_eq(works.attached_section(behind, false), null)
	assert_false(works.snap(behind + Vector2(-10.0, 0.0), false).is_equal_approx(behind))
	assert_eq(works.build_wall(behind, false), null, "too close to the wall to build")
	var saved := {"walls": [{"x": behind.x, "y": behind.y, "across": false, "level": 1, "hp": 50}]}
	assert_true(CampaignFort.restore_works(_siege, saved), "an old save still opens")
	assert_true(works.walls.is_empty(), "without the dead block")
