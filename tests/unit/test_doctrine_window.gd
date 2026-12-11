extends TestCase
## The window opens from the campaign panel's signal, not by directly showing the node.


func test_campaign_button_in_small_window_keeps_rank_shop_accessible() -> void:
	var previous_size := tree.root.size
	var previous_embed := tree.root.gui_embed_subwindows
	var previous_scale := tree.root.content_scale_mode
	tree.root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	tree.root.gui_embed_subwindows = true
	tree.root.size = Vector2i(640, 420)
	await frames(2)
	var panel := CampaignPanel.new()
	tree.root.add_child(panel)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 41, 1, 0)
	panel.doctrines.refresh(state, db)
	var forwarded: Array[Array] = []
	panel.requested.connect(
		func(action: String, argument: String) -> void: forwarded.append([action, argument])
	)
	panel._study.pressed.emit()
	await frames(3)
	var window := panel.doctrines
	assert_true(window.visible, "Doctrines button opens the window")

	assert_true(window.unresizable, "dialog cannot be manually stretched")
	assert_true(window.size.x <= 640 and window.size.y <= 420, "fits the small host")
	assert_true(window._picker.visible, "narrow window uses a branch picker")
	assert_false(window._sidebar.visible, "sidebar will not force overflow")
	assert_true(window._scroll.size.y > 0, "rank area still fits above the purchase button")
	assert_true(window._study.get_global_rect().end.y <= window.size.y, "purchase is kept in view")
	window._picker.select(3)
	window._picker.item_selected.emit(3)
	window._study.pressed.emit()
	assert_eq(forwarded.back(), ["doctrine", "lies"], "selected branch forwarded unchanged")
	tree.root.size = Vector2i(1280, 800)
	await frames(3)
	assert_true(window._sidebar.visible, "a larger viewport reveals the branch list")
	assert_false(window._picker.visible, "only one branch selector is visible")
	assert_true(window.size.x >= 720 and window.size.y <= 800, "fits the resized host")
	window.close_requested.emit()
	assert_false(window.visible)
	panel.free()
	tree.root.size = previous_size
	tree.root.gui_embed_subwindows = previous_embed
	tree.root.content_scale_mode = previous_scale


func test_rank_and_market_availability_updates_without_reopening() -> void:
	var window := DoctrineWindow.new()
	tree.root.add_child(window)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 41, 1, 0)
	state.mana = 2
	window.refresh(state, db)
	window.listen("doctrines", "")
	await frames(2)
	assert_true(window._study.disabled, "doctrine requires at least three crystals")
	assert_true(window._availability.visible)
	state.mana = 3
	window.refresh(state, db)
	assert_false(window._study.disabled, "buy immediately when funds reach the price")
	assert_eq(Doctrine.buy(state, db, "ledger"), "")
	window.refresh(state, db)
	assert_eq(window._track.value, 1, "the pips show the rank")
	assert_true(window._study.disabled, "next rank uses the next price")
	assert_true(window._market.disabled, "no crystal packs without a market")
	window.free()


func test_ranks_show_status_price_and_lines_of_effects() -> void:
	var window := DoctrineWindow.new()
	tree.root.add_child(window)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 41, 1, 0)
	state.doctrine = {"war": 6}
	state.mana = 50
	window.refresh(state, db)
	window.listen("doctrines", "")
	window._select(1)
	await frames(3)
	assert_eq(window._medals[5].status, DoctrineGlyph.Status.STUDIED)
	assert_eq(window._medals[6].status, DoctrineGlyph.Status.NEXT)
	assert_eq(window._medals[7].status, DoctrineGlyph.Status.LOCKED)
	assert_false(window._rank_prices[5].visible, "a studied rank has no price")
	assert_eq(window._rank_costs[6].text, str(db.rules.doctrine.rank_cost[6]))
	assert_true(window._rank_effects[6].text.count("•") >= 2, "one line per effect")
	assert_true(window._rank_chips[8].text.length() > 0, "a hard rank is marked")
	assert_eq(window._branch_pips[1].value, 6)
	assert_true(window._scroll.scroll_vertical > 0, "the list opens near the next rank")
	state.doctrine = {"war": DoctrineCatalog.RANKS}
	window.refresh(state, db)
	assert_true(window._study.disabled, "a complete branch has nothing to study")
	window.free()


func test_every_branch_has_an_emblem_colour_and_a_blurb() -> void:
	for branch in DoctrineCatalog.BRANCHES:
		assert_true(DoctrineGlyph.TINTS.has(branch), branch)
		assert_false(DoctrineText.blurb(branch).is_empty(), branch)
	assert_eq(DoctrineText.blurb("missing"), "")
