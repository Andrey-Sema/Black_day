extends TestCase
## Preparation purchases are campaign actions, not another invoice during the live assault.

const SCENE := "res://scenes/sandbox/battle_sandbox.tscn"

var _battle: BattleSession


func test_preparing_a_camp_builds_once_and_keeps_the_live_support_panel() -> void:
	_battle = (load(SCENE) as PackedScene).instantiate() as BattleSession
	var hud := _battle._hud
	hud.menu.allow_quit = false
	tree.root.add_child(_battle)
	await _play(3)
	hud.menu.hide()
	# Boot can restore an unrelated active profile from preceding tests.
	_battle._story.profile = StoryProfile.new()
	_battle._story.profile.name = "field_camp_prep_ui"
	_battle._story.profile.completed = PackedStringArray([_battle.db.story.start])
	_battle._story.request("deploy", "ridge_pass")
	await _play(3)

	var sidebar_edge := hud._overlay.size.x - hud.side_menu._edge_inset
	var panel := hud.engines
	var state := _battle._campaign.state
	assert_eq(state.phase, CampaignState.Phase.MORNING)
	assert_true(panel.visible and panel._camp_row.is_visible_in_tree())
	assert_false(panel._combat.is_visible_in_tree(), "no active engine controls in preparations")
	assert_true(hud.bar.has_tab(&"army"), "army recruitment is available separately")
	assert_eq(panel._title.text, "Expedition camp")
	assert_true(hud.side_menu.is_folded(), "quick key panel leaves room for the camp")
	assert_false(hud.stats_panel.is_visible_in_tree(), "battle stats do not cover preparations")
	assert_near(hud.side_menu.get_global_rect().end.x, sidebar_edge)
	assert_true(panel.get_global_rect().end.x < hud.side_menu.get_global_rect().position.x)

	for index in panel._camp_offers.item_count:
		if StringName(str(panel._camp_offers.get_item_metadata(index))) == &"infirmary":
			panel._camp_offers.select(index)
	var kind := panel._selected_camp_kind()
	assert_eq(kind, &"infirmary")
	var camp := _battle.world.assault_player.field_camp
	var price: int = camp.offers.get(kind, -1)
	var opening := state.gold
	assert_true(price > 0)
	var at := _free_site(_battle.world, kind)
	assert_true(at.is_finite())
	if at.is_finite():
		panel._camp_place.pressed.emit()
		await _play(2)
		assert_true(panel.camp_armed())
		panel.preview_camp(_battle.world, BattleSpace.project(at))
		assert_eq(panel._camp_coverage.size(), 37, "local support radius is visible")
		_click(at)
		await _play(3)
		assert_false(panel.camp_armed())
		assert_eq(state.gold, opening - price)
		assert_true(_battle.replay.commands.is_empty(), "prep builds belong to campaign state")
		assert_true(_battle.world.assault_player.field_camp.entries.has(kind))
		assert_true(panel._camp_place.disabled, "the chosen work has already been bought")
		assert_true(panel._camp_refund.is_visible_in_tree())
		panel._camp_refund.pressed.emit()
		await _play(3)
		assert_eq(state.gold, opening)
		assert_false(_battle.world.assault_player.field_camp.entries.has(kind))
		panel._camp_place.pressed.emit()
		await _play(2)
		_click(at)
		await _play(3)
		assert_eq(state.gold, opening - price)

		hud.side_menu.set_folded(false)
		_battle.ticker.paused = true
		hud.campaign_panel._advance.pressed.emit()
		await _play(3)
		assert_eq(state.phase, CampaignState.Phase.ASSAULT)
		assert_eq(state.gold, opening - price)
		assert_eq(_battle.world.assault_player.gold_left(), opening - price)
		assert_true(_battle.world.assault_player.field_camp.entries.has(kind))
		assert_true(
			panel._combat.is_visible_in_tree(), "engine orders unlock when the assault starts"
		)
		assert_false(panel._camp_refund.is_visible_in_tree())
		assert_false(hud.side_menu.is_folded(), "a player can reopen shortcut help")
		assert_true(hud.stats_panel.is_visible_in_tree())
		assert_true(hud.reinforce.visible)
		assert_true(
			hud.reinforce.get_global_rect().end.x < hud.side_menu.get_global_rect().position.x,
			"opening the shortcuts does not obscure recruitment"
		)
		assert_near(hud.side_menu.get_global_rect().end.x, sidebar_edge)
		var siege := _battle.world.siege
		var device := siege.machines[0]
		var top := BattleSpace.project(device.pos) - Vector2(0.0, 49.0)
		_click_screen(top, MOUSE_BUTTON_LEFT)
		await _play(3)
		assert_eq(panel.selected_engine(), device.id)
		assert_true(panel.field_selected, "the upper part of the painted chassis is clickable")
		var target := siege.fortress.segments[siege.fortress.gate_index - 2]
		var deck := BattleSpace.project(siege.fortress.center(target), siege.fortress.height)
		_click_screen(deck, MOUSE_BUTTON_RIGHT)
		await _play(3)
		assert_eq(_battle.replay.commands.size(), 1, "right-click queues the order while paused")
		# A replay command is queued while paused, not yet applied. Wait for the
		# first completed simulation tick, not a wall-clock delay on a busy machine.
		var order_tick := _battle.world.tick
		_battle.ticker.paused = false
		var deadline := Time.get_ticks_msec() + 10000
		while Time.get_ticks_msec() < deadline:
			await tree.process_frame
			if _battle.runner.is_ready() and _battle.world.tick > order_tick:
				break
			if DisplayServer.get_name() == "headless":
				_battle.call("_on_frame_pre_draw")
		_battle.ticker.paused = true
		var completed := _battle.runner.is_ready() and _battle.world.tick > order_tick
		assert_true(completed, "the queued order must reach a completed simulation tick")
		if completed:
			assert_eq(device.target_section, target.index)
			assert_true(device.player_ordered)
		hud.update_tabs(true, true, false)
		await _play(2)
		assert_near(hud.side_menu.get_global_rect().end.x, sidebar_edge)

	_battle.queue_free()
	await frames(3)


static func _free_site(world: SimWorld, kind: StringName) -> Vector2:
	var zone := StoryFieldCamp.zone(world)
	for x in range(ceili(zone.position.x) + 60, floori(zone.end.x) - 59, 24):
		for y in range(ceili(zone.position.y) + 55, floori(zone.end.y) - 54, 24):
			var at := Vector2(x, y)
			if world.assault_player.field_camp.blocker(world, kind, at).is_empty():
				return at
	return Vector2.INF


func _click(at: Vector2) -> void:
	_click_screen(BattleSpace.project(at), MOUSE_BUTTON_LEFT)


func _click_screen(projected: Vector2, button: MouseButton) -> void:
	var point := _battle.get_global_transform_with_canvas() * projected
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.position = point
		event.pressed = down
		_battle.call("_unhandled_input", event)


func _play(count: int) -> void:
	for i in count:
		await tree.process_frame
		if is_instance_valid(_battle) and DisplayServer.get_name() == "headless":
			_battle.call("_on_frame_pre_draw")
