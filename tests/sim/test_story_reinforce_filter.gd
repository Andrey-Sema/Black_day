extends TestCase
## The actual expedition widget remains usable at a phone-width logical viewport.


func test_expedition_recruitment_filters_roles_and_keeps_quotes_at_narrow_width() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryProfile.new()
	profile.completed = PackedStringArray([db.story.start])
	var state := profile.prepare(db, "ridge_pass")
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))

	var panel := ReinforcePanel.new()
	tree.root.add_child(panel)
	panel.size = Vector2(312.0, 260.0)
	panel.refresh(world, state)
	await frames(3)
	assert_true(panel.visible)
	assert_false(panel._scroll.visible, "recruiting starts collapsed")
	assert_false(panel._filter.visible)
	panel._toggle.pressed.emit()
	panel.refresh(world, state)
	await frames(4)
	assert_true(panel._scroll.visible and panel._filter.visible)
	assert_eq(panel._hires.columns, 1, "narrow window uses a single column")
	assert_true(panel.size.x <= 312.0, "recruiting need not force a wider HUD")

	UiTiles.picker_select(panel._filter, "ranged")
	panel._filter.item_selected.emit(panel._filter.selected)
	await frames(3)
	var chosen: StringName = &""
	for kind: StringName in panel._buttons:
		var button := panel._buttons[kind]
		var ranged := UiTiles.troop_class(db.get_unit(kind)) == &"ranged"
		assert_eq(button.visible, ranged, str(kind))
		if ranged:
			assert_true(
				button.get_global_rect().end.x <= panel.get_global_rect().end.x,
				"a matching squad fits the narrow panel"
			)
			if not button.disabled:
				chosen = kind
	assert_true(chosen != &"", "the test army affords a ranged squad")
	if chosen != &"":
		var requests: Array[Array] = []
		panel.requested.connect(
			func(kind: StringName, price: int) -> void: requests.append([kind, price])
		)
		panel._buttons[chosen].pressed.emit()
		assert_eq(requests, [[chosen, world.assault_player.offers[chosen]]])

	panel._toggle.pressed.emit()
	panel.refresh(world, state)
	assert_false(panel._scroll.visible)
	panel._toggle.pressed.emit()
	panel.refresh(world, state)
	await frames(2)
	assert_eq(UiTiles.picker_value(panel._filter), "ranged", "collapse preserves the filter")
	assert_false(panel._buttons[&"militia"].visible)

	panel.size.x = 440.0
	await frames(3)
	assert_eq(panel._hires.columns, 2, "wider expedition HUD uses two columns")

	var raid_state := CampaignState.start(db, 94, 0, 0)
	raid_state.phase = CampaignState.Phase.RAID
	var raid := BattleSetup.from_replay(db, CampaignBattle.scenario(raid_state, db))
	panel.refresh(raid, raid_state)
	assert_true(panel.visible and panel._scroll.visible)
	assert_false(panel._filter.is_visible_in_tree(), "night raid recruitment is unchanged")
	assert_eq(panel._hires.columns, 2)
	panel.free()
