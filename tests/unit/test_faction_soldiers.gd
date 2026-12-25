extends TestCase
## Presentation context for the two human cultures. Simulation data and the
## recorded setup are unchanged; the same unit type may wear different atlases.


func test_culture_follows_the_player_in_both_directions() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 41, Rect2(0, 0, 1000, 1000))
	var replay := Replay.new()
	var no_campaign := SoldierAttackArt.bind(world, replay)
	assert_eq(no_campaign.cultures, PackedStringArray(["", ""]))
	replay.setup = {"campaign": {"mission": db.story.start}}
	var before := replay.to_json()
	var defender := SoldierAttackArt.bind(world, replay)
	assert_eq(defender.cultures, PackedStringArray(["erenwald", "sarven"]))
	world.attacker_controlled = true
	var attacker := SoldierAttackArt.bind(world, replay)
	assert_eq(attacker.cultures, PackedStringArray(["sarven", "erenwald"]))
	assert_eq(replay.to_json(), before, "only the visual context changed")
	assert_eq(attacker.culture_model(db.get_unit(&"gendarme"), 1), &"gendarme")
	assert_eq(attacker.culture_model(db.get_unit(&"bone_guard"), 0), &"bone_guard")


func test_native_and_gd_batch_keys_keep_same_type_separate() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 42, Rect2(0, 0, 1000, 1000))
	var replay := Replay.new()
	replay.setup = {"campaign": {"mission": db.story.start}}
	var art := SoldierArt.new()
	art._attack_art = SoldierAttackArt.bind(world, replay)
	var def := db.get_unit(&"swordsman")
	var left := art._batch_for(def, 0)
	var right := art._batch_for(def, 1)
	assert_true(left != null and right != null)
	assert_true(art._batch_map(0).has(def) and art._batch_map(1).has(def))
	assert_eq(art._batch_for(def, 0), left)
	assert_eq(art._batch_for(def, 1), right)
	art.free()


func test_complete_looks_pack_each_frame_without_losing_pixels_or_foot() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for kind: StringName in [
		&"swordsman",
		&"archer",
		&"spearman",
		&"pikeman",
		&"pavise",
		&"rondashier",
		&"militia",
		&"halberdier",
		&"crossbowman",
		&"greatsword",
		&"swordmaster",
		&"drill_captain",
		&"war_captain",
		&"arquebusier",
		&"slinger",
		&"billman",
		&"standard",
		&"drummer",
		&"medic",
		&"sapper",
		&"shield_captain",
		&"saboteur",
		&"routier",
		&"gallowglass",
		&"landsknecht",
		&"longbowman",
		&"arbalester",
		&"janissary",
		&"grenadier",
		&"musketeer"
	]:
		var def := db.get_unit(kind)
		for culture: String in ArmySpriteCatalog.CULTURES:
			var appearance := ArmySpriteCatalog.faction_model(def, culture)
			assert_eq(appearance, StringName(culture + "/" + String(kind)))
			if appearance != StringName(culture + "/" + String(kind)):
				continue
			var crop := ArmySpriteCatalog.crop_of(appearance)
			assert_true(crop.size.x * crop.size.y < 192 * 144)
			assert_true(crop.encloses(ArmySpriteCatalog.FACTION_SHADOW))
			assert_eq(
				ArmySpriteCatalog.render_foot(appearance) + Vector2(crop.position),
				ArmySpriteCatalog.FOOT
			)
			assert_eq(ArmySpriteCatalog.atlas_row_count(appearance), 24)
			assert_eq(ArmySpriteCatalog.view_rows(appearance), Vector2i(8, 16))
			assert_eq(ArmySpriteCatalog.view_attack2_rows(appearance), Vector2i(15, 23))
			var joined := ArmySpriteCatalog.render_texture(appearance).get_image()
			joined.convert(Image.FORMAT_RGBA8)
			assert_eq(joined.get_size(), crop.size * Vector2i(12, 24))
			var prefix := ArmySpriteCatalog._faction_path(appearance)
			var suffixes: Array[String] = [
				"", "_attack2", "_front", "_front_attack2", "_back", "_back_attack2"
			]
			var offsets: Array[int] = [0, 7, 8, 15, 16, 23]
			for i in suffixes.size():
				var count := 1 if str(suffixes[i]).ends_with("attack2") else 7
				for half in 2:
					var suffix := "_atlas.png" if half == 0 else "_mask.png"
					var original := ArmySpriteCatalog._view_image(prefix + suffixes[i] + suffix)
					for row in count:
						for col in 6:
							var from := Vector2i(col * 192, row * 144) + crop.position
							var to := crop.size * Vector2i(col + 6 * half, offsets[i] + row)
							var expected := original.get_region(Rect2i(from, crop.size))
							var actual := joined.get_region(Rect2i(to, crop.size))
							assert_true(
								expected.get_data() == actual.get_data(),
								"%s %s row %d col %d" % [appearance, suffixes[i], row, col]
							)


func test_same_type_opponents_match_in_both_renderers() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 43, Rect2(-800, -800, 1600, 1600))
	world.spawn_squad(&"swordsman", 0, Vector2(0, -130), Vector2.DOWN)
	world.spawn_squad(&"swordsman", 1, Vector2(0, 130), Vector2.UP)
	# A former proxy and its original troop must keep separate visible batches.
	world.spawn_squad(&"routier", 0, Vector2(160, -130), Vector2.DOWN)
	world.spawn_squad(&"routier", 1, Vector2(160, 130), Vector2.UP)
	world.spawn_squad(&"militia", 0, Vector2(-160, -130), Vector2.DOWN)
	world.spawn_squad(&"militia", 1, Vector2(-160, 130), Vector2.UP)
	var replay := Replay.new()
	replay.setup = {"campaign": {"mission": db.story.start}}
	var native := SoldierArt.new()
	var was := NativeBridge.enabled
	NativeBridge.enabled = false
	var reference := SoldierArt.new()
	NativeBridge.enabled = was
	tree.root.add_child(native)
	tree.root.add_child(reference)
	native._attack_art = SoldierAttackArt.bind(world, replay)
	reference._attack_art = SoldierAttackArt.bind(world, replay)
	var roles: Array[StringName] = [&"swordsman", &"routier", &"militia"]
	for i in roles.size():
		var def := db.get_unit(roles[i])
		world.add_corpse(SimCorpse.new(Vector2(-35 + i * 60, -55), def, 0, 0))
		world.add_corpse(SimCorpse.new(Vector2(35 + i * 60, 55), def, 1, 0))
	for tick in 20:
		world.step()
		native.prepare(world)
		for art: SoldierArt in [native, reference]:
			art.events(world.events, world.tick, world)
			art.render(world, 0.4, world.bounds, 0.007)
		assert_true(native.is_native())
		for team in 2:
			for role: StringName in roles:
				var model := StringName(ArmySpriteCatalog.CULTURES[team] + "/" + String(role))
				assert_true(native._batches.has(model) and reference._batches.has(model))
				if not native._batches.has(model) or not reference._batches.has(model):
					continue
				var a: SoldierArt.Batch = native._batches[model]
				var b: SoldierArt.Batch = reference._batches[model]
				assert_eq(a.ids, b.ids)
				assert_eq(a.frames, b.frames)
				assert_eq(a.bodies.size(), 1)
				assert_eq(b.bodies.size(), 1)
				if not a.bodies.is_empty():
					assert_eq(a.bodies[0].team, team)
				for actual_team in a.teams:
					assert_eq(actual_team, team)
	native.free()
	reference.free()


func test_axial_second_strike_is_not_replaced_by_first() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 44, Rect2(-800, -800, 1600, 1600))
	world.spawn_squad(&"swordsman", 0, Vector2(0, -130), Vector2.DOWN)
	world.spawn_squad(&"swordsman", 1, Vector2(0, 130), Vector2.UP)
	var replay := Replay.new()
	replay.setup = {"campaign": {"mission": db.story.start}}
	var art := SoldierArt.new()
	tree.root.add_child(art)
	art._attack_art = SoldierAttackArt.bind(world, replay)
	art.render(world, 0.0, world.bounds)
	for batch: SoldierArt.Batch in art._batches.values():
		for i in batch.ids.size():
			batch.frames[i] = SoldierArt._frame(batch.attack2_row, 0, batch.teams[i])
	art._views.style(world, art._batch_list)
	for batch: SoldierArt.Batch in art._batches.values():
		for i in batch.ids.size():
			var expected := 15 if batch.teams[i] == 0 else 23
			assert_eq(roundi(batch.frames[i].r * 255.0), expected * SliceRig.FRAMES)
	art.free()


func test_contract_troops_keep_legacy_standins_without_human_culture() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var expected := {
		&"routier": &"militia",
		&"gallowglass": &"billman",
		&"landsknecht": &"greatsword",
		&"longbowman": &"archer",
		&"arbalester": &"crossbowman",
		&"janissary": &"arquebusier",
	}
	for role: StringName in expected:
		var def := db.get_unit(role)
		assert_eq(ArmySpriteCatalog.model(def), expected[role])
		for culture: String in ["", "empire", "horde", "undead", "beasts", "church"]:
			assert_eq(ArmySpriteCatalog.faction_model(def, culture), expected[role])
		for culture: String in ArmySpriteCatalog.CULTURES:
			var key := StringName(culture + "/" + String(role))
			assert_eq(ArmySpriteCatalog.faction_model(def, culture), key)
			# Missing or incomplete appearance must still use the old proxy.
			ArmySpriteCatalog._faction_found[key] = false
			assert_eq(ArmySpriteCatalog.faction_model(def, culture), expected[role])
			ArmySpriteCatalog._faction_found.erase(key)
	for role: StringName in [&"grenadier", &"musketeer"]:
		assert_eq(ArmySpriteCatalog.faction_model(db.get_unit(role), "empire"), role)
	var world := SimWorld.new(db, 45, Rect2(-800, -800, 1600, 1600))
	var replay := Replay.new()
	replay.setup = {"campaign": {"mission": db.story.start}}
	var art := SoldierArt.new()
	art._attack_art = SoldierAttackArt.bind(world, replay)
	var merc := db.get_unit(&"routier")
	var militia := db.get_unit(&"militia")
	for team in 2:
		assert_true(art._batch_for(merc, team) != art._batch_for(militia, team))
	assert_true(art._batch_for(merc, 0) != art._batch_for(merc, 1))
	art.free()
