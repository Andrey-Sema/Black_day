extends TestCase

const LOOK = preload("res://src/ui/strategic_map_look.gd")
const READOUT = preload("res://src/ui/strategic_map_readout.gd")
## Map interaction, durable clock cadence and independent layout. No mock simulation,
## no ordinary campaign slot, no current balance assumptions in a mechanic assertion.

var _menu: GameMenu
var _screen: StrategicMapScreen
var _campaign: StrategicCampaign


func after_each() -> void:
	if is_instance_valid(_menu):
		_menu.queue_free()
	if is_instance_valid(_screen):
		_screen.queue_free()
	await frames(2)
	_menu = null
	_screen = null


func _start(slot: String) -> void:
	var chapter := StrategicChapter.load_default(GameDB.load_default(SimWorld.TICK_RATE))
	assert_empty(chapter.errors)
	_campaign = StrategicCampaign.begin(chapter, "p1_ui_tests", slot)
	assert_true(_campaign != null)
	_screen = StrategicMapScreen.new()
	tree.root.add_child(_screen)
	_screen.size = Vector2(1280, 720)
	_screen.set_process(false)
	_screen.open(_campaign)
	await frames(4)


func test_experimental_menu_opens_separate_slot_and_resumes_from_disk() -> void:
	_menu = GameMenu.new()
	tree.root.add_child(_menu)
	_menu.open(GameMenu.Mode.MAIN, false)
	await frames(3)
	var buttons: Dictionary = _menu.get("_buttons")
	var entry := buttons[&"strategic"] as Button
	assert_true(entry.visible)
	assert_eq(entry.text, str(TranslationServer.translate("Strategic chapter (experimental)")))
	entry.grab_focus()
	await frames(3)
	_key_accept()
	await frames(3)
	assert_true(_menu.visible and _menu.strategic_screen.visible)
	assert_false((_menu.get("_front") as Control).visible)
	var screen := _menu.strategic_screen
	var campaign := screen.campaign
	assert_true(campaign != null)
	assert_eq(campaign.snapshot.run_id, StrategicMapScreen.RUN)
	assert_eq(campaign.snapshot.slot_id, StrategicMapScreen.SLOT)
	screen.set_process(false)
	var talk := screen.dialogue_host().get_node("StrategicTalk") as StrategicTalk
	assert_true(talk.visible and DataConvert.to_bool(screen.get("_dialogue_blocked")))
	var options := talk.get("_options") as VBoxContainer
	var choice := options.get_child(0) as Button
	var unchanged := campaign.snapshot.turn.minute()
	# A pending story choice prevents navigation; select a genuine button and continue.
	screen.select_place("river_post")
	screen.confirm_march()
	assert_eq(campaign.snapshot.turn.minute(), unchanged)
	assert_false(StrategicMapPreview.moving(campaign))
	var signed_path := StoryCampaignCheckpoint.slot_path(
		campaign.snapshot.run_id, campaign.snapshot.slot_id
	)
	var before_preview := FileAccess.get_file_as_bytes(signed_path)
	_click(choice)
	await frames(2)
	assert_eq(campaign.snapshot.story.relation("ferdinand", "bruno"), "")
	assert_eq(campaign.snapshot.turn.minute(), unchanged)
	assert_eq(FileAccess.get_file_as_bytes(signed_path), before_preview)
	assert_eq((options.get_child(0) as Button).text, tr("Confirm decision"))
	_click(options.get_child(0) as Button)
	await frames(2)
	assert_eq(campaign.snapshot.story.relation("ferdinand", "bruno"), "trust")
	_click(options.get_child(0) as Button)
	await frames(2)
	assert_true(talk.visible)
	_click(options.get_child(0) as Button)
	await frames(2)
	_click(options.get_child(0) as Button)
	await frames(2)
	assert_false(talk.visible or DataConvert.to_bool(screen.get("_dialogue_blocked")))
	# Skip week halts at the first authored dawn, rather than skipping the mandatory scene.
	screen.end_week()
	await frames(2)
	assert_eq(campaign.snapshot.turn.minute(), StrategicTurn.DAY_MINUTES)
	assert_true(talk.visible)
	assert_eq(campaign.story_offers()[0].id, "road_dawn")
	var dawn_preview := FileAccess.get_file_as_bytes(signed_path)
	_click(options.get_child(0) as Button)
	await frames(2)
	assert_eq(campaign.snapshot.story.relation("ferdinand", "reinhard"), "")
	assert_eq(campaign.snapshot.turn.minute(), StrategicTurn.DAY_MINUTES)
	assert_eq(FileAccess.get_file_as_bytes(signed_path), dawn_preview)
	assert_eq((options.get_child(0) as Button).text, tr("Confirm decision"))
	_click(options.get_child(0) as Button)
	await frames(2)
	_click(options.get_child(0) as Button)
	await frames(2)
	assert_false(talk.visible)
	assert_eq(campaign.snapshot.story.relation("ferdinand", "reinhard"), "hope")
	screen.select_place("river_post")
	screen.confirm_march()
	screen._process(4.0)
	var minute := campaign.snapshot.turn.minute()
	assert_true(minute > 0)
	_menu.back()
	minute = campaign.snapshot.turn.minute()
	assert_false(screen.visible)
	assert_true(_menu.visible)
	await frames(2)
	_menu.choose(&"strategic")
	assert_eq(screen.campaign.snapshot.turn.minute(), minute)
	_menu.back()
	assert_true(_menu.visible)
	_menu.open(GameMenu.Mode.PAUSE)
	assert_false(_menu.has_item(&"strategic"))


func test_pointer_route_confirmation_time_and_first_battle_stop() -> void:
	await _start("route")
	var destination := _campaign.chapter.goal
	var pin := _screen.board.place_button(destination)
	_click(pin)
	await frames(3)
	assert_false((_screen.get("_confirm") as Button).disabled)
	var expected := StrategicMapPreview.route(_campaign, destination)
	assert_eq(str(expected["stop"]), "river_post")
	assert_true(not str(expected["mission"]).is_empty())
	var before := _campaign.snapshot.turn.minute()
	var at := _screen.board.marker(_campaign.chapter.army)
	var save_path := StoryCampaignCheckpoint.slot_path(
		_campaign.snapshot.run_id, _campaign.snapshot.slot_id
	)
	_click(_screen.get("_confirm") as Button)
	var saved := FileAccess.get_file_as_bytes(save_path)
	assert_eq(_campaign.snapshot.turn.minute(), before)
	for i in 60:
		_screen._process(0.01)
	assert_eq(_screen.clock_commits, 0, "60 redraw frames did not write the save")
	assert_eq(FileAccess.get_file_as_bytes(save_path), saved)
	assert_true(_screen.board.marker(_campaign.chapter.army).distance_to(at) > 0.0)
	_screen._process(3.0)
	assert_eq(_screen.clock_commits, 1, "one coarse clock commit")
	assert_eq(_campaign.snapshot.turn.minute(), before + StrategicMapScreen.COMMIT_MINUTES)
	assert_true(FileAccess.get_file_as_bytes(save_path) != saved)
	# Week skip stops at the first pending battle rather than jumping to the selected goal.
	_screen.end_week()
	await frames(3)
	assert_eq(_campaign.snapshot.turn.minute(), before + DataConvert.to_int(expected["minutes"]))
	assert_eq(_campaign.snapshot.pending_request().mission_id, str(expected["mission"]))
	assert_false(_campaign.at_goal())
	assert_true((_screen.get("_week") as Button).disabled)
	await frames(3)
	var commits := _screen.clock_commits
	for i in 120:
		_screen._process(0.5)
	assert_eq(_screen.clock_commits, commits, "pending battle freezes map time")
	var requests: Array[StrategicCampaign] = []
	_screen.battle_requested.connect(func(value: StrategicCampaign) -> void: requests.append(value))
	_click(_screen.get("_fight") as Button)
	if _screen._retinue.preparation.visible:
		assert_eq(requests.size(), 0, "P8 requests no launch until confirmed")
		await frames(3)
		_click(_screen._retinue.preparation._confirm)
	assert_eq(requests.size(), 1)
	assert_eq(requests[0], _campaign)
	var reopened := StrategicCampaign.load_slot(
		_campaign.chapter, _campaign.snapshot.run_id, _campaign.snapshot.slot_id
	)
	assert_eq(reopened.snapshot.turn.minute(), _campaign.snapshot.turn.minute())
	assert_eq(reopened.snapshot.pending_request().mission_id, str(expected["mission"]))


func test_touch_and_safe_layout_at_desktop_and_phone_sizes() -> void:
	await _start("touch")
	for extent: Vector2 in [Vector2(1920, 1080), Vector2(1280, 720), Vector2(740, 380)]:
		_screen.size = extent
		await frames(5)
		_screen.layout_safe(Rect2(Vector2(24, 20), extent - Vector2(48, 36)))
		await frames(3)
		var safe := Rect2(Vector2(24, 20), extent - Vector2(48, 36))
		var back := _screen.get("_back") as Button
		assert_true(safe.encloses(back.get_global_rect()), "Back clears simulated notch")
		var pins: Array[Rect2] = []
		for node: String in _campaign.chapter.places():
			var pin := _screen.board.place_button(node)
			var area := Rect2(pin.position, pin.size)
			assert_true(Rect2(Vector2.ZERO, _screen.board.size).encloses(area))
			for other: Rect2 in pins:
				assert_false(area.intersects(other), "Place buttons do not overlap")
			pins.append(area)
	# Scroll the touch target into view on a narrow layout, then exercise Godot's
	# native touch-to-mouse path, not a direct call into the route planner.
	var river := _screen.board.place_button("river_post")
	river.grab_focus()
	await frames(4)
	_touch(river)
	await frames(2)
	assert_false((_screen.get("_confirm") as Button).disabled, "touch selected a route")
	assert_eq(_screen.get("_destination"), "river_post")
	var mill := _screen.board.place_button("river_mill")
	mill.grab_focus()
	await frames(4)
	_key_accept()
	assert_eq(_screen.get("_destination"), "river_mill", "keyboard selects a different node")


func test_painted_chart_and_pins_use_the_same_authored_coordinates() -> void:
	await _start("chart")
	for extent: Vector2 in [Vector2(1500, 900), Vector2(740, 380)]:
		_screen.size = extent
		await frames(4)
		var board := _screen.board
		var origin := board.chart_point(Vector2.ZERO)
		var corner := board.chart_point(StrategicMapBoard.BOARD)
		var chart := Rect2(origin, corner - origin)
		assert_true(chart.has_area())
		assert_true(
			(
				absf(
					(
						chart.size.x / chart.size.y
						- StrategicMapBoard.BOARD.x / StrategicMapBoard.BOARD.y
					)
				)
				< 0.0001
			)
		)
		for place: String in _campaign.chapter.places():
			var source := _campaign.chapter.point(place)
			var local := board.chart_point(source)
			assert_true(chart.has_point(local))
			assert_true(
				local.is_equal_approx(
					chart.position + source * chart.size / StrategicMapBoard.BOARD
				)
			)
			var pin := board.place_button(place)
			assert_true(pin.tooltip_text.begins_with(tr(_campaign.chapter.place(place))))
			if board._numbered:
				assert_eq(pin.text, str(board.number(place)))
			else:
				assert_true(pin.tooltip_text.begins_with(pin.text))
			assert_false(pin.accessibility_name.is_empty())


func test_root_window_projection_keeps_compact_march_action_readable() -> void:
	await _start("projection")
	var window := tree.root
	var original_size := window.size
	var original_mode := window.content_scale_mode
	var original_aspect := window.content_scale_aspect
	var original_reference := window.content_scale_size
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	window.content_scale_size = Vector2i(1920, 1080)
	for output: Vector2i in [Vector2i(1280, 720), Vector2i(740, 380)]:
		window.size = output
		await frames(6)
		_screen.select_place("river_post")
		await frames(3)
		var transform := LOOK.window_transform(_screen)
		var view := transform * Rect2(Vector2.ZERO, _screen.size)
		var compact := output.x < 920
		var columns := _screen.get("_columns") as BoxContainer
		var confirm := _screen.get("_confirm") as Button
		var route := _screen.get("_route") as Label
		assert_true(absf(view.size.x - float(output.x)) < 2.0, "window uses actual output size")
		assert_eq(columns.vertical, compact)
		assert_false(confirm.disabled)
		assert_true(route.text.contains(tr("The river post")))
		if compact:
			var dock := _screen.get("_dock") as PanelContainer
			var projected := LOOK.window_transform(confirm) * Rect2(Vector2.ZERO, confirm.size)
			var font_px := route.get_theme_font_size("font_size") * transform.get_scale().y
			assert_true(dock.is_ancestor_of(confirm), "primary action is outside the scroll")
			assert_true(view.grow(1.0).encloses(projected))
			assert_true(projected.size.y >= 40.0 and font_px >= 13.5)
	window.content_scale_mode = original_mode
	window.content_scale_aspect = original_aspect
	window.content_scale_size = original_reference
	window.size = original_size
	await frames(3)


## The public owner/control split must be visible by selecting a site on touch,
## not only by hovering over a colored pin. No selection commits a transaction.
func test_touch_selected_place_shows_title_and_control_without_enemy_stock() -> void:
	var raw: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StrategicChapter.PATH)
	)
	raw["live_road"] = DataConvert.parse_json(
		FileAccess.get_file_as_string(StrategicChapter.LIVE_ROAD_PATH)
	)
	raw["stocks"]["union_gold"]["gold"] = 4321
	for site: Dictionary in raw["holdings"]["sites"]:
		if site["node"] == "river_post":
			site["controller"] = "union"
	var chapter := StrategicChapter.parse(
		JSON.stringify(raw), GameDB.load_default(SimWorld.TICK_RATE)
	)
	assert_empty(chapter.errors)
	_campaign = StrategicCampaign.begin(chapter, "p1_ui_tests", "touch_authority")
	assert_true(_campaign != null)
	if _campaign == null:
		return
	_screen = StrategicMapScreen.new()
	tree.root.add_child(_screen)
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen.set_process(false)
	_screen.open(_campaign)
	var window := tree.root
	var original_size := window.size
	var original_mode := window.content_scale_mode
	var original_aspect := window.content_scale_aspect
	var original_reference := window.content_scale_size
	var original_locale := TranslationServer.get_locale()
	TranslationServer.set_locale("ru")
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	window.content_scale_size = Vector2i(1920, 1080)
	window.size = Vector2i(740, 380)
	await frames(6)
	var path := StoryCampaignCheckpoint.slot_path(
		_campaign.snapshot.run_id, _campaign.snapshot.slot_id
	)
	var original := FileAccess.get_file_as_bytes(path)
	var pin := _screen.board.place_button("river_post")
	pin.grab_focus()
	await frames(3)
	_touch(pin)
	await frames(3)
	assert_eq(_screen._destination, "river_post")
	assert_true(_screen._route.text.contains(tr("Current control: %s") % tr("Union")))
	assert_true(_screen._route.text.contains(tr("Legal owner: %s") % tr("Our holdings")))
	assert_false(_screen._route.text.contains("river_stock"))
	assert_false(_screen._route.text.contains("union_gold"))
	assert_false(_screen._route.text.contains("4321"))
	assert_true(_campaign.road_enabled())
	var view := LOOK.window_transform(_screen) * Rect2(Vector2.ZERO, _screen.size)
	var action := (
		LOOK.window_transform(_screen._confirm) * Rect2(Vector2.ZERO, _screen._confirm.size)
	)
	var details := LOOK.window_transform(_screen._route) * Rect2(Vector2.ZERO, _screen._route.size)
	assert_true(view.grow(1.0).encloses(action) and action.size.y >= 40)
	assert_true(view.grow(1.0).encloses(details) and not details.intersects(action))
	_screen.select_place("river_mill")
	assert_true(_screen._route.text.contains(tr("No recorded owner")))
	assert_false(_screen._route.text.contains(tr("Legal owner: %s") % tr("Our holdings")))
	assert_eq(FileAccess.get_file_as_bytes(path), original)
	TranslationServer.set_locale(original_locale)
	window.content_scale_mode = original_mode
	window.content_scale_aspect = original_aspect
	window.content_scale_size = original_reference
	window.size = original_size
	await frames(3)


## The chart's hover/accessibility caption must use the same labels as its
## selected-place readout, without exposing untranslated internal actor IDs.
func test_public_ownership_labels_are_consistent_for_unknown_actor() -> void:
	var chapter := StrategicChapter.new()
	chapter.player = "player"
	var board := StrategicMapBoard.new()
	board._chapter = chapter
	var expected := {
		"player": "Our holdings",
		"union": "Union",
		"": "No recorded owner",
		"qa_private_actor": "Other recorded owner",
	}
	for actor: String in expected:
		var source := str(expected[actor])
		var label := str(TranslationServer.translate(StringName(source)))
		assert_eq(board._ownership(actor), label)
		assert_eq(READOUT.ownership(chapter.player, actor), label)
	assert_false(board._ownership("qa_private_actor").contains("qa_private_actor"))
	board.free()


func _click(target: Control) -> void:
	var center := target.get_global_rect().get_center()
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = center
		event.pressed = pressed
		tree.root.push_input(event, true)


func _touch(target: Control) -> void:
	var center := tree.root.get_final_transform() * target.get_global_rect().get_center()
	assert_true(Input.emulate_mouse_from_touch, "native touch emulation is enabled")
	for pressed: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = center
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()


func _key_accept() -> void:
	for pressed: bool in [true, false]:
		var event := InputEventAction.new()
		event.action = &"ui_accept"
		event.pressed = pressed
		tree.root.push_input(event)
