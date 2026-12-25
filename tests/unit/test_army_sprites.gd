extends TestCase
## Validates the imported sprite atlas contract and the view's animation state transitions.


func test_ground_units_have_complete_imported_atlases() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var cell := Vector2i(ArmySpriteCatalog.CELL)
	for kind: StringName in ArmySpriteCatalog.KINDS:
		var expected := cell * Vector2i(SliceRig.FRAMES, ArmySpriteCatalog.row_count(kind))
		assert_true(db.has_unit(kind), str(kind))
		var def := db.get_unit(kind)
		assert_true(not def.has_tag(&"flyer"), str(kind))
		assert_eq(ArmySpriteCatalog.model(def), kind)
		var atlas := ArmySpriteCatalog.texture(kind, false).get_image()
		var mask := ArmySpriteCatalog.texture(kind, true).get_image()
		assert_eq(atlas.get_size(), expected, str(kind))
		assert_eq(mask.get_size(), expected, str(kind))
		_check_tiles(kind, atlas, mask, cell)
	for look: StringName in ArmySpriteCatalog.LOOKS:
		var expected := cell * Vector2i(SliceRig.FRAMES, ArmySpriteCatalog.row_count(look))
		var atlas := ArmySpriteCatalog.texture(look, false).get_image()
		var mask := ArmySpriteCatalog.texture(look, true).get_image()
		assert_eq(atlas.get_size(), expected, str(look))
		assert_eq(mask.get_size(), expected, str(look))
		_check_tiles(look, atlas, mask, cell)


func test_render_texture_pairs_every_pose_with_its_exact_team_mask() -> void:
	for kind: StringName in [&"pikeman", &"arquebusier", &"captain_mounted"]:
		var body := ArmySpriteCatalog.texture(kind, false).get_image()
		var mask := ArmySpriteCatalog.texture(kind, true).get_image()
		body.convert(Image.FORMAT_RGBA8)
		mask.convert(Image.FORMAT_RGBA8)
		var atlas := FullCells.atlas(kind)
		var size := body.get_size()
		var height := int(ArmySpriteCatalog.CELL.y) * ArmySpriteCatalog.atlas_row_count(kind)
		assert_eq(atlas.get_size(), Vector2i(size.x * 2, height), str(kind))
		var actual_body := atlas.get_region(Rect2i(Vector2i.ZERO, size))
		var actual_mask := atlas.get_region(Rect2i(Vector2i(size.x, 0), size))
		# The importer spreads colour under transparent pixels, where nobody sees it.
		for picture: Image in [body, mask, actual_body, actual_mask]:
			picture.premultiply_alpha()
		assert_true(actual_body.get_data() == body.get_data(), "%s body remains unchanged" % kind)
		assert_true(actual_mask.get_data() == mask.get_data(), "%s keeps all dye weights" % kind)


## Out of date: godot --headless --path . -s res://tools/art/army_cells.gd
func test_the_table_of_cells_is_that_of_the_pictures() -> void:
	const Cells := preload("res://tools/art/army_cells.gd")
	var kinds := Cells.kinds()
	assert_eq(ArmyCells.TABLE.size(), kinds.size())
	for kind in kinds:
		assert_eq(
			str(ArmyCells.TABLE.get(kind)), str(ArmySpriteCatalog.measure(kind)), String(kind)
		)


## The cells of a battle atlas are cut to what is painted: at least a fifth of the video memory
## of a type on foot, and nothing of the ground shadow (in soldiers.gdshader) is lost.
func test_battle_atlases_carry_no_empty_margins() -> void:
	for kind: StringName in [&"swordsman", &"pikeman", &"archer", &"gendarme"]:
		var drawn := ArmySpriteCatalog.render_texture(kind)
		var part := ArmySpriteCatalog.trim(kind)
		var rows := ArmySpriteCatalog.atlas_row_count(kind)
		assert_eq(Vector2i(drawn.get_size()), part.size * Vector2i(SliceRig.FRAMES * 2, rows))
		var mounted := kind in ArmySpriteCatalog.CAVALRY
		var shadow := ArmySpriteCatalog.SHADOW_MOUNTED if mounted else ArmySpriteCatalog.SHADOW
		assert_true(part.encloses(shadow), "%s keeps its shadow" % kind)
		var share := float(part.get_area()) / ArmySpriteCatalog.CELL.x / ArmySpriteCatalog.CELL.y
		assert_true(share < (0.95 if mounted else 0.8), "%s takes %.2f of a cell" % [kind, share])


## A GPU divides floats by a reciprocal: mod(12.0, 6.0) can give 6.0 and floor(12.0 / 6.0) 1.0,
## so frame 0 of a pose sampled the dye mask half (black soldiers that flicker on real cards,
## never under the software renderer). The frame's cell must come from integer arithmetic.
func test_the_soldier_shader_finds_the_frame_cell_with_integers() -> void:
	var code := (load("res://src/view/art/soldiers.gdshader") as Shader).code
	assert_true(not code.contains("mod(frame"), "no float modulo for the atlas cell")
	assert_true(not code.contains("floor(frame /"), "no float division for the atlas row")
	assert_true(code.contains("int frame = int("), "the frame index is an integer")
	assert_true(code.contains("frame % columns"), "the column is an integer remainder")
	assert_true(code.contains("frame / columns"), "the row is an integer quotient")


func test_each_enemy_captain_has_five_faction_looks() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for kind: StringName in [&"drill_captain", &"war_captain", &"shield_captain"]:
		var def := db.get_unit(kind)
		var looks: Dictionary[StringName, bool] = {}
		for look in ArmySpriteCatalog.LOOK_SUFFIX.size():
			looks[ArmySpriteCatalog.captain_model(def, look)] = true
		assert_eq(looks.size(), 5, str(kind))


func test_each_unit_definition_has_its_own_rendered_sprite() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var flyers := FlyerArt.new()
	assert_true(db.is_valid())
	for def: UnitDef in db.units.values():
		if def.has_tag(&"flyer"):
			assert_true(flyers.has_sprite(def.id), str(def.id))
		elif def.id == PlayerCaptainDeployment.UNIT:
			# The synthetic body has no independent look. Its signed deployment record
			# supplies the officer atlas, or the standard captain is the placeholder.
			assert_eq(ArmySpriteCatalog.model(def), &"captain")
		elif ArmySpriteCatalog.STAND_INS.has(def.id):
			# A mercenary waiting for its own atlas wears a painted one, never the fallback.
			assert_false(ArmySpriteCatalog.KINDS.has(def.id), str(def.id))
			assert_true(ArmySpriteCatalog.painted(ArmySpriteCatalog.model(def)), str(def.id))
		else:
			assert_eq(ArmySpriteCatalog.model(def), def.id, str(def.id))
			assert_true(ArmySpriteCatalog.texture(def.id, false) != null, str(def.id))


func test_infantry_idle_has_two_grounded_feet_without_vertical_drift() -> void:
	var tile_size := Vector2i(ArmySpriteCatalog.CELL)
	var foot := Vector2i(ArmySpriteCatalog.FOOT)
	for kind: StringName in ArmySpriteCatalog.KINDS:
		if kind in ArmySpriteCatalog.CAVALRY:
			continue
		var image := ArmySpriteCatalog.texture(kind, false).get_image()
		var bottom := 0
		for frame in SliceRig.FRAMES:
			var tile := image.get_region(Rect2i(Vector2i(frame * tile_size.x, 0), tile_size))
			var runs := 0
			var width := 0
			for x in range(foot.x - 30, foot.x + 32):
				var visible := false
				for y in range(foot.y - 3, foot.y):
					visible = visible or tile.get_pixel(x, y).a >= 0.63
				if visible:
					width += 1
				else:
					runs += int(width >= 3)
					width = 0
			assert_eq(runs, 2, "%s idle frame %d" % [kind, frame])
			if frame == 0:
				bottom = tile.get_used_rect().end.y
			assert_eq(tile.get_used_rect().end.y, bottom, str(kind))


func test_flight_tuck_moves_the_feet_inside_the_leg_region() -> void:
	var profile := FlyerArt.Profile.new(
		FlyerArt.HARPY, 68.0, Vector2(0.44, 0.63), Vector3(0.37, 0.68, 0.18), 36.0, 12.0
	)
	var open := FlyerArt._mesh(profile, 1.15 - PI * 0.5)
	var tucked := FlyerArt._mesh(profile, 1.15 + PI * 0.5)
	var open_vertices: PackedVector2Array = open.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var tucked_vertices: PackedVector2Array = tucked.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var feet := 7 * (FlyerArt.COLUMNS + 1) + 3
	var outside := 7 * (FlyerArt.COLUMNS + 1) + 7
	assert_true(tucked_vertices[feet].y < open_vertices[feet].y - 1.0)
	assert_true(tucked_vertices[feet].x < open_vertices[feet].x - 1.0)
	assert_true(tucked_vertices[outside].is_equal_approx(open_vertices[outside]))


func test_events_play_attack_and_hit_from_first_to_last_frame() -> void:
	var layer := SoldierArt.new()
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var attacker := SimUnit.new(1, db.get_unit(&"militia"), 0, Vector2.ZERO)
	var target := SimUnit.new(2, db.get_unit(&"bone_guard"), 1, Vector2.ZERO)
	var events: Array[SimEvent] = [SimEvent.between(SimEvent.Type.SWING, attacker, target)]
	layer.events(events, 24)
	assert_eq(_index(layer.unit_frame(attacker, 24)), _tile(SliceRig.Pose.ATTACK, 0))
	assert_eq(_index(layer.unit_frame(attacker, 33)), _tile(SliceRig.Pose.ATTACK, 5))
	events.assign([SimEvent.between(SimEvent.Type.HIT, target, attacker)])
	layer.events(events, 34)
	var hit := layer.unit_frame(attacker, 34)
	assert_eq(hit.b, 1.0)
	assert_eq(_index(hit), _tile(SliceRig.Pose.HIT, 0))
	assert_eq(_index(layer.unit_frame(attacker, 39)), _tile(SliceRig.Pose.HIT, 5))
	layer.events([], 40)
	assert_true(_index(layer.unit_frame(attacker, 40)) < SliceRig.FRAMES)
	layer.free()


func test_motion_and_reload_select_the_expected_rows() -> void:
	var layer := SoldierArt.new()
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var shooter := SimUnit.new(8, db.get_unit(&"musketeer"), 1, Vector2.ZERO)
	shooter.cooldown_ticks = shooter.def.attack_interval_ticks
	assert_eq(_index(layer.unit_frame(shooter, 8)), _tile(SliceRig.Pose.RELOAD, 0))
	shooter.cooldown_ticks = 1
	assert_eq(_index(layer.unit_frame(shooter, 44)), _tile(SliceRig.Pose.RELOAD, 5))
	shooter.velocity = Vector2(20, 0)
	var walking := layer.unit_frame(shooter, 32)
	assert_eq(_index(walking) / SliceRig.FRAMES, SliceRig.Pose.WALK as int)
	assert_eq(walking.g, 1.0)
	shooter.velocity = Vector2.ZERO
	shooter.cooldown_ticks = 0
	shooter.state = SimUnit.State.ATTACKING
	assert_eq(_index(layer.unit_frame(shooter, 44)) / SliceRig.FRAMES, SliceRig.Pose.READY as int)
	layer.free()


func test_only_mounted_atlases_select_gallop_when_moving_at_speed() -> void:
	var layer := SoldierArt.new()
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for kind in ArmySpriteCatalog.CAVALRY:
		var def := _mounted_general_def(db) if kind == &"captain_mounted" else db.get_unit(kind)
		var rider := SimUnit.new(1, def, 0, Vector2.ZERO)
		rider.velocity = Vector2(rider.def.speed, 0)
		assert_eq(_index(layer.unit_frame(rider, 12)) / SliceRig.FRAMES, SliceRig.Pose.WALK as int)
		rider.run_ticks = 4
		var running := _index(layer.unit_frame(rider, 12))
		assert_eq(running / SliceRig.FRAMES, ArmySpriteCatalog.GALLOP_ROW)
		assert_true(running != _index(layer.unit_frame(rider, 14)), str(kind))
		rider.velocity *= 0.4
		assert_eq(_index(layer.unit_frame(rider, 14)) / SliceRig.FRAMES, SliceRig.Pose.WALK as int)
		rider.velocity = Vector2.ZERO
		assert_eq(_index(layer.unit_frame(rider, 16)) / SliceRig.FRAMES, SliceRig.Pose.IDLE as int)
	layer.free()


func test_player_general_uses_the_mounted_art_without_replacing_the_legacy_model() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var foot := db.get_unit(&"captain")
	var mounted := _mounted_general_def(db)
	assert_eq(ArmySpriteCatalog.model(foot), &"captain")
	assert_eq(ArmySpriteCatalog.row_count(&"captain"), SliceRig.Pose.size())
	assert_eq(ArmySpriteCatalog.model(mounted), &"captain_mounted")
	assert_eq(ArmySpriteCatalog.row_count(&"captain_mounted"), ArmySpriteCatalog.GALLOP_ROW + 1)
	assert_false(SoldierArt._legacy_rider(mounted))


static func _mounted_general_def(db: GameDB) -> UnitDef:
	var def := db.get_unit(&"captain").scaled(100, 100, 100, 100)
	var tags := def.tags.duplicate()
	tags.erase(&"infantry")
	tags.append(&"cavalry")
	def.tags = tags
	return def


func _check_tiles(kind: StringName, atlas: Image, mask: Image, cell: Vector2i) -> void:
	var safe := Rect2i(Vector2i.ONE, cell - Vector2i(2, 2))
	for pose in ArmySpriteCatalog.row_count(kind):
		var first := PackedByteArray()
		var changed := false
		for frame in SliceRig.FRAMES:
			var clip := Rect2i(Vector2i(frame, pose) * cell, cell)
			var tile := atlas.get_region(clip)
			var coverage := tile.get_used_rect()
			assert_true(coverage.has_area() and safe.encloses(coverage), str(kind))
			assert_eq(coverage, mask.get_region(clip).get_used_rect(), str(kind))
			var pixels := tile.get_data()
			if frame == 0:
				first = pixels
			else:
				changed = changed or pixels != first
		if pose != SliceRig.Pose.READY:
			assert_true(changed, "%s pose %d" % [kind, pose])


static func _index(data: Color) -> int:
	return roundi(data.r * 255.0)


static func _tile(pose: SliceRig.Pose, frame: int) -> int:
	return int(pose) * SliceRig.FRAMES + frame
