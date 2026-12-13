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


## A playtest: soldiers now and then turned into black silhouettes with red cloth, the team
## mask drawn in place of the atlas (a GPU mixed up the shader's two samplers). The shader
## reads one sheet: the atlas on the left half, the mask on the right.
func test_soldiers_read_atlas_and_mask_from_one_sheet() -> void:
	var shader := load("res://src/view/art/soldiers.gdshader") as Shader
	assert_false(shader.code.contains("sampler2D"), "TEXTURE is the only sampler")
	for kind: StringName in [&"pikeman", &"scout_rider"]:
		var sheet := ArmySpriteCatalog.sheet(kind)
		assert_true(sheet == ArmySpriteCatalog.sheet(kind), "one sheet while it is in use")
		var both := sheet.get_image()
		var atlas := ArmySpriteCatalog.texture(kind, false).get_image()
		var mask := ArmySpriteCatalog.texture(kind, true).get_image()
		atlas.convert(Image.FORMAT_RGBA8)
		mask.convert(Image.FORMAT_RGBA8)
		var size := atlas.get_size()
		assert_eq(both.get_size(), Vector2i(size.x * 2, size.y), str(kind))
		for probe: Vector2i in [Vector2i(64, 100), Vector2i(70, 80), Vector2i(260, 90)]:
			assert_eq(both.get_pixelv(probe), atlas.get_pixelv(probe), "%s atlas" % kind)
			var right := probe + Vector2i(size.x, 0)
			assert_eq(both.get_pixelv(right), mask.get_pixelv(probe), "%s mask" % kind)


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
