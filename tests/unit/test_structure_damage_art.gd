extends TestCase
## Damage is a reversible view stage, and a removed work is still not a simulation target.

const STAGE := StructureDamageArt.Stage


func test_exact_boundaries_even_and_odd_hp() -> void:
	for point: Array in [
		[100, 100, STAGE.INTACT],
		[99, 100, STAGE.LIGHT],
		[51, 100, STAGE.LIGHT],
		[50, 100, STAGE.HEAVY],
		[1, 100, STAGE.HEAVY],
		[0, 100, STAGE.RUIN],
		[51, 101, STAGE.LIGHT],
		[50, 101, STAGE.HEAVY],
		[1, 1, STAGE.INTACT],
		[0, 1, STAGE.RUIN]
	]:
		assert_eq(
			StructureDamageArt.stage(DataConvert.to_int(point[0]), DataConvert.to_int(point[1])),
			point[2]
		)


func test_optional_replacement_fits_pristine_canvas_and_heals_to_pristine() -> void:
	var cache := StructureDamageArt.Cache.new()
	var path := StructureDamageArt.ROOT + "keeps/test_light.png"
	var picture := ImageTexture.create_from_image(
		Image.create_empty(4, 8, false, Image.FORMAT_RGBA8)
	)
	cache.textures[path] = picture
	StructureDamageArt.active = cache
	var selected := StructureDamageArt.texture("keeps/test", STAGE.LIGHT, Vector2(4, 8))
	var wrong := StructureDamageArt.texture("keeps/test", STAGE.LIGHT, Vector2(5, 8))
	var healed := StructureDamageArt.texture("keeps/test", STAGE.INTACT, Vector2(4, 8))
	StructureDamageArt.active = null
	assert_eq(selected, picture)
	assert_eq(wrong, null)
	assert_eq(healed, null)


## A courtyard building without its pictures looks whole at half health and is gone at zero.
func test_every_courtyard_building_of_the_first_level_has_its_damage() -> void:
	for kind: String in [
		"armory",
		"barracks",
		"cathedral",
		"guild",
		"income_house",
		"infirmary",
		"market",
		"mercenary_camp",
		"quarry",
		"school",
		"smithy",
		"tiltyard",
		"war_school",
		"warehouse"
	]:
		var whole := load("res://assets/art/fortress/citadel/%s.png" % kind) as Texture2D
		for suffix: String in ["light", "heavy", "ruin"]:
			var path := "%sbuildings/%s_%s.png" % [StructureDamageArt.ROOT, kind, suffix]
			assert_true(ResourceLoader.exists(path), path)
			var hurt := load(path) as Texture2D
			assert_eq(hurt.get_size(), whole.get_size(), path)


func test_turret_replacement_leaves_only_disjoint_adjacent_wall_regions() -> void:
	var area := Rect2(0, 0, 45, 60)
	var cut := Rect2(5, 12, 13, 21)
	var strips := CastleArt.remainder(area, cut)
	assert_eq(strips.size(), 4)
	var total := cut.get_area()
	for i in strips.size():
		var strip := strips[i]
		assert_true(area.encloses(strip))
		assert_false(strip.intersects(cut))
		for j in i:
			assert_false(strip.intersects(strips[j]))
		total += strip.get_area()
	assert_eq(total, area.get_area())


func test_projection_removes_field_wall_but_view_retains_its_ruin_until_rebuild() -> void:
	var world := _world()
	var works := world.siege.works
	var at := world.siege.court + Vector2(0, 180)
	var wall := FieldWall.new(1, at, true, 100)
	works.walls.append(wall)
	var ruins := FieldDamageRuins.new()
	ruins.collect(world)
	assert_true(ruins.walls.is_empty())
	assert_true(SiegeSession.Field.apply(works, [wall.id, 0]))
	assert_true(works.walls.is_empty(), "native projection removes the solid work")
	ruins.collect(world)
	assert_eq(ruins.walls.size(), 1)
	assert_eq(ruins.walls[0], wall)
	assert_eq(wall.hp, 0)
	assert_eq(FieldWorksArt.pick_wall(world.siege, BattleSpace.project(at)), null)
	var entries := FieldWorksArt.depth_order(world.siege, [], ruins)
	assert_true(entries.any(func(row: Array) -> bool: return row[1] == wall))
	works.walls.append(FieldWall.new(2, at, true, 100))
	works.revision += 1
	ruins.collect(world)
	assert_true(ruins.walls.is_empty(), "a real replacement clears the old scenery")


func test_selling_a_standing_work_does_not_leave_a_ruin() -> void:
	var world := _world()
	var works := world.siege.works
	var wall := FieldWall.new(1, world.siege.court, true, 100)
	works.walls.append(wall)
	var ruins := FieldDamageRuins.new()
	ruins.collect(world)
	works.walls.erase(wall)
	works.revision += 1
	ruins.collect(world)
	assert_true(ruins.walls.is_empty())


func test_tower_ruin_is_a_real_work_and_removal_has_no_ghost() -> void:
	var world := _world()
	var siege := world.siege
	var works := siege.works
	var tower := SiegeTower.new(-1, siege.catalog.towers[&"arrow"], -1)
	tower.set_ground(siege.court, siege.fortress)
	works.towers.append(tower)
	var ruins := FieldDamageRuins.new()
	ruins.collect(world)
	assert_true(works.damage_tower(tower, tower.hp))
	ruins.collect(world)
	assert_eq(works.towers, [tower])
	assert_eq(tower.hp, 0)
	var entries := FieldWorksArt.depth_order(siege, [], ruins)
	assert_true(entries.any(func(row: Array) -> bool: return row[1] == tower))
	works.towers.erase(tower)
	works.revision += 1
	ruins.collect(world)
	entries = FieldWorksArt.depth_order(siege, [], ruins)
	assert_false(entries.any(func(row: Array) -> bool: return row[1] == tower))


func test_gate_pair_uses_two_independent_stages_and_rejects_overlap() -> void:
	var cells: Array = []
	for i in 16:
		cells.append([i * 21, 0, 20, 40])
	var data := {"gates": {"front9": {"world_rect": [0, -15, 20, 40], "cells": cells}}}
	var gates := CastleGatePairArt.decode(data, 1.0)
	assert_eq(gates.size(), 1)
	assert_eq(gates["front9"].cells.size(), 16)
	assert_eq(CastleGatePairArt.cell_index(3, 1), 13, "near ruin, far light")
	assert_eq(CastleGatePairArt.cell_index(1, 3), 7, "near light, far ruin")
	cells[15] = cells[0]
	assert_true(CastleGatePairArt.decode(data, 1.0).is_empty(), "overlapping resources rejected")
	cells.pop_back()
	assert_true(CastleGatePairArt.decode(data, 1.0).is_empty(), "missing state rejected")


func test_trimmed_texture_keeps_original_dimensions() -> void:
	var pixels := Image.create_empty(40, 100, false, Image.FORMAT_RGBA8)
	var packed := AtlasTexture.new()
	packed.atlas = ImageTexture.create_from_image(pixels)
	packed.region = Rect2(2, 4, 32, 90)
	packed.margin = Rect2(15, 60, 92, 82)
	packed.filter_clip = true
	assert_eq(Vector2(packed.get_size()), Vector2(124, 172))
	assert_eq(packed.margin.position, Vector2(15, 60), "original anchor offset")


func test_crown_corner_uses_approved_art_and_heals_back_to_the_original() -> void:
	var world := _world()
	var db := world.db
	var siege := SiegeBattle.new(db.siege, db.siege.march_field(true, true))
	var wall := siege.fortress
	wall.reshape(db.siege, 1)
	RingTurrets.install(siege, 1)
	world.siege = siege
	var art := CastleArt.of(wall)
	assert_true(art != null)
	if art == null:
		return
	for name: String in RingTurretLayout.CORNER_CELLS:
		var area: Rect2 = art._towers[name]
		var size := (area.size * CastleArt.density()).round()
		for damage: StructureDamageArt.Stage in [STAGE.LIGHT, STAGE.HEAVY]:
			var picture := StructureDamageArt.texture("keeps/castle_1_" + name, damage, size)
			assert_true(picture != null, "%s stage %d has an approved sprite" % [name, damage])
	var tower := siege.ring_turrets.towers[0]
	var key := siege.ring_turrets.plan[0].cell
	var region: Array[Rect2] = [art._towers[key]]
	var full := tower.max_hp(siege.catalog)
	var pristine := FortressChunks.key(world)
	tower.hp = full - 1
	var light := art._tower_patches(siege, region)
	assert_eq(light.size(), 1)
	if light.size() != 1:
		return
	assert_true(light[0].sheet.resource_path.ends_with("_light.png"))
	assert_eq(light[0].area, region[0])
	assert_true(light[0].source.has_area(), "the new crop is applied at the old anchor")
	assert_true(FortressChunks.key(world) != pristine)
	tower.hp = full / 2
	var heavy := art._tower_patches(siege, region)
	assert_eq(heavy.size(), 1)
	if heavy.size() == 1:
		assert_true(heavy[0].sheet.resource_path.ends_with("_heavy.png"))
	var curtain := wall.segment(tower.section)
	var curtain_full := curtain.hp
	curtain.hp = 0
	assert_true(CastleArt.sheet_of(wall, curtain) in [CastleArt.EVEN, CastleArt.ODD, CastleArt.ALL])
	var owned := art.areas(wall, curtain)
	assert_true(owned.any(func(area: Rect2) -> bool: return area.intersects(region[0])))
	assert_true(
		art._module_tower_patches(siege, curtain, owned).is_empty(),
		"the authored wall breach cannot be covered by a standing corner"
	)
	curtain.hp = curtain_full
	tower.hp = 0
	var ruin := art._tower_patches(siege, region)
	assert_eq(ruin.size(), 1)
	if ruin.size() == 1:
		assert_true(ruin[0].sheet.resource_path.ends_with("_fallen.webp"))
	tower.hp = full
	assert_eq(FortressChunks.key(world), pristine, "a repaired tower renders the original")
	assert_true(art._tower_patches(siege, region)[0].sheet.resource_path.ends_with("_intact.webp"))


func _world() -> SimWorld:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 41, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	return world


## The courtyard's buildings smoulder from their heavy stage on, and stop once they are mended.
func test_a_building_nearly_down_smoulders() -> void:
	var canvas := Node2D.new()
	var plot := CitadelBuildings.Plot.new()
	plot.building = SiegeBuilding.new("house", Vector2(400, 300), 100)
	plot.texture = CitadelBuildings.BUILDINGS["house"]
	plot.width = CitadelBuildings.plot_width("house")
	plot.pivot = 0.5
	var loops: Array[int] = []
	canvas.draw.connect(
		func() -> void:
			CanvasLoop.begin(0)
			var before := CanvasLoop.recorded
			CitadelBuildings.building_at(canvas, plot, 0, Color.WHITE)
			loops.append(CanvasLoop.recorded - before)
			CanvasLoop.end()
	)
	tree.root.add_child(canvas)
	for hp: int in [100, 60, 50, 0, 100]:
		plot.building.hp = hp
		canvas.queue_redraw()
		await frames(2)
	canvas.queue_free()
	await frames(1)
	assert_eq(loops, [0, 0, 1, 1, 0])
