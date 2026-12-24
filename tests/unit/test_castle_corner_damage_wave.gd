extends TestCase
## The new root-reviewed architectural corner panels preserve the real masonry's registration.
const STAGE := StructureDamageArt.Stage
const Corner = preload("res://src/view/art/castle_corner_damage_art.gd")
const BANDS: Array[StructureDamageArt.Stage] = [STAGE.LIGHT, STAGE.HEAVY, STAGE.RUIN]


func before_each() -> void:
	StructureDamageArt.active = StructureDamageArt.Cache.new()


func after_each() -> void:
	# The checks visit several castles in one process; do not retain their entire atlases.
	CastleArt._castles.clear()
	StructureDamageArt.active = null


func test_star_corner_registration() -> void:
	_castle(2)


func test_wards_corner_registration() -> void:
	_castle(3)


func test_river_corner_registration() -> void:
	_castle(4)


func test_forge_corner_registration() -> void:
	_castle(5)


func test_bridge_corner_registration() -> void:
	_castle(6)


func test_bells_corner_registration() -> void:
	_castle(7)


func _castle(id: int) -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field(true, true))
	siege.fortress.reshape(db.siege, id)
	RingTurrets.install(siege, id)
	var art := CastleArt.of(siege.fortress)
	if art == null or siege.ring_turrets == null:
		fail("castle %d must have its original atlas and real turrets" % id)
		return
	assert_eq(art._corner_ruins.size(), 4, "all four registered ruins in castle %d" % id)
	var original: Array[SiegeSegment] = siege.fortress.segments.duplicate()
	original.append_array(siege.fortress.ring.pieces)
	var ownership: Array[Rect2] = []
	for module in original:
		ownership.append_array(art.areas(siege.fortress, module))
	var count := 0
	for row in siege.ring_turrets.plan:
		if not row.pennon:
			continue
		count += 1
		_corner(siege, art, row, ownership, original)
	assert_eq(count, 4)


func _corner(
	siege: SiegeBattle,
	art: CastleArt,
	row: RingTurretLayout.Placed,
	ownership: Array[Rect2],
	modules: Array[SiegeSegment]
) -> void:
	var tower := siege.ring_turrets.towers[row.phase]
	var full := tower.max_hp(siege.catalog)
	var normal: Rect2 = art._towers[row.cell]
	var enlarged: Rect2 = art._corner_ruins.get(row.cell, Rect2())
	if not enlarged.has_area():
		fail("missing ruin map: %d/%s" % [art._shape_id, row.cell])
		return
	assert_true(enlarged.encloses(normal))
	assert_true(art._whole.encloses(enlarged))
	for i in BANDS.size():
		var band := BANDS[i]
		tower.hp = [full - 1, full / 2, 0][i] as int
		var area := enlarged if band == STAGE.RUIN else normal
		var owned: Array[Rect2] = [area]
		var patches := art._tower_patches(siege, owned)
		if patches.size() != 1:
			fail("missing corner patch: %d/%s/%d" % [art._shape_id, row.cell, band])
			continue
		var patch := patches[0]
		var path := "castle_%d_%s%s" % [art._shape_id, row.cell, StructureDamageArt.SUFFIXES[band]]
		assert_true(patch.sheet.resource_path.ends_with(path), path)
		assert_eq(patch.area, area, path)
		assert_eq(patch.source, Rect2(Vector2.ZERO, patch.sheet.get_size()), path)
		assert_true(
			_visible_owned(patch, ownership), "visible art outside module ownership: " + path
		)
		_adjacent_wall_damage(siege, art, modules, area)
	# Return to the original sheet and its old envelope.
	tower.hp = full
	var original: Array[Rect2] = [normal]
	var healed := art._tower_patches(siege, original)
	assert_eq(healed.size(), 1)
	if healed.size() == 1:
		assert_eq(healed[0].area, normal)
		assert_true(healed[0].sheet.resource_path.ends_with("_intact.webp"))


func _adjacent_wall_damage(
	siege: SiegeBattle, art: CastleArt, modules: Array[SiegeSegment], area: Rect2
) -> void:
	var touching := 0
	for module in modules:
		var owned := art.areas(siege.fortress, module)
		if not CastleArt._paints(owned, area):
			continue
		touching += 1
		var hp := module.hp
		module.hp = 0
		assert_true(
			art._module_tower_patches(siege, module, owned).is_empty(),
			"actual adjacent breach must never be repainted by a corner"
		)
		module.hp = module.max_hp / 2
		var partial := art._module_tower_patches(siege, module, owned)
		if StructureDamageArt.has_texture(art.wall_damage_key(), STAGE.HEAVY):
			assert_true(partial.is_empty(), "keep independently painted wall damage")
		else:
			assert_false(partial.is_empty(), "keep corner art below the existing crack overlay")
		module.hp = hp
	assert_true(touching > 0, "corner is assigned to the actual castle")


## All visible pixels must be in the union of module ownership. A transparent padding pixel
## may lie outside it, and only the approved <=1/2 raster pixel rounding is tolerated.
func _visible_owned(patch: CastleArt.TowerPatch, ownership: Array[Rect2]) -> bool:
	var rest: Array[Rect2] = [patch.area]
	for box in ownership:
		var next: Array[Rect2] = []
		for region in rest:
			var hit := region.intersection(box)
			if hit.has_area():
				next.append_array(CastleArt.remainder(region, hit))
			else:
				next.append(region)
		rest = next
		if rest.is_empty():
			return true
	var image := patch.sheet.get_image()
	var scale := patch.source.size / patch.area.size
	for region in rest:
		if region.size.x < 0.01 or region.size.y < 0.01:
			continue
		var a := Vector2i(((region.position - patch.area.position) * scale).floor())
		var b := Vector2i(((region.end - patch.area.position) * scale).ceil())
		var pixels := Rect2i(a, b - a).intersection(Rect2i(Vector2i.ZERO, image.get_size()))
		if pixels.has_area() and image.get_region(pixels).get_used_rect().has_area():
			return false
	return true


func test_bad_expanded_map_cannot_register_an_unrelated_gate_or_sheet() -> void:
	var authored: Dictionary[String, Rect2] = {"ne": Rect2(0, 0, 100, 100)}
	var whole := Rect2(-100, -100, 400, 400)
	var doc := {
		"density": 1.5,
		"corners": {"ne": {"world_rect": [-2, 0, 104, 160], "path": "castle_2_ne_ruin.png"}}
	}
	assert_eq(Corner.decode(doc, 2, 1.5, whole, authored).size(), 1)
	doc["corners"]["ne"]["path"] = "castle_7_ne_ruin.png"
	assert_true(Corner.decode(doc, 2, 1.5, whole, authored).is_empty())
	doc["corners"]["ne"]["path"] = "castle_2_ne_ruin.png"
	doc["corners"]["ne"]["world_rect"] = [-2, 0, 120, 200]
	assert_true(Corner.decode(doc, 2, 1.5, whole, authored).is_empty())


func test_chapel_and_four_actual_erenwald_camp_works_select_only_approved_stages() -> void:
	var chapel := CitadelBuildings.plot_texture("chapel", 1)
	for damage in BANDS:
		var picture := CitadelBuildings.damage_picture(chapel, damage)
		assert_true(picture != null, "chapel R3 stage %d" % damage)
		if picture != null:
			assert_eq(picture.get_size(), chapel.get_size())
	assert_eq(CitadelBuildings.damage_picture(chapel, STAGE.INTACT), null)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var story := StoryProfile.new()
	story.completed.append(db.story.start)
	var state := story.prepare(db, "ridge_pass")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var kit := CampFactionArt.scene_kit(state.story_id, world)
	assert_eq(kit, CampFactionArt.Kit.ERENWALD)
	var camp := world.assault_player.field_camp
	var site := StoryFieldCamp.zone(world).get_center()
	for kind in StoryFieldCamp.BUILDINGS:
		camp.place_prepaid(world, kind, site)
		_camp_work(camp.entries[kind], kit)
		# The next fixture uses the same registered footprint after the previous is destroyed.
		camp.entries[kind].destroy()


func _camp_work(machine: SiegeMachine, kit: CampFactionArt.Kit) -> void:
	var kind := machine.expedition_work
	var dressed := &"smithy" if kind == &"workshop" else kind
	var intact := CampFactionArt.texture(kit, dressed)
	var foot := BattleSpace.project(machine.pos)
	for i in BANDS.size():
		machine.hp = [machine.max_hp - 1, machine.max_hp / 2, 0][i] as int
		if machine.hp == 0:
			machine.state = SiegeMachine.State.DESTROYED
		var picture := EnemyCampArt._expedition_damage(machine, kit)
		var path := "expedition_erenwald_" + String(kind) + StructureDamageArt.SUFFIXES[BANDS[i]]
		if BANDS[i] != STAGE.RUIN:
			assert_eq(picture, null, "rejected light/heavy art must remain absent: " + path)
			continue
		assert_true(picture != null, path)
		if picture != null:
			assert_true(picture.resource_path.ends_with(path))
			assert_eq(
				CitadelBuildings.sprite_bounds(picture, foot, ExpeditionCampArt.WIDTH, 0.5),
				CitadelBuildings.sprite_bounds(intact, foot, ExpeditionCampArt.WIDTH, 0.5)
			)
	machine.hp = machine.max_hp
	machine.state = SiegeMachine.State.WORK
	assert_eq(EnemyCampArt._expedition_damage(machine, kit), null)


class CourtProbe:
	extends Node2D

	var court: CourtArt
	var works: FieldWorks
	var pieces: Array[FieldWall] = []
	var hits: int = 0
	var drew: bool = false

	func _draw() -> void:
		hits = 0
		var grounds: Array[Rect2] = []
		for wall in pieces:
			grounds.append(works.wall_rect(wall))
		for wall in pieces:
			var area := works.wall_rect(wall)
			for stage in BANDS:
				hits += int(court.paint(self, area, wall.across, Color.WHITE, grounds, stage))
		drew = true


func test_seven_castle_court_kits_use_actual_registered_two_orientation_damage() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for id in range(1, 8):
		var siege := SiegeBattle.new(db.siege, db.siege.march_field(true, true))
		siege.fortress.reshape(db.siege, id)
		var court := CourtArt.of(siege.fortress)
		assert_true(court != null, "opt-in only with all four resources for shape %d" % id)
		if court == null:
			continue
		assert_true(court._sheet.resource_path.ends_with("%d_court.webp" % id))
		assert_eq(court._density, 1.5)
		var probe := CourtProbe.new()
		probe.court = court
		probe.works = siege.works
		var bounds := siege.fortress.courtyard_bounds()
		for across: bool in [true, false]:
			var wall: FieldWall
			# Choose legal existing construction API footprints, not artificial sprite coordinates.
			for y in range(roundi(bounds.position.y + 100), roundi(bounds.end.y - 100), 80):
				for x in range(roundi(bounds.position.x + 100), roundi(bounds.end.x - 100), 80):
					wall = siege.works.build_wall(Vector2(x, y), across)
					if wall != null:
						break
				if wall != null:
					break
			assert_true(wall != null, "shape %d should admit this wall direction" % id)
			if wall != null:
				probe.pieces.append(wall)
		tree.root.add_child(probe)
		await frames(2)
		assert_true(probe.drew)
		assert_eq(probe.hits, 6, "both wall directions * three stages in %d" % id)
		probe.queue_free()
		await frames(1)
		StructureDamageArt.active = StructureDamageArt.Cache.new()
		CourtArt._castles.clear()


func test_crown_and_wards_drums_inherit_only_actual_existing_or_observed_supports() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for shape: int in [1, 3]:
		var world := SimWorld.new(db, shape, BattleSetup.FIELD)
		var siege := SiegeBattle.new(db.siege, db.siege.march_field(true, true))
		world.siege = siege
		siege.fortress.reshape(db.siege, shape)
		siege.works.raise_inner()
		var court := CourtArt.of(siege.fortress)
		assert_true(court != null)
		if court == null:
			continue
		var ruins := FieldDamageRuins.new()
		ruins.collect(world)
		var found := 0
		var margin := siege.fortress.half_width + CourtArt.TOUCH
		var center := siege.fortress.courtyard_bounds().get_center()
		for row in court._drums.size():
			var foot := center + court._drums[row]
			var support: FieldWall
			for wall in siege.works.walls:
				if siege.works.wall_rect(wall).grow(margin).has_point(foot):
					support = wall
					break
			if support == null:
				assert_eq(court.drum_stage(siege.works, foot, margin, ruins), -1)
				continue
			found += 1
			var hp := support.hp
			for stage in BANDS:
				assert_true(court.drum_picture(row, stage) != null)
			support.hp = support.max_hp - 1
			assert_eq(court.drum_stage(siege.works, foot, margin, ruins), STAGE.LIGHT)
			support.hp = support.max_hp / 2
			assert_eq(court.drum_stage(siege.works, foot, margin, ruins), STAGE.HEAVY)
			support.hp = hp
		assert_eq(found, 12 if shape == 1 else 3)
		var sample: FieldWall
		var sample_foot := Vector2.ZERO
		for point in court._drums:
			var foot := center + point
			for support in siege.works.walls:
				if siege.works.wall_rect(support).grow(margin).has_point(foot):
					sample = support
					sample_foot = foot
					break
			if sample != null:
				break
		assert_true(sample != null)
		if sample == null:
			continue
		sample.hp = 0
		siege.works.walls.erase(sample)
		siege.works.revision += 1
		ruins.collect(world)
		assert_eq(court.drum_stage(siege.works, sample_foot, margin, ruins), STAGE.RUIN)
		assert_eq(court.drum_stage(siege.works, sample_foot, margin, null), -1, "unknown history")
		# The real surviving/new support wins over a ruin; no independent drum HP.
		var new_support := siege.works.build_wall(sample.center, sample.across)
		assert_true(new_support != null)
		if new_support != null:
			ruins.collect(world)
			assert_eq(court.drum_stage(siege.works, sample_foot, margin, ruins), STAGE.INTACT)


func test_five_modular_wall_families_keep_full_logical_rank_areas() -> void:
	var atlases: Array[Texture2D] = [
		MarchFortress.ATLAS,
		MarchFortress.RING_CURTAIN,
		MarchFortress.RING_SIDE_64,
		MarchFortress.RING_FRONT_64,
		FieldWorksArt.FIELD_ATLAS
	]
	for atlas in atlases:
		for hp: int in [99, 50, 0]:
			var replacement := MarchFortress.damaged_atlas(atlas, hp, 100)
			assert_true(replacement is AtlasTexture, atlas.resource_path)
			if replacement == null:
				continue
			assert_eq(replacement.get_size(), atlas.get_size())
			for rank in 4:
				var cell := MarchFortress.cell_region(rank * 4)
				assert_true(
					Rect2(Vector2.ZERO, replacement.get_size()).encloses(cell),
					"logical rank cell stays in the same place"
				)
		assert_eq(MarchFortress.damaged_atlas(atlas, 100, 100), null)
