extends TestCase
## Long Russian labels and the nine-slot goods grid must remain reachable at the screen edge.


func test_workshop_popups_fit_the_compact_game_viewport() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 103, 0, 0)
	state.open_balance("carry", 5000)
	for site: String in ["market", "market", "smithy", "school", "tiltyard", "barracks"]:
		assert_eq(state.build(db, site), "", site)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var original_locale := TranslationServer.get_locale()
	TranslationServer.set_locale("ru")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(960, 540)
	var popup := BuildingPopup.new()
	tree.root.add_child(viewport)
	viewport.add_child(popup)
	for site: String in ["market", "school", "tiltyard", "smithy"]:
		popup.open(site, Vector2(945, 525), viewport.size)
		popup.refresh(state, world)
		await frames(5)
		var rect := popup.get_global_rect()
		var view_rect := Rect2(Vector2.ZERO, Vector2(viewport.size))
		assert_true(view_rect.encloses(rect), "%s: %s should fit %s" % [site, rect, view_rect])
	viewport.free()
	TranslationServer.set_locale(original_locale)


func test_live_school_buffs_are_used_by_range_and_health_displays() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 110, 0, 0)
	assert_eq(state.build(db, "school"), "")
	for stage in range(1, 5):
		assert_eq(BowSchool.upgrade(state, stage), "")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var archers: SimSquad
	for squad in world.allied_squads(0):
		if squad.def.id == &"archer":
			archers = squad
			break
	assert_true(archers != null)
	if archers == null:
		return
	assert_eq(
		RangeRings.attack_reach(archers), archers.def.attack_range + archers.def.radius + 35.0
	)
	var panel := SelectionPanel.new()
	tree.root.add_child(panel)
	panel._card_for(archers)
	var per_soldier := archers.def.max_hp + 50
	assert_true(panel._detail.dialog_text.contains(str(per_soldier)))
	var expected_total := archers.def.squad_size * per_soldier
	assert_true(panel._describe([archers]).contains("%d/%d HP" % [expected_total, expected_total]))
	panel.free()
