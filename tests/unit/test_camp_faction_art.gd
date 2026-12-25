extends TestCase

const KIT := CampFactionArt.Kit

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_raven_uses_union_only_on_the_opening_human_camp() -> void:
	var story := StoryProfile.new()
	var state := story.prepare(db, "raven_keep")
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_true(world.camp != null and world.commander != null)
	assert_true(world.front == null, "Raven uses the historical human director, not a faction row")
	assert_eq(CampFactionArt.scene_kit(state.story_id, world), KIT.SARVEN)
	assert_eq(CampFactionArt.scene_kit("salt_road", world), KIT.LEGACY)
	assert_eq(CampFactionArt.scene_kit("", world), KIT.LEGACY)
	world.front = Battlefront.new(
		db, {"faction": "horde", "weather": "clear", "terrain": "plain", "objective": "hold"}, false
	)
	assert_eq(CampFactionArt.scene_kit(state.story_id, world), KIT.LEGACY)
	var tent := world.siege.add_machine(&"tent", 0, Vector2.ZERO)
	var hall := world.siege.add_machine(&"camp_works", 0, Vector2.ZERO)
	assert_eq(CampFactionArt.kind_for(KIT.SARVEN, tent, "barracks"), &"")
	assert_eq(CampFactionArt.kind_for(KIT.SARVEN, hall, "unknown"), &"")
	assert_eq(CampFactionArt.kind_for(KIT.SARVEN, hall, "barracks"), &"barracks")
	hall.destroy()
	assert_eq(CampFactionArt.kind_for(KIT.SARVEN, hall, "barracks"), &"")
	assert_eq(EnemyCampArt.machine_texture(world.camp, hall, "barons"), EnemyCampArt.WORKS_RUINS)


## Rubble tells which works fell, and never changes the ground the works stood on.
func test_fallen_camp_works_leave_the_ruin_of_their_kind() -> void:
	var state := StoryProfile.new().prepare(db, "raven_keep")
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	for kind: String in EnemyCampArt.BUILDINGS:
		var works := world.siege.add_machine(&"camp_works", 0, Vector2.ZERO)
		world.camp.buildings.append(kind)
		world.camp.building_ids.append(works.id)
		var whole := EnemyCampArt.machine_texture(world.camp, works, "barons")
		assert_eq(whole, EnemyCampArt.BUILDINGS[kind], kind)
		works.destroy()
		var ruin := EnemyCampArt.machine_texture(world.camp, works, "barons")
		assert_eq(ruin, EnemyCampArt.RUINS_BY_KIND.get(kind, EnemyCampArt.WORKS_RUINS), kind)
		if kind != "smithy":
			assert_eq(ruin.get_size(), whole.get_size(), kind)


func test_ridge_uses_erenwald_only_on_actual_player_expedition_works() -> void:
	var story := StoryProfile.new()
	story.completed.append(db.story.start)
	var state := story.prepare(db, "ridge_pass")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_true(world.attacker_controlled and world.assault_player.field_camp != null)
	assert_eq(CampFactionArt.scene_kit(state.story_id, world), KIT.ERENWALD)
	assert_eq(CampFactionArt.scene_kit("watch_hill", world), KIT.LEGACY)
	var ordinary := world.siege.add_machine(&"camp_works", 0, Vector2.ZERO)
	assert_eq(CampFactionArt.kind_for(KIT.ERENWALD, ordinary, "barracks"), &"")
	var camp := world.assault_player.field_camp
	var site := StoryFieldCamp.zone(world).get_center()
	camp.place_prepaid(world, &"workshop", site)
	var work := camp.entries[&"workshop"]
	assert_eq(CampFactionArt.kind_for(KIT.ERENWALD, work, "barracks"), &"smithy")
	assert_eq(CampFactionArt.kind_for(KIT.SARVEN, work, "barracks"), &"")
	assert_eq(CampFactionArt.kind_for(KIT.LEGACY, work, "barracks"), &"")
	var new_body := CampFactionArt.texture(KIT.ERENWALD, &"smithy")
	var old_body := ExpeditionCampArt.texture(&"workshop")
	var point := BattleSpace.project(site)
	assert_eq(
		CitadelBuildings.sprite_bounds(new_body, point, 112, 0.5),
		CitadelBuildings.sprite_bounds(old_body, point, 112, 0.5)
	)
	var signs := ExpeditionCampArt.Signs.new()
	signs.collect(camp, KIT.ERENWALD)
	assert_true(signs.visible)
	work.destroy()
	assert_eq(
		EnemyCampArt.machine_texture(null, work, ""), ExpeditionCampArt.texture(&"workshop", false)
	)
	signs.collect(camp, KIT.ERENWALD)
	assert_false(signs.visible)
	signs.free()


func test_atlases_retain_old_canvas_size_alpha_and_sparse_crew_rows() -> void:
	for kit: CampFactionArt.Kit in [KIT.ERENWALD, KIT.SARVEN]:
		for kind in CampFactionArt.KINDS:
			var body := CampFactionArt.texture(kit, kind)
			var legacy := EnemyCampArt.BUILDINGS[String(kind)]
			assert_eq(body.get_size(), legacy.get_size(), str(kind))
			var i := body.get_image()
			assert_eq(i.get_pixel(0, 0).a, 0.0, str(kind))
			assert_eq(CampFactionArt.top(kit, kind), float(i.get_used_rect().position.y), str(kind))
			var actors := 0
			for row: Array in CampFactionArt.layers(kit, kind):
				if row[7] as bool:
					actors += 1
			assert_eq(actors, 3 if kind == &"market" else 1, str(kind))
	assert_eq(CampFactionArt.layers(KIT.LEGACY, &"market"), [])
	assert_true(CampFactionArt.texture(KIT.LEGACY, &"market") == null)
	assert_eq(CampFactionArt.frame_at(0, 4, 1, 3, false), 1)
	assert_eq(CampFactionArt.frame_at(4, 4, 1, 3, false), 1)
	assert_eq(CampFactionArt.frame_at(5, 4, 1, 3, false), 2)
	assert_eq(CampFactionArt.frame_at(25, 4, 1, 3, true), 1)
