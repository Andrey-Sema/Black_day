extends TestCase
## Uses a real assault scene and feeds the same pointer events as mouse and touch controls.

const SCENE := "res://scenes/sandbox/battle_sandbox.tscn"

var _battle: BattleSession


func test_click_and_tap_build_only_inside_the_expedition_camp() -> void:
	var native := NativeBridge.enabled and NativeBridge.available()
	await _check_placement(false, native)


func test_native_tap_builds_on_the_same_grid_as_the_preview() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	await _check_placement(true, true)


func test_script_placement_keeps_the_fractional_point() -> void:
	await _check_placement(false, false)


func _check_placement(valid_touch: bool, native: Variant) -> void:
	_battle = (load(SCENE) as PackedScene).instantiate() as BattleSession
	var hud := _battle._hud
	hud.menu.allow_quit = false
	tree.root.add_child(_battle)
	await _frames(3)
	if native is bool:
		hud.options.native_battles = DataConvert.to_bool(native)
	hud.menu.hide()
	# Boot can restore an unrelated active profile from preceding tests.
	_battle._story.profile = StoryProfile.new()
	_battle._story.profile.name = "field_camp_ui_test"
	_battle._story.profile.completed = PackedStringArray([_battle.db.story.start])
	_battle._story.request("deploy", "ridge_pass")
	await _frames(3)
	assert_true(hud.engines.visible, "the camp is visible during preparations")
	assert_false(hud.engines._combat.is_visible_in_tree(), "engine orders unlock during battle")
	_battle.ticker.paused = true
	hud.campaign_panel._advance.pressed.emit()
	await _frames(3)

	var world := _battle.world
	var actual_native := _battle.runner.live != null
	var requested_native := DataConvert.to_bool(native, true)
	var available := NativeBridge.enabled and NativeBridge.available()
	assert_eq(
		actual_native, requested_native and available, "the chosen owner must handle the click"
	)
	var panel := hud.engines
	var camp := world.assault_player.field_camp
	assert_true(panel._camp_row.is_visible_in_tree())
	assert_eq(panel._camp_offers.item_count, StoryFieldCamp.BUILDINGS.size())
	assert_false(panel._camp_place.disabled)
	var kind := panel._selected_camp_kind()
	var cost: int = camp.offers[kind]
	var gold := world.assault_player.gold_left()

	panel._camp_place.pressed.emit()
	await _frames(1)
	assert_true(panel.camp_armed())
	var empty_site := _free_site(world, kind)
	assert_true(empty_site.is_finite(), "fixture has an empty piece of camp")
	var castle := world.siege.keep.point
	_pointer(castle, not valid_touch)
	await _frames(2)
	assert_true(panel.camp_armed(), "an invalid tap does not exit the building tool")
	assert_eq(panel._camp_problem, "Build inside your expedition camp.")
	assert_eq(_battle.replay.commands.size(), 0)
	assert_eq(world.assault_player.gold_left(), gold)

	if empty_site.is_finite():
		assert_false(
			empty_site == empty_site.round(), "the pointer fixture must not start integral"
		)
		var expected := empty_site.round() if actual_native else empty_site
		panel.preview_camp(world, BattleSpace.project(empty_site))
		assert_true(panel._camp_valid, "the same point is legal in the ghost before it is sent")
		var footprint := StoryFieldCamp.footprint(expected)
		assert_true(
			panel._camp_footprint[0].is_equal_approx(BattleSpace.project(footprint.position))
		)
		_pointer(empty_site, valid_touch)
		await _frames(3)
		assert_false(panel.camp_armed())
		assert_eq(_battle.replay.commands.size(), 1, "building is a replayable command")
		if not _battle.replay.commands.is_empty():
			var order := _battle.replay.commands[0] as AssaultPlayerCommand
			assert_true(order != null and order.point.is_equal_approx(expected))
		assert_false(camp.entries.has(kind), "the tactical pause holds the simulation")
		_battle.runner.collect()
		_battle.runner.start(2)
		_battle.runner.collect()
		await _frames(2)
		assert_true(camp.entries.has(kind))
		assert_eq(world.assault_player.gold_left(), gold - cost)
		assert_true(panel._camp_place.disabled, "a camp building can be bought only once today")
		var work: SiegeMachine = camp.entries.get(kind)
		assert_true(work != null and not panel.select_engine(work.id), "a work is not an engine")

	_battle.queue_free()
	await frames(3)


static func _free_site(world: SimWorld, kind: StringName) -> Vector2:
	var zone := StoryFieldCamp.zone(world)
	for x in range(ceili(zone.position.x) + 60, floori(zone.end.x) - 59, 24):
		for y in range(ceili(zone.position.y) + 55, floori(zone.end.y) - 54, 24):
			var at := Vector2(x, y) + Vector2(0.25, 0.375)
			var camp := world.assault_player.field_camp
			if (
				camp.blocker(world, kind, at).is_empty()
				and camp.blocker(world, kind, at.round()).is_empty()
			):
				return at
	return Vector2.INF


func _pointer(at: Vector2, touch: bool) -> void:
	var viewport := _battle.get_global_transform_with_canvas() * BattleSpace.project(at)
	for down: bool in [true, false]:
		if touch:
			var event := InputEventScreenTouch.new()
			event.position = viewport
			event.pressed = down
			_battle.call("_unhandled_input", event)
		else:
			var event := InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_LEFT
			event.position = viewport
			event.pressed = down
			_battle.call("_unhandled_input", event)


func _frames(count: int) -> void:
	for i in count:
		await tree.process_frame
		if is_instance_valid(_battle) and DisplayServer.get_name() == "headless":
			_battle.call("_on_frame_pre_draw")
