extends TestCase


func test_campaign_actions_distinguish_fresh_locked_and_active_sieges() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryProfile.new()
	profile.prologue_done = db.story.prologue.duplicate()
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
	assert_true(panel._act_next.disabled, "Act 1 is the whole campaign")
	panel._select("bellfoundry")
	assert_eq(panel._deploy.text, panel.tr("Siege locked"))
	assert_true(panel._deploy.disabled)
	panel._deploy.pressed.emit()
	assert_eq(actions.size(), 1, "a locked chapter never requests a deployment")
	assert_true(profile.prepare(db, db.story.start) != null)
	panel.bind(db.story, profile, "")
	assert_eq(panel._act, 1)
	assert_eq(panel._deploy.text, panel.tr("Continue siege"))
	assert_false(panel._deploy.disabled)
	panel._select("bellfoundry")
	panel.bind(db.story, profile, "Profile checkpoint saved.")
	assert_eq(panel._selected, "bellfoundry", "refresh keeps the browsed scene")
	assert_true(panel._resume_active.visible)
	panel._resume_active.pressed.emit()
	assert_eq(actions, ["deploy:" + db.story.start, "deploy:" + db.story.start])
	panel.free()


func test_the_exercise_is_refused_only_at_the_second_press() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryProfile.new()
	var panel := StoryPanel.new()
	tree.root.add_child(panel)
	panel.bind(db.story, profile, "")
	assert_eq(panel._selected, "bruno_drill")
	assert_eq(panel._deploy.text, panel.tr("Accept the exercise"))
	var actions: Array[String] = []
	panel.requested.connect(
		func(action: String, value: String) -> void: actions.append("%s:%s" % [action, value])
	)
	panel._offer.decline.pressed.emit()
	assert_true(actions.is_empty(), "Bruno insists first")
	assert_eq(panel._line.text, panel.tr(PrologueOffer.INSISTS))
	panel._offer.decline.pressed.emit()
	assert_eq(actions, ["decline:bruno_drill"])
	assert_true(profile.decline(db.story, "bruno_drill"))
	panel.bind(db.story, profile, "")
	assert_eq(panel._selected, "gang_hunt")
	assert_eq(panel._deploy.text, panel.tr("Set out"))
	panel._offer.decline.pressed.emit()
	assert_eq(actions[-1], "decline:gang_hunt", "an errand is passed by at the first press")
	profile.decline(db.story, "gang_hunt")
	profile.decline(db.story, "caravan")
	panel.bind(db.story, profile, "")
	assert_eq(panel._selected, "union_siege")
	assert_false(panel._offer.decline.visible)
	panel._select(db.story.start)
	assert_true(panel._offer.back.visible, "the way back to the prologue")
	panel._offer.back.pressed.emit()
	assert_eq(panel._selected, "union_siege")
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


func test_act_one_is_the_campaign_and_both_route_exits_show_the_ending() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var panel := StoryPanel.new()
	panel.demo = true
	tree.root.add_child(panel)
	var profile := StoryProfile.new()
	profile.prologue_done = db.story.prologue.duplicate()
	panel.bind(db.story, profile, "")
	assert_eq(panel._selected, db.story.start)
	assert_true(panel._act_next.disabled)
	assert_false(panel._demo_end.visible)
	panel._choose_act(2)
	assert_eq(panel._act, 1)
	assert_eq(panel._selected, db.story.start)
	for finale: String in ["bellfoundry", "oak_barrier"]:
		profile.completed = PackedStringArray([finale])
		panel.bind(db.story, profile, "Stage completed and saved.")
		assert_true(panel._demo_end.visible, finale)
		assert_false(panel._columns.visible)
		assert_true(panel._deploy.disabled)
	panel.demo = false
	panel.bind(db.story, profile, "")
	assert_true(panel._demo_end.visible, "the full game ends with Act 1 too")
	panel.free()


func test_demo_rejects_a_route_after_the_ending_and_offers_only_demo_modes() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var flow := StoryFlow.new()
	flow.demo = true
	flow._db = db
	var campaign := CampaignFlow.new()
	flow.profile.completed = PackedStringArray(["oak_barrier"])
	flow.request("deploy", "bellfoundry")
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


func test_briefing_music_follows_the_reading_not_the_map() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryProfile.new()
	profile.prologue_done = db.story.prologue.duplicate()
	var panel := StoryPanel.new()
	tree.root.add_child(panel)
	panel.bind(db.story, profile, "")
	assert_eq(panel.briefing_music, &"menu")
	var player := Jukebox.new()
	player.deck.audible = false
	var expected := {
		"salt_road": "council_map", "white_mill": "council_promise", "pale_bridge": "council_vote"
	}
	for id: String in expected:
		panel._select(id)
		player.follow(panel.briefing_music)
		assert_eq(player.track, expected[id])
		assert_true(player.deck.left() >= 150.0 and player.deck.left() <= 180.0)
		player.step(2.0, 0.0)
		panel._shift_line(1)
		player.follow(panel.briefing_music)
		assert_eq(player.deck.heard, 2.0)
	player.free()
	panel.free()


func test_bruno_accents_do_not_replay_on_refresh() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryProfile.new()
	var panel := StoryPanel.new()
	tree.root.add_child(panel)
	var heard: Array[StringName] = []
	panel.music_cue.connect(func(id: StringName) -> void: heard.append(id))
	panel.bind(db.story, profile, "")
	panel._shift_line(1)
	panel.bind(db.story, profile, "")
	assert_eq(heard, [&"retort"])
	panel._offer.decline.pressed.emit()
	panel.bind(db.story, profile, "")
	panel._offer.decline.pressed.emit()
	assert_eq(heard, [&"retort", &"oops"])
	panel.free()


func test_only_a_saved_caravan_earns_the_lucky_cue() -> void:
	var flow := StoryFlow.new()
	flow._db = GameDB.load_default(SimWorld.TICK_RATE)
	flow.test_daily_gold = true
	flow.profile.name = "cue_test"
	flow._active_profile = flow.profile
	var heard: Array[StringName] = []
	flow.music_cue.connect(func(id: StringName) -> void: heard.append(id))
	assert_true(flow.profile.decline(flow._db.story, "bruno_drill"))
	assert_true(flow.profile.decline(flow._db.story, "gang_hunt"))
	var state := flow.profile.prepare(flow._db, "caravan")
	flow.sync(state, true)
	assert_true(heard.is_empty())
	state.scene_end = "won"
	state.phase = CampaignState.Phase.VICTORY
	flow.sync(state, true)
	flow.sync(state, true)
	assert_eq(heard, [&"luck"])
