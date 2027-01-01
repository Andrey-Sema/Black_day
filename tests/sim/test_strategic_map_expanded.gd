extends TestCase
## Fixed 10-location geometry and explicit route times independent of live balance.
## Exercise the same buttons and authoritative facade; never issue an automatic
## march in order to display an alternative preview.

const LOOK = preload("res://src/ui/strategic_map_look.gd")
const RUN := "p6_map_projection_test"
const SLOT := "expanded_chart"
var _screen: StrategicMapScreen
var _campaign: StrategicCampaign


func after_each() -> void:
	if is_instance_valid(_screen):
		_screen.queue_free()
	await frames(2)
	var path := ProjectSettings.globalize_path(StoryCampaignCheckpoint.slot_path(RUN, SLOT))
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func _fixture() -> StrategicChapter:
	var raw: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StrategicChapter.PATH)
	)
	# Fixture uses the same coordinate system but chooses its own route times and
	# strength. Hostile future orders are not presented as known battle stops.
	for row: Dictionary in [
		{"id": "north_track", "name": "North track", "at": [814, 215]},
		{"id": "north_ridge", "name": "North ridge", "at": [560, 240]},
		{"id": "south_track", "name": "South track", "at": [815, 340]},
		{"id": "south_bank", "name": "South bank", "at": [546, 351]},
		{"id": "west_road", "name": "West road", "at": [280, 280]},
	]:
		(raw["nodes"] as Array).append(row)
	var north := ["west_fork", "north_track", "river_post", "north_ridge", "quarry_post"]
	var south := ["west_fork", "south_track", "river_mill", "south_bank", "quarry_post"]
	var shared := ["quarry_post", "west_road", "reinhard_lands"]
	var roads: Array[Dictionary] = []
	for index in range(1, north.size()):
		roads.append({"a": north[index - 1], "b": north[index], "minutes": 11})
		roads.append({"a": south[index - 1], "b": south[index], "minutes": 16})
	for index in range(1, shared.size()):
		roads.append({"a": shared[index - 1], "b": shared[index], "minutes": 17})
	raw["roads"] = roads
	raw["orders"] = []
	raw["live_road"] = {
		"pursuers": ["union_riders"],
		"scout_minutes": 5,
		"scout_memory_minutes": 8,
		"pursuit_horizon_minutes": 20,
		"convoy_capacity": {"powder": 10, "supplies": 5},
	}
	return StrategicChapter.parse(JSON.stringify(raw), GameDB.load_default(SimWorld.TICK_RATE))


func _open(actual: bool = false) -> bool:
	var chapter := (
		StrategicChapter.load_default(GameDB.load_default(SimWorld.TICK_RATE), true)
		if actual
		else _fixture()
	)
	assert_empty(chapter.errors)
	_campaign = StrategicCampaign.begin(chapter, RUN, SLOT)
	assert_true(_campaign != null)
	if _campaign == null:
		return false
	_screen = StrategicMapScreen.new()
	tree.root.add_child(_screen)
	_screen.set_process(false)
	_screen.open(_campaign)
	await frames(3)
	return true


func test_both_authored_roads_show_travel_only_and_commit_the_selected_waypoint() -> void:
	if not await _open():
		return
	var routes := StrategicMapPreview.approaches(_campaign)
	assert_eq(routes.size(), 2)
	assert_eq(routes["north"]["full_minutes"], 4 * 11 + 2 * 17)
	assert_eq(routes["south"]["full_minutes"], 4 * 16 + 2 * 17)
	assert_eq((routes["north"]["known_stops"] as Array).size(), 2)
	assert_eq((routes["south"]["known_stops"] as Array).size(), 1)
	var direct := StrategicMapPreview.route(_campaign, "reinhard_lands")
	assert_eq(direct["full_route"], routes["north"]["full_route"])
	assert_eq(direct["minutes"], 22)
	assert_eq(direct["stop"], "river_post")
	assert_eq(direct["full_minutes"], 78)
	assert_eq(_campaign.road_intel(), {}, "nobody scouted yet")
	var signed := _campaign.snapshot.write()
	var plan := _screen._itinerary
	assert_true(plan.visible and plan._north.visible and plan._south.visible)
	plan._south.pressed.emit()
	assert_eq(_screen._destination, "south_track")
	assert_eq(_screen.board._route, PackedStringArray(["west_fork", "south_track"]))
	assert_eq(_screen.board._forecast, routes["south"]["full_route"])
	assert_eq(_campaign.snapshot.write(), signed, "forecast does not save or issue an order")
	_screen._confirm.pressed.emit()
	assert_eq(_campaign.snapshot.turn.position("column")["node"], "west_fork")
	assert_true(StrategicMapPreview.moving(_campaign))
	assert_eq(_campaign.advance(16), 16)
	assert_eq(_campaign.snapshot.turn.position("column")["node"], "south_track")


func test_expanded_physical_pins_and_location_selector_in_real_window_transform() -> void:
	if not await _open():
		return
	var window := tree.root
	var original_size := window.size
	var original_mode := window.content_scale_mode
	var original_aspect := window.content_scale_aspect
	var original_reference := window.content_scale_size
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	window.content_scale_size = Vector2i(1920, 1080)
	for output: Vector2i in [Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(740, 380)]:
		window.size = output
		await frames(6)
		var board := _screen.board
		var pins: Array[Rect2] = []
		for node: String in _campaign.chapter.places():
			var button := board.place_button(node)
			var local := Rect2(button.position, button.size)
			var physical := LOOK.window_transform(button) * Rect2(Vector2.ZERO, button.size)
			assert_true(button.visible, "%s visible at %s" % [node, output])
			assert_true(board._map_rect.encloses(local), "%s inside chart" % node)
			assert_true(physical.size.x >= 43.9 and physical.size.y >= 43.9)
			assert_true(button.tooltip_text.begins_with(tr(_campaign.chapter.place(node))))
			assert_true(not button.accessibility_name.is_empty())
			for occupied: Rect2 in pins:
				assert_false(occupied.intersects(local), "%s does not overlap" % node)
			pins.append(local)
		assert_eq(pins.size(), 10)
		assert_eq(_screen._itinerary._places.item_count, 11)
		var compact := _screen._columns.vertical
		if compact:
			var itinerary := _screen._itinerary
			assert_true(itinerary._list_toggle.visible and not itinerary._places.visible)
			itinerary._list_toggle.set_pressed(true)
			await frames(3)
			var location: Button = itinerary._location_buttons["south_bank"]
			assert_true(location.is_visible_in_tree())
			var location_area := (
				LOOK.window_transform(location) * Rect2(Vector2.ZERO, location.size)
			)
			assert_true(location_area.size.y >= 43.9)
			location.pressed.emit()
			await frames(3)
			var action := _screen._confirm
			var primary := LOOK.window_transform(action) * Rect2(Vector2.ZERO, action.size)
			var view := LOOK.window_transform(_screen) * Rect2(Vector2.ZERO, _screen.size)
			assert_true(_screen._dock.is_ancestor_of(action) and view.grow(1).encloses(primary))
			assert_true(primary.size.y >= 40 and not action.disabled)
		else:
			var selector: OptionButton = _screen._itinerary._places
			var index := _campaign.chapter.places().find("south_bank") + 1
			selector.select(index)
			selector.item_selected.emit(index)
		assert_eq(_screen._destination, "south_bank")
		assert_true(_screen._route.text.contains("South bank"))
		assert_eq(_screen.board._selected, "south_bank")
	window.content_scale_mode = original_mode
	window.content_scale_aspect = original_aspect
	window.content_scale_size = original_reference
	window.size = original_size
	await frames(3)


func test_experimental_expanded_entry_uses_a_separate_signed_slot() -> void:
	var menu := GameMenu.new()
	tree.root.add_child(menu)
	menu.open(GameMenu.Mode.MAIN, false)
	await frames(3)
	assert_true(
		menu.has_item(&"strategic") and menu.has_item(&"strategic_expanded"),
		"both experimental entries are visible"
	)
	# Leave a distinct, unplayed baseline save in place. Do not close or auto-
	# choose its mandatory introductory dialogue just to switch test modes.
	var base_path := StoryCampaignCheckpoint.slot_path(
		StrategicMapScreen.RUN, StrategicMapScreen.SLOT
	)
	var baseline := StrategicChapter.load_default(GameDB.load_default(SimWorld.TICK_RATE))
	var base := (
		StrategicCampaign.load_slot(baseline, StrategicMapScreen.RUN, StrategicMapScreen.SLOT)
		if FileAccess.file_exists(base_path)
		else StrategicCampaign.begin(baseline, StrategicMapScreen.RUN, StrategicMapScreen.SLOT)
	)
	assert_true(base != null, "baseline opened")
	if base != null:
		assert_eq(base.snapshot.run_id, StrategicMapScreen.RUN)
		assert_eq(base.chapter.places().size(), 5)
	var base_bytes := FileAccess.get_file_as_bytes(base_path)
	menu.choose(&"strategic_expanded")
	await frames(3)
	var expanded := menu.strategic_screen.campaign
	assert_true(
		expanded != null,
		(
			"expanded opened: %s"
			% [StrategicChapter.load_default(GameDB.load_default(SimWorld.TICK_RATE), true).errors]
		)
	)
	if expanded != null:
		assert_eq(expanded.snapshot.run_id, StrategicMapScreen.RUN_EXPANDED)
		assert_eq(expanded.chapter.places().size(), 10)
		var expanded_path := StoryCampaignCheckpoint.slot_path(
			StrategicMapScreen.RUN_EXPANDED, StrategicMapScreen.SLOT
		)
		assert_true(FileAccess.file_exists(expanded_path))
		assert_eq(FileAccess.get_file_as_bytes(base_path), base_bytes)
	# Opening story still blocks the Back action; choose the actual legal buttons.
	var talk := menu.strategic_screen.dialogue_host().get_node("StrategicTalk") as StrategicTalk
	var choices := talk.get("_options") as VBoxContainer
	for ignored in 12:
		if not talk.visible:
			break
		(choices.get_child(0) as Button).pressed.emit()
		await frames(2)
	assert_false(talk.visible)
	menu.back()
	await frames(2)
	assert_eq(menu._lead_action, &"strategic_expanded")
	menu.open(GameMenu.Mode.PAUSE, true)
	assert_false(menu.has_item(&"strategic_expanded"))
	menu.demo = true
	menu.open(GameMenu.Mode.MAIN, false)
	assert_false(menu.has_item(&"strategic_expanded"))
	menu.queue_free()
	await frames(2)


## Real localized production captions and icons, not the shorter synthetic graph.
func test_expanded_russian_location_labels_never_overlap() -> void:
	var previous_locale := TranslationServer.get_locale()
	TranslationServer.set_locale("ru")
	if not await _open(true):
		TranslationServer.set_locale(previous_locale)
		return
	assert_true(
		tr("The fork west of Voyens") != "The fork west of Voyens", "Russian catalog is loaded"
	)
	var window := tree.root
	var original_size := window.size
	var original_mode := window.content_scale_mode
	var original_aspect := window.content_scale_aspect
	var original_reference := window.content_scale_size
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	window.content_scale_size = Vector2i(1920, 1080)
	for output: Vector2i in [Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(740, 380)]:
		window.size = output
		await frames(8)
		_screen.refresh_from_campaign()
		await frames(5)
		var board := _screen.board
		var pins: Array[Rect2] = []
		for node: String in _campaign.chapter.places():
			var button := board.place_button(node)
			var local := Rect2(button.position, button.size)
			var physical := LOOK.window_transform(button) * Rect2(Vector2.ZERO, button.size)
			assert_true(button.visible, "%s visible in %s" % [node, output])
			assert_true(board._map_rect.encloses(local), "%s inside chart in %s" % [node, output])
			assert_true(physical.size.x >= 43.9 and physical.size.y >= 43.9)
			for prior: Rect2 in pins:
				assert_false(
					local.intersects(prior), "%s overlaps a Russian caption in %s" % [node, output]
				)
			pins.append(local)
			var name := tr(_campaign.chapter.place(node))
			assert_true(button.accessibility_name.begins_with(name))
			var index := _campaign.chapter.places().find(node) + 1
			assert_true(_screen._itinerary._places.get_item_text(index).contains(name))
			assert_true(_screen._itinerary._location_buttons[node].text.contains(name))
		assert_eq(pins.size(), 10)
		if board._numbered:
			assert_true(
				_screen._summary.text.contains(
					tr(_campaign.chapter.army_name(_campaign.chapter.army))
				),
				"numbered chart still names the player's column in the roster"
			)
	window.content_scale_mode = original_mode
	window.content_scale_aspect = original_aspect
	window.content_scale_size = original_reference
	window.size = original_size
	TranslationServer.set_locale(previous_locale)
	await frames(3)


func test_selected_mission_illustration_cannot_displace_compact_actions() -> void:
	if not await _open(true):
		return
	var window := tree.root
	var original_size := window.size
	var original_mode := window.content_scale_mode
	var original_aspect := window.content_scale_aspect
	var original_reference := window.content_scale_size
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	window.content_scale_size = Vector2i(1920, 1080)
	window.size = Vector2i(1920, 1080)
	await frames(8)
	var itinerary := _screen._itinerary
	var before := _campaign.snapshot.write()
	_screen.select_place("north_track")
	await frames(5)
	var art := LOOK.mission_scene("road_bandits")
	assert_eq(itinerary._vignette_mission, "road_bandits")
	assert_true(itinerary.size.x * itinerary._projection >= 320.0)
	assert_eq(itinerary._vignette.visible, art != null)
	assert_true(itinerary._vignette.texture == art)
	if art != null:
		assert_eq(art.get_size(), Vector2(768, 384), "optional illustration is 2:1")
		assert_true(itinerary._vignette.size.y <= 150.0)
	assert_eq(_campaign.snapshot.write(), before, "art selection does not issue an order")
	_screen.select_place("west_fork")
	await frames(3)
	assert_false(itinerary._vignette.visible)
	assert_true(itinerary._vignette.texture == null)
	_screen.select_place("north_track")
	var travel := DataConvert.to_int(_screen._preview["minutes"])
	_screen.confirm_march()
	assert_eq(_campaign.advance(travel), travel)
	_screen.refresh_from_campaign()
	await frames(4)
	assert_true(_campaign.snapshot.pending_request() != null)
	assert_eq(itinerary._vignette_mission, "road_bandits", "pending battle retains its own art")
	for output: Vector2i in [Vector2i(1280, 720), Vector2i(740, 380)]:
		window.size = output
		await frames(8)
		assert_false(itinerary._vignette.visible, "art yields space to controls")
		assert_true(itinerary._vignette.texture == null)
		if _screen._columns.vertical:
			var action := _screen._fight
			var physical := LOOK.window_transform(action) * Rect2(Vector2.ZERO, action.size)
			var view := LOOK.window_transform(_screen) * Rect2(Vector2.ZERO, _screen.size)
			assert_true(action.visible and not action.disabled)
			assert_true(_screen._dock.is_ancestor_of(action) and view.grow(1).encloses(physical))
			assert_true(physical.size.y >= 40.0)
	window.content_scale_mode = original_mode
	window.content_scale_aspect = original_aspect
	window.content_scale_size = original_reference
	window.size = original_size
	await frames(3)
