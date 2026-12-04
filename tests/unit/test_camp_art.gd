extends TestCase


func test_camp_pavilion_states_have_distinct_assets_at_a_common_anchor() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, Rect2(0, 0, 2600, 1600))
	var tent := siege.add_machine(&"tent", 0, Vector2(2350, 456))
	var pick := BattleSpace.project(tent.pos) - Vector2(0, 10)
	assert_eq(SiegeView.pick_machine(siege, pick), tent.id)
	var intact := CampArt.texture_for(tent, "empire")
	assert_eq(intact.resource_path, CampArt.ROOT + "empire_intact.png")
	var sortie := siege.add_machine(&"field_camp", 0, Vector2(2350, 832))
	assert_eq(CampArt.texture_for(sortie, "empire"), intact)
	var barons := CampArt.texture_for(tent, "barons")
	assert_eq(barons, CitadelBuildings.CAMP)
	assert_true(intact.get_width() < barons.get_width())
	assert_eq(CampArt.texture_for(tent, "horde"), CitadelBuildings.CAMP)

	tent.damage(1)
	assert_eq(CampArt.texture_for(tent, "empire"), intact)
	tent.damage(tent.max_hp / 2)
	var damaged := CampArt.texture_for(tent, "empire")
	assert_eq(damaged.resource_path, CampArt.ROOT + "empire_damaged.png")
	assert_eq(
		CampArt.texture_for(tent, "barons").resource_path, CampArt.ROOT + "barons_damaged.png"
	)
	assert_eq(SiegeView.pick_machine(siege, pick), tent.id)

	tent.destroy()
	var ruined := CampArt.texture_for(tent, "empire")
	assert_eq(ruined.resource_path, CampArt.ROOT + "empire_ruined.png")
	assert_eq(CampArt.texture_for(tent, "barons").resource_path, CampArt.ROOT + "barons_ruined.png")
	assert_eq(CampArt.texture_for(tent, "horde"), null)
	assert_eq(SiegeView.pick_machine(siege, pick), -1)
	for sprite: Texture2D in [intact, damaged, ruined]:
		assert_eq(sprite.get_size(), intact.get_size())
		assert_eq(sprite.get_height(), barons.get_height())
		var image := sprite.get_image()
		assert_eq(image.get_pixel(0, 0).a, 0.0)
		assert_near(float(image.get_used_rect().end.y), 213.0, 3.0)
	assert_true(
		ruined.get_image().get_used_rect().size.y < damaged.get_image().get_used_rect().size.y
	)


func test_camp_uses_the_current_faction_and_leaves_camp_works_on_the_common_art() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(139, 1, 0))
	assert_eq(CampArt.faction_for(world), "")
	world.front = Battlefront.new(
		db,
		{"faction": "barons", "weather": "clear", "terrain": "plain", "objective": "hold"},
		false
	)
	assert_eq(CampArt.faction_for(world), "barons")
	world.front.faction = db.factions.factions["empire"]
	assert_eq(CampArt.faction_for(world), "empire")
	world.front.faction = db.factions.factions["undead"]
	assert_eq(CampArt.faction_for(world), "undead")
	var works := world.siege.add_machine(&"camp_works", 0, Vector2.ZERO)
	assert_eq(CampArt.texture_for(works, "empire"), CitadelBuildings.CAMP)
	works.destroy()
	assert_eq(CampArt.texture_for(works, "empire"), null)
