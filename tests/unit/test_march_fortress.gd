extends TestCase


func test_all_sixteen_baked_cells_have_an_unclipped_silhouette() -> void:
	var image := MarchFortress.ATLAS.get_image()
	var cell := Vector2i(MarchFortress.CELL * 2)
	assert_eq(image.get_size(), cell * 4)
	for i in 16:
		var origin := Vector2i(i % 4, i / 4) * cell
		var used := image.get_region(Rect2i(origin, cell)).get_used_rect()
		assert_true(used.has_area(), "empty module %d" % i)
		assert_true(
			Rect2i(Vector2i.ONE, cell - 2 * Vector2i.ONE).encloses(used), "bleeding module %d" % i
		)


func test_ring_tiles_use_the_wall_walk_height_without_clipping() -> void:
	var tile_size := Vector2i(MarchFortress.CELL * 2.0)
	var curtain := MarchFortress.RING_CURTAIN.get_image()
	var gates := MarchFortress.RING_REAR_GATEHOUSE.get_image()
	assert_eq(curtain.get_size(), tile_size * 4)
	assert_eq(gates.get_size(), tile_size * 4)
	var inset := Rect2i(Vector2i.ONE, tile_size - 2 * Vector2i.ONE)
	for index in 13:
		var cell := Rect2i(Vector2i(index % 4, index / 4) * tile_size, tile_size)
		var area := gates.get_region(cell).get_used_rect()
		assert_true(area.has_area() and inset.encloses(area), "rear gate state %d" % index)
	var corners := MarchFortress.RING_CORNERS.get_image()
	assert_eq(corners.get_size(), tile_size * 4)
	for index in 17:
		var atlas := curtain if index == 16 else corners
		var cell := Rect2i(Vector2i(index % 4, index / 4 % 4) * tile_size, tile_size)
		var tile := atlas.get_region(cell)
		var area := tile.get_used_rect()
		assert_true(area.has_area() and inset.encloses(area), "clipped tile %d" % index)
		# Both sides of the full-width walk remain solid at 80 world-unit height.
		for side: float in [-1.0, 1.0]:
			var at := BattleSpace.project(Vector2(0.0, side * 21.0), 80.0)
			var paving := tile.get_pixelv(Vector2i((MarchFortress.FOOT + at) * 2.0))
			assert_true(paving.a > 0.90, "ring walk too narrow: tile %d" % index)


func test_each_ring_corner_shows_its_face_only_south_of_the_courtyard() -> void:
	# North of the courtyard the rear and front walls run on south over the corner's face:
	# the corner shows only its walk. A south corner carries the bottom run's coursed face.
	var tile_size := Vector2i(MarchFortress.CELL * 2.0)
	var corners := MarchFortress.RING_CORNERS.get_image()
	var below := Vector2i((MarchFortress.FOOT + BattleSpace.project(Vector2(0, 32), 30.0)) * 2.0)
	for rank in 4:
		for corner in 4:
			var cell := MarchFortress.corner_cell(corner, rank)
			assert_eq(cell, rank * 4 + corner)
			var origin := Vector2i(cell % 4, cell / 4) * tile_size
			var face := corners.get_pixelv(origin + below).a
			if corner < 2:
				assert_true(face < 0.1, "north corner %d shows a face" % cell)
			else:
				assert_true(face > 0.9, "south corner %d has no face" % cell)


func test_gate_and_curtain_join_with_paving_at_the_playable_walk_height() -> void:
	# The walk is limestone flagstones (0.20.0), not timber: opaque, warm grey-buff stone.
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var height := db.siege.number("wall_height")
	var half_span := db.siege.number("section_depth") * 0.5
	for atlas: Texture2D in [MarchFortress.ATLAS, MarchFortress.GATEHOUSE]:
		var image := atlas.get_image()
		for offset: float in [-6.0, -10.0, 10.0, 6.0]:
			var band_end := signf(offset) * half_span - offset
			var pixel := Vector2i(
				(MarchFortress.FOOT + BattleSpace.project(Vector2(7, band_end), height)) * 2
			)
			var stone := image.get_pixelv(pixel)
			assert_true(stone.a > 0.95 and stone.r >= stone.g and stone.g > stone.b + 0.02)
			assert_true(stone.r - stone.g < 0.09, "paving, not timber: %s" % stone)


func test_foundations_and_ramparts_share_the_battle_light() -> void:
	var night := Color(0.64, 0.73, 0.90, 0.64)
	assert_true(MarchFortress.stone_tint(night).is_equal_approx(Color(night, 1.0)))
	var captured := Color("eab6aa") * Color(night, 1.0)
	assert_true(MarchFortress.stone_tint(night, true).is_equal_approx(captured))


func test_masonry_ranks_keep_the_walk_and_switch_to_the_same_breach() -> void:
	var image := MarchFortress.ATLAS.get_image()
	var size := Vector2i(MarchFortress.CELL * 2)
	var baseline := image.get_region(Rect2i(Vector2i.ZERO, size))
	var width := baseline.get_used_rect()
	for rank in KeepWorks.MAX_RANK + 1:
		var intact := MarchFortress.wall_cell(SiegeSegment.State.INTACT, rank)
		var damaged := MarchFortress.wall_cell(SiegeSegment.State.DAMAGED, rank)
		var critical := MarchFortress.wall_cell(SiegeSegment.State.CRITICAL, rank)
		assert_eq(intact, rank * 4)
		assert_eq(damaged, intact + 1)
		assert_eq(critical, intact + 2)
		assert_eq(MarchFortress.wall_cell(SiegeSegment.State.BREACHED, rank), 3)
		for cell: int in [intact, damaged, critical]:
			var origin := Vector2i(cell % 4, cell / 4) * size
			var tile := image.get_region(Rect2i(origin, size))
			var used := tile.get_used_rect()
			assert_true(used.position.x >= width.position.x - 4, str(cell))
			assert_true(used.end.x <= width.end.x + 4, str(cell))
			for end_y: float in [-57.0, 57.0]:
				var at := BattleSpace.project(Vector2(7, end_y), 80.0)
				var wood := tile.get_pixelv(Vector2i((MarchFortress.FOOT + at) * 2.0))
				assert_true(wood.a > 0.95 and wood.r > wood.b + 0.09, str(cell))
		if rank > 0:
			var upgraded := image.get_region(Rect2i(Vector2i(0, rank) * size, size))
			assert_true(upgraded.get_data() != baseline.get_data(), str(rank))


func test_ram_has_one_contact_at_each_real_blow_and_none_on_arrival() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var ram := SiegeMachine.new(1, db.siege.machines[&"ram"], 2, Vector2.ZERO)
	ram.state = SiegeMachine.State.WORK
	ram.ready_at = 101 + ram.profile.period
	assert_eq(SiegeEngineArt.work_age(ram, 101), -1)
	ram.shots = 1
	assert_eq(SiegeEngineArt.work_age(ram, 101), 0)
	assert_eq(MarchFortress.ram_shift(ram, 101), -17.0)
	assert_eq(SiegeEngineArt.work_age(ram, 108), 7)
	assert_true(MarchFortress.ram_shift(ram, 102) > MarchFortress.ram_shift(ram, 101))
	assert_true(MarchFortress.ram_shift(ram, 102) < MarchFortress.ram_shift(ram, 108))
	assert_true(MarchFortress.ram_shift(ram, ram.ready_at - 8) > 0)
	ram.state = SiegeMachine.State.DESTROYED
	assert_eq(SiegeEngineArt.work_age(ram, 108), -1)
	assert_eq(MarchFortress.ram_shift(ram, 108), 0.0)


func test_painted_towers_keep_a_contact_foot_and_a_distinct_cast_silhouette() -> void:
	var towers := TowerArt.STRUCTURES.get_image()
	var shadows := TowerArt.SHADOWS.get_image()
	assert_eq(towers.get_size(), Vector2i(TowerArt.CELL * Vector2(4, 2)))
	assert_eq(shadows.get_size(), Vector2i(TowerArt.SHADOW_CELL * Vector2(4, 2)))
	var silhouettes: Array[Rect2i] = []
	for value in TowerArt.Kind.size():
		var kind := value as TowerArt.Kind
		var art := towers.get_region(Rect2i(TowerArt.region(kind, TowerArt.CELL)))
		var shade := shadows.get_region(Rect2i(TowerArt.region(kind, TowerArt.SHADOW_CELL)))
		assert_true(art.get_used_rect().has_area(), str(kind))
		silhouettes.append(art.get_used_rect())
		var anchor := Vector2i(TowerArt.SHADOW_FOOT)
		assert_true(shade.get_pixelv(anchor).a > 0.45, str(kind))
		assert_true(shade.get_used_rect().end.x > anchor.x + 82, str(kind))
		assert_eq(shade.get_pixel(0, 0).a, 0.0)
	for i in silhouettes.size():
		assert_eq(silhouettes.count(silhouettes[i]), 1)


func test_tower_variant_follows_weapon_and_ruin_without_moving_the_site() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var bow := SiegeTower.new(2, db.siege.towers[&"arrow"])
	var cannon := SiegeTower.new(2, db.siege.towers[&"cannon"])
	assert_eq(TowerArt.variant(bow), TowerArt.Kind.ARROW)
	assert_eq(TowerArt.variant(cannon), TowerArt.Kind.GUN)
	var at := Vector2(1037, 98)
	cannon.upgrade(SiegeTower.Branch.POWER, db.siege)
	var scale := TowerArt.scale_for(cannon)
	var image := TowerArt.rect(at, TowerArt.CELL, TowerArt.FOOT, scale)
	var shade := TowerArt.rect(at, TowerArt.SHADOW_CELL, TowerArt.SHADOW_FOOT, scale)
	assert_eq(image.position + TowerArt.FOOT * scale, at)
	assert_eq(shade.position + TowerArt.SHADOW_FOOT * scale, at)
	cannon.hp = 1
	assert_eq(TowerArt.variant(cannon), TowerArt.Kind.GUN)
	cannon.hp = 0
	assert_eq(TowerArt.variant(cannon), TowerArt.Kind.RUIN)


func test_gate_frames_select_both_barriers_and_the_damage_state() -> void:
	var gate := SiegeSegment.new(6, Vector2(768, 896), 650, true)
	assert_eq(MarchFortress.gate_cell(gate), 1)
	gate.leaves_open = true
	assert_eq(MarchFortress.gate_cell(gate), 0)
	gate.grate_raised = false
	assert_eq(MarchFortress.gate_cell(gate), 2)
	gate.leaves_open = false
	assert_eq(MarchFortress.gate_cell(gate), 3)
	gate.hp = 300
	assert_eq(MarchFortress.gate_cell(gate), 7)
	gate.hp = 200
	assert_eq(MarchFortress.gate_cell(gate), 11)
	gate.hp = 0
	assert_eq(MarchFortress.gate_cell(gate), MarchFortress.GATE_BREACH)


func test_gatehouse_matches_the_wall_width_and_shows_barriers_from_above() -> void:
	var image := MarchFortress.GATEHOUSE.get_image()
	var size := Vector2i(MarchFortress.CELL * 2.0)
	var gutter := Rect2i(Vector2i.ONE, size - Vector2i(2, 2))
	var wall := MarchFortress.ATLAS.get_image()
	var wall_bounds := wall.get_region(Rect2i(Vector2i.ZERO, size)).get_used_rect()
	var roof_high: int = 0
	var frames: Array[Image] = []
	for i in MarchFortress.GATE_BREACH + 1:
		var tile := image.get_region(Rect2i(Vector2i(i % 4, i / 4) * size, size))
		var used := tile.get_used_rect()
		assert_true(used.has_area() and gutter.encloses(used), str(i))
		assert_true(used.position.x >= wall_bounds.position.x - 4, str(i))
		# The twin towers stand out before the gate (MarchFortress.GATE_TOWER_REACH).
		var reach := roundi((MarchFortress.GATE_TOWER_REACH - 31.5) * 2.0)
		assert_true(used.end.x <= wall_bounds.end.x + reach + 4, str(i))
		if i == 0:
			roof_high = used.position.y
		if i > 0 and i < 4:
			assert_true(absi(used.position.y - roof_high) <= 1, str(i))
		frames.append(tile)
	var ruin := frames[MarchFortress.GATE_BREACH]
	assert_true(ruin.get_used_rect().position.y > roof_high + 80)
	var well := Rect2i(186, 184, 29, 78)
	var grate := Rect2i(225, 164, 15, 95)
	for base in range(0, MarchFortress.GATE_BREACH, 4):
		assert_true(_changed_gate_pixels(frames[base], frames[base + 1], well) >= 200)
		assert_true(_changed_gate_pixels(frames[base + 2], frames[base + 3], well) >= 200)
		assert_true(_changed_gate_pixels(frames[base], frames[base + 2], grate) >= 200)
		assert_true(_changed_gate_pixels(frames[base + 1], frames[base + 3], grate) >= 200)


func _changed_gate_pixels(a: Image, b: Image, area: Rect2i) -> int:
	var changed := 0
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var before := a.get_pixel(x, y).get_luminance()
			var after := b.get_pixel(x, y).get_luminance()
			changed += int(absf(before - after) > 0.16)
	return changed


func test_trap_art_covers_its_projected_footprint_and_uses_readable_states() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var seen: Array[Texture2D] = []
	for profile: SiegeProfile in db.siege.traps.values():
		var trap := SiegeTrap.new(2, profile, Vector2(1232, 401))
		var area := MarchFieldworks.footprint(trap)
		var texture := MarchFieldworks.texture_for(trap, false)
		var image := texture.get_image()
		assert_true(area.get_center().is_equal_approx(BattleSpace.project(trap.position)))
		assert_true(
			area.size.is_equal_approx(Vector2(2.0, 2.0 * BattleSpace.DEPTH) * profile.reach)
		)
		assert_true(image.get_used_rect().has_area() and not seen.has(texture), str(profile.id))
		seen.append(texture)
		if profile.mode == &"moat":
			assert_eq(MarchFieldworks.texture_for(trap, true), MarchFieldworks.ICE)
		elif profile.mode == &"mine":
			trap.spent = true
			assert_eq(MarchFieldworks.texture_for(trap, false), MarchFieldworks.CRATER)

		elif profile.mode == &"tar":
			trap.spent = true
			assert_eq(MarchFieldworks.texture_for(trap, false), MarchFieldworks.ASH)


func test_bastion_masonry_matches_the_curtain_depth_without_losing_height() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field())
	var section := siege.fortress.segments[1]
	assert_true(WallTowerWorks.build(siege, section.index, &"arrow"))
	var tower := siege.tower_on(section.index)
	if tower == null:
		fail("no integrated tower")
		return
	var foot := MarchFortress.tower_foot(siege, tower.site)
	var width := TowerArt.module_width(siege, tower)
	var fit := TowerArt.tower_body(foot, tower, width)
	var normal := TowerArt.tower_body(foot, tower)
	var alpha := TowerArt.CELL_SILHOUETTES[TowerArt.variant(tower)]
	var scale := fit.size.x / TowerArt.CELL.x
	assert_near(fit.position.x + alpha.x * scale, foot.x - siege.fortress.half_width, 0.01)
	assert_near(fit.position.x + alpha.y * scale, foot.x + siege.fortress.half_width, 0.01)
	assert_near(fit.size.y, normal.size.y, 0.01)
