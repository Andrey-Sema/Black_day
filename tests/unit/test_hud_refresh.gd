extends TestCase
## HudRefresh: a panel the battle refreshes on every frame skips the frames on which nothing it
## shows can have changed (the campaign panel, BattleHud.refresh_campaign).


func test_a_panel_refreshes_when_its_key_language_or_input_changes() -> void:
	var refresh := HudRefresh.new()
	tree.root.add_child(refresh)
	assert_true(refresh.due(&"a", [1]), "the first frame refreshes")
	assert_false(refresh.due(&"a", [1]), "the same key does not")
	assert_true(refresh.due(&"b", [1]), "every panel keeps its own key")
	assert_true(refresh.due(&"a", [2]), "a new key refreshes")
	assert_false(refresh.due(&"a", [2]))
	var locale := TranslationServer.get_locale()
	TranslationServer.set_locale("ru" if locale != "ru" else "en")
	assert_true(refresh.due(&"a", [2]), "another language refreshes")
	TranslationServer.set_locale(locale)
	assert_true(refresh.due(&"a", [2]))
	refresh._input(InputEventMouseMotion.new())
	assert_false(refresh.due(&"a", [2]), "moving the mouse changes nothing a panel shows")
	refresh._input(InputEventKey.new())
	assert_true(refresh.due(&"a", [2]), "a key or press refreshes on its frame...")
	assert_true(refresh.due(&"b", [1]), "...every panel...")
	await frames(1)
	assert_true(refresh.due(&"a", [2]), "...and on the next frames")
	await frames(HudRefresh.INPUT_FRAMES + 1)
	assert_false(refresh.due(&"a", [2]), "then it stops")
	refresh.forget(&"a")
	assert_true(refresh.due(&"a", [2]), "forget() refreshes one panel")
	assert_false(refresh.due(&"b", [1]))
	refresh.forget()
	assert_true(refresh.due(&"b", [1]), "or all of them")
	# By the clock HudRefresh reads: a scene timer fires early after one long frame.
	var stale := Time.get_ticks_msec() + HudRefresh.STALE_MSEC
	while Time.get_ticks_msec() <= stale:
		await tree.process_frame
	assert_true(refresh.due(&"b", [1]), "a panel never goes longer than STALE_MSEC unrefreshed")
	refresh.queue_free()
	await frames(1)


func test_a_campaign_request_counts_as_a_change_without_a_tick() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 7, 1, 0)
	state.open_balance("test", 10000)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var flow := CampaignFlow.new()
	flow.db = db
	flow.state = state
	var panel := CampaignPanel.new()
	tree.root.add_child(panel)
	panel.bind(db, state)
	var refresh := HudRefresh.new()
	tree.root.add_child(refresh)
	var key := func() -> Array: return [state, world, world.tick, flow.notice, flow.changes]
	assert_true(refresh.due(&"campaign", key.call() as Array))
	assert_false(flow.process(world, null), "nothing asked, nothing changed")
	assert_false(refresh.due(&"campaign", key.call() as Array))
	var gold := state.gold
	flow.receive("hire", str(panel._hire_buttons[0].get_meta("unit")))
	assert_true(flow.process(world, null))
	assert_true(state.gold < gold, "the hire is paid")
	assert_eq(flow.changes, 1)
	assert_true(refresh.due(&"campaign", key.call() as Array), "the panel shows the new gold")
	world.step()
	assert_true(refresh.due(&"campaign", key.call() as Array), "and refreshes on a new tick")
	flow.notice = OrderReasons.UNKNOWN
	assert_true(refresh.due(&"campaign", key.call() as Array), "or a new notice")
	panel.free()
	refresh.queue_free()
	await frames(1)


func test_assault_panel_tracks_selection_and_resets_without_waiting_for_a_tick() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(17, 1, 0, false))
	var panel := SiegePanel.new()
	var refresh := HudRefresh.new()
	tree.root.add_child(panel)
	tree.root.add_child(refresh)
	panel.bind_scenario(world.siege)
	var squads: Array[SimSquad] = []
	var update := func() -> void: refresh.update_siege(panel, world, squads)
	update.call()
	var heading := panel._status.text
	assert_true(not heading.is_empty())
	panel._status.text = "sentinel"
	update.call()
	assert_eq(panel._status.text, "sentinel")
	squads.append(world.squads[0])
	update.call()
	assert_eq(panel._status.text, heading)
	panel._status.text = "sentinel"
	panel.choose_site(panel.selected_section(), 1)
	update.call()
	assert_eq(panel._status.text, heading)
	panel._status.text = "sentinel"
	panel.bind_scenario(world.siege)
	update.call()
	assert_eq(panel._status.text, heading)
	panel._status.text = "sentinel"
	world.tick += 1
	update.call()
	assert_true(panel._status.text != "sentinel")
	panel.free()
	refresh.free()
