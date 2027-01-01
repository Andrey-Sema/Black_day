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


## P6 expedition: the visible offers must be the actual admitted owner's sparse
## quote table. Keep the original script/replay offers when no owner exists.
func test_native_expedition_reinforcement_uses_the_real_owner_quote_and_handover() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		if OS.get_cmdline_user_args().has("--require-native"):
			fail("--require-native: C++ extension unavailable or disabled")
		else:
			print("native recruitment UI skipped: C++ extension unavailable or disabled")
		return
	var chapter := StrategicChapter.load_default(GameDB.load_default(SimWorld.TICK_RATE), true)
	assert_empty(chapter.errors)
	var state := chapter.prepare("ridge_assault", 0)
	assert_true(state != null)
	if state == null:
		return
	# Own test purse; both the rejected medic and legitimate militia can be afforded.
	state.open_balance("expedition", 900)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(chapter.db, CampaignBattle.scenario(state, chapter.db))
	var offers := world.assault_player.offers.duplicate()
	assert_true(offers.has(&"medic") and offers.has(&"militia"))
	assert_true(world.assault_player.gold_left() >= DataConvert.to_int(offers[&"medic"]))
	assert_true(world.assault_player.room_left() > 0)
	var panel := ReinforcePanel.new()
	tree.root.add_child(panel)
	panel.size = Vector2(312.0, 260.0)
	panel.refresh(world, state)
	panel._toggle.pressed.emit()
	await frames(3)
	assert_true(panel._buttons.has(&"medic") and not panel._buttons[&"medic"].disabled)
	var obsolete := panel._buttons[&"medic"]
	var requested: Array[Array] = []
	panel.requested.connect(
		func(kind: StringName, price: int) -> void: requested.append([kind, price])
	)
	var runner := SimRunner.new(world, false)
	var admitted := runner.begin_assault(state, 9531)
	assert_true(admitted, SiegeRefusal.text())
	if not admitted:
		panel.free()
		return
	assert_true(world.cpp_owner == runner.live.owner)
	assert_true(DataConvert.to_int(world.cpp_owner._quotes.get(&"medic", -1)) < 0)
	runner.start(1)
	runner.collect()
	assert_eq(world.tick, 1)
	panel.refresh(world, state)
	# A detached button can still exist until queue_free at frame end.
	obsolete.pressed.emit()
	assert_empty(requested, "an obsolete pre-owner control cannot emit an unsupported order")
	await frames(3)
	assert_true(panel._scroll.visible, "owner admission in same world preserves open list")
	assert_false(panel._buttons.has(&"medic"), "unquoted native medic must not be displayed")
	var expected: Array[StringName] = []
	for kind: StringName in offers:
		if DataConvert.to_int(world.cpp_owner._quotes.get(kind, -1)) >= 0:
			expected.append(kind)
			assert_true(panel._buttons.has(kind), "quoted offer not removed: " + String(kind))
			assert_eq(panel._prices.get(kind), offers[kind])
	assert_eq(panel._buttons.size(), expected.size(), "exact owner-quoted visible catalog")
	assert_eq(world.assault_player.offers, offers, "do not rewrite replay or simulation offers")
	var militia := panel._buttons.get(&"militia") as Button
	assert_true(militia != null and not militia.disabled and militia.is_visible_in_tree())
	if militia != null and not militia.disabled:
		militia.pressed.emit()
		assert_eq(requested, [[&"militia", offers[&"militia"]]])
		var before := world.assault_player.spent
		var hired := world.assault_player.hired.size()
		assert_true(runner.queue_command(AssaultPlayerCommand.hire(world.tick + 1, &"militia")))
		runner.start(1)
		runner.collect()
		assert_eq(world.assault_player.spent, before + DataConvert.to_int(offers[&"militia"]))
		assert_eq(world.assault_player.hired.size(), hired + 1)
	# Explicit script handover fixture, not a runtime fault. Because the same world
	# loses its native owner, previously filtered script offers must reappear.
	runner.hand_over()
	assert_true(world.cpp_owner == null)
	panel.refresh(world, state)
	await frames(3)
	assert_true(panel._scroll.visible)
	assert_eq(panel._buttons.size(), offers.size())
	assert_true(panel._buttons.has(&"medic") and not panel._buttons[&"medic"].disabled)
	assert_eq(panel._prices.get(&"medic"), offers[&"medic"])
	assert_eq(world.assault_player.offers, offers)
	panel.free()
