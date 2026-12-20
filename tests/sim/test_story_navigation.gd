extends TestCase


func test_campaign_actions_distinguish_fresh_locked_and_active_sieges() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryProfile.new()
	var panel := StoryPanel.new()
	tree.root.add_child(panel)
	panel.bind(db.story, profile, "")
	assert_eq(panel._deploy.text, panel.tr("Start siege"))
	assert_false(panel._deploy.disabled)
	var actions: Array[String] = []
	panel.requested.connect(
		func(action: String, value: String) -> void: actions.append("%s:%s" % [action, value])
	)
	panel._deploy.pressed.emit()
	assert_eq(actions, ["deploy:" + db.story.start])
	panel._act_next.pressed.emit()
	assert_eq(panel._act, 2)
	assert_eq(panel._deploy.text, panel.tr("Siege locked"))
	assert_true(panel._deploy.disabled)
	panel._deploy.pressed.emit()
	assert_eq(actions.size(), 1, "a locked chapter never requests a deployment")
	assert_true(profile.prepare(db, db.story.start) != null)
	panel.bind(db.story, profile, "")
	assert_eq(panel._act, 1)
	assert_eq(panel._deploy.text, panel.tr("Continue siege"))
	assert_false(panel._deploy.disabled)
	panel._act_next.pressed.emit()
	var selected := panel._selected
	panel.bind(db.story, profile, "Profile checkpoint saved.")
	assert_eq(panel._selected, selected, "refresh does not knock a player out of the browsed act")
	assert_true(panel._resume_active.visible)
	panel._resume_active.pressed.emit()
	assert_eq(actions, ["deploy:" + db.story.start, "deploy:" + db.story.start])
	panel._act_prev.pressed.emit()
	assert_eq(panel._selected, db.story.start)
	panel.free()


func test_campaign_profiles_and_briefing_have_separate_controls() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var panel := StoryPanel.new()
	tree.root.add_child(panel)
	panel.bind(db.story, StoryProfile.new(), "")
	assert_true(panel._profile_button.text.contains(panel.tr("Default profile")))
	assert_false(panel._profile_edit.visible)
	panel._profile_button.pressed.emit()
	assert_true(panel._profile_edit.visible and panel._profile_name.has_focus())
	assert_true(panel.close_profile_editor())
	assert_true(panel._profile_button.has_focus())
	assert_false(panel.close_profile_editor())
	assert_eq(panel._scene_index, 0)
	assert_true(panel._prev.disabled)
	assert_false(panel._next.disabled)
	panel._next.pressed.emit()
	assert_eq(panel._scene_index, 1)
	panel._prev.pressed.emit()
	assert_eq(panel._scene_index, 0)
	assert_false(panel._deploy.disabled, "reading every line is never required to start")
	panel.free()


func test_campaign_layout_stacks_the_map_and_briefing_for_narrow_windows() -> void:
	var panel := StoryPanel.new()
	tree.root.add_child(panel)
	panel.size = Vector2(1520, 920)
	await frames(4)
	assert_false(panel._columns.vertical, "wide layout should be side by side")
	assert_true(panel._map.scale.x > 0.5, "wide map scale: %s" % panel._map.scale)
	panel.size = Vector2(750, 920)
	await frames(4)
	assert_true(panel._columns.vertical, "narrow layout should stack")
	assert_true(
		panel._map.scale.x > 0.25 and panel._map.scale.x < 1.0,
		"narrow scale: %s" % panel._map.scale
	)
	assert_true(
		panel._map.get_global_rect().end.x <= panel.size.x + 1,
		"map %s, panel %s" % [panel._map.get_global_rect(), panel.size]
	)
	panel.free()


func test_demo_stays_in_act_one_and_both_route_exits_show_the_ending() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var panel := StoryPanel.new()
	panel.demo = true
	tree.root.add_child(panel)
	var profile := StoryProfile.new()
	panel.bind(db.story, profile, "")
	assert_eq(panel._selected, db.story.start)
	assert_true(panel._act_next.disabled)
	assert_false(panel._acts[1].visible)
	assert_false(panel._demo_end.visible)
	panel._choose_act(2)
	panel._select("silver_march")
	assert_eq(panel._act, 1)
	assert_eq(panel._selected, db.story.start)
	for finale: String in ["bellfoundry", "oak_barrier"]:
		profile.completed = PackedStringArray([finale])
		panel.bind(db.story, profile, "Stage completed and saved.")
		assert_true(panel._demo_end.visible, finale)
		assert_false(panel._columns.visible)
		assert_true(panel._deploy.disabled)
	panel.free()


func test_demo_rejects_a_direct_act_two_request_and_offers_only_demo_modes() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var flow := StoryFlow.new()
	flow.demo = true
	flow._db = db
	var campaign := CampaignFlow.new()
	flow.profile.completed = PackedStringArray(["oak_barrier"])
	flow.request("deploy", "silver_march")
	flow.request("assault", "")
	assert_false(flow.process(campaign))
	assert_false(flow.assault_requested)
	assert_true(campaign.state == null)
	assert_eq(flow.notice, "This route is not available in the demo.")
	var menu := GameMenu.new()
	menu.demo = true
	tree.root.add_child(menu)
	menu.open(GameMenu.Mode.MAIN, false)
	assert_true(menu._footer.text.contains("Demo"))
	assert_true(menu.has_item(&"story"))
	assert_false(menu.has_item(&"commander"))
	assert_false(menu.has_item(&"assault"))
	assert_false(menu.has_item(&"endless"))
	assert_false(menu.has_item(&"update_windows"))
	menu.free()
