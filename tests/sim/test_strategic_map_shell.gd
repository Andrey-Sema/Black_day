extends TestCase
## Window projection, actual input and signed bytes: the view can scroll and
## interpolate, but it cannot move the column or invent a completed minute.

const LOOK = preload("res://src/ui/strategic_map_look.gd")
var _screen: StrategicMapScreen
var _campaign: StrategicCampaign
var _window_size: Vector2i
var _reference: Vector2i
var _scale_mode: int
var _aspect: int
var _locale: String


func before_each() -> void:
	var window := tree.root
	_window_size = window.size
	_reference = window.content_scale_size
	_scale_mode = window.content_scale_mode
	_aspect = window.content_scale_aspect
	_locale = TranslationServer.get_locale()


func after_each() -> void:
	tree.root.content_scale_mode = _scale_mode as Window.ContentScaleMode
	tree.root.content_scale_aspect = _aspect as Window.ContentScaleAspect
	tree.root.content_scale_size = _reference
	tree.root.size = _window_size
	TranslationServer.set_locale(_locale)
	if is_instance_valid(_screen):
		_screen.queue_free()
	await frames(4)
	_screen = null


func _open(chapter: StrategicChapter, slot: String) -> void:
	assert_empty(chapter.errors)
	_campaign = StrategicCampaign.begin(chapter, "map_shell_tests", slot)
	assert_true(_campaign != null)
	_screen = StrategicMapScreen.new()
	tree.root.add_child(_screen)
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen.set_process(false)
	_screen.open(_campaign)
	tree.root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	tree.root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	tree.root.content_scale_size = Vector2i(1920, 1080)
	await frames(5)


func _bounds(control: Control) -> Rect2:
	return LOOK.window_transform(control) * Rect2(Vector2.ZERO, control.size)


func _signed() -> PackedByteArray:
	return FileAccess.get_file_as_bytes(
		StoryCampaignCheckpoint.slot_path(_campaign.snapshot.run_id, _campaign.snapshot.slot_id)
	)


func test_desktop_sidebar_scroll_keeps_map_and_calendar_in_view() -> void:
	await _open(
		StrategicChapter.load_default(GameDB.load_default(SimWorld.TICK_RATE), true), "desktop"
	)
	tree.root.size = Vector2i(1280, 720)
	await frames(8)
	_screen.select_place("north_track")
	await frames(5)
	var before := _signed()
	var board := _bounds(_screen.board)
	var clock := _bounds(_screen._clock)
	var gold := _bounds(_screen._gold)
	var view := _bounds(_screen).grow(1.0)
	assert_true(view.encloses(board), "long sidebar must not enlarge the chart beyond the window")
	assert_true(view.encloses(clock) and view.encloses(gold))
	var card := _screen._details.get_parent()
	var sidebar := card.get_parent() as ScrollContainer
	assert_true(sidebar != null and sidebar != _screen._scroll, "sidebar scrolls independently")
	if sidebar == null:
		return
	sidebar.scroll_vertical = int(sidebar.get_v_scroll_bar().max_value)
	await frames(4)
	assert_true(sidebar.scroll_vertical > 0, "there is genuinely scrollable data below the fold")
	assert_true(_bounds(_screen.board).is_equal_approx(board))
	assert_true(_bounds(_screen._clock).is_equal_approx(clock))
	assert_true(_bounds(_screen._gold).is_equal_approx(gold))
	assert_eq(_signed(), before, "scrolling is not a campaign action")


func test_narrow_chart_and_primary_action_fit_without_initial_scroll() -> void:
	TranslationServer.set_locale("ru")
	await _open(
		StrategicChapter.load_default(GameDB.load_default(SimWorld.TICK_RATE), true), "phone"
	)
	for output: Vector2i in [Vector2i(740, 380), Vector2i(844, 390), Vector2i(390, 844)]:
		tree.root.size = output
		await frames(8)
		_screen.select_place("north_track")
		await frames(5)
		var view := _bounds(_screen).grow(1.0)
		var chart_view := _bounds(_screen._scroll).grow(1.0)
		for control: Control in [
			_screen._back, _screen._pause, _screen._speed_button, _screen._week, _screen._confirm
		]:
			var area := _bounds(control)
			assert_true(view.encloses(area), "toolbar/action must fit at %s" % output)
			assert_true(area.size.x >= 43.9 and area.size.y >= 43.9, "44px touch target")
		for control: Control in [_screen._clock, _screen._gold]:
			assert_true(view.encloses(_bounds(control)), "time/treasury stay visible")
		for node: String in _campaign.chapter.places():
			var pin := _screen.board.place_button(node)
			assert_true(
				pin.visible and chart_view.encloses(_bounds(pin)), "tap %s at %s" % [node, output]
			)
			assert_true(_bounds(pin).size.x >= 43.9 and _bounds(pin).size.y >= 43.9)
		var before := _signed()
		# No scroll-to-focus or direct planner call: touch the painted charter itself.
		_touch(_screen.board.place_button("south_track"))
		await frames(3)
		assert_eq(_screen._destination, "south_track")
		assert_false(_screen._confirm.disabled)
		assert_eq(_signed(), before, "selection is read-only")
		var detail_button := _screen._margin.get("details_jump") as Button
		var map_button := _screen._margin.get("map_jump") as Button
		assert_true(detail_button != null and map_button != null)
		if detail_button == null or map_button == null:
			continue
		var clock := _bounds(_screen._clock)
		detail_button.pressed.emit()
		await frames(4)
		assert_true(_screen._scroll.scroll_vertical > 0)
		assert_true(_bounds(_screen._clock).is_equal_approx(clock))
		assert_true(view.encloses(_bounds(_screen._confirm)))
		map_button.pressed.emit()
		await frames(4)
		assert_eq(_screen._scroll.scroll_vertical, 0)
		assert_true(chart_view.encloses(_bounds(_screen.board.place_button("south_track"))))
		assert_eq(_signed(), before, "navigation between regions is read-only")


func _travel_fixture() -> StrategicChapter:
	var raw: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StrategicChapter.PATH)
	)
	var minutes := [60, 8, 70, 37, 100]
	var roads: Array = raw["roads"]
	for i in roads.size():
		roads[i]["minutes"] = minutes[i]
	raw["orders"] = []
	return StrategicChapter.parse(JSON.stringify(raw), GameDB.load_default(SimWorld.TICK_RATE))


func test_march_readout_crosses_waypoint_before_durable_tick_without_extra_save() -> void:
	await _open(_travel_fixture(), "travel")
	tree.root.size = Vector2i(1280, 720)
	await frames(5)
	_screen.select_place("quarry_post")
	assert_eq(
		_screen._preview["route"], PackedStringArray(["west_fork", "river_mill", "quarry_post"])
	)
	_screen.confirm_march()
	var before := _signed()
	var next := tr("Next stop: %s · %s left") % [tr("The river mills"), tr("%d h %02d m") % [0, 8]]
	var final := (
		tr("March destination: %s · %s left") % [tr("The quarry post"), tr("%d h %02d m") % [0, 45]]
	)
	assert_true(_screen._route.text.contains(next))
	assert_true(_screen._route.text.contains(final))
	_screen._process(9.5 * StrategicMapScreen.DAY_SECONDS / StrategicTurn.DAY_MINUTES)
	assert_eq(_campaign.snapshot.turn.minute(), 0)
	assert_eq(_screen.clock_commits, 0)
	assert_eq(_signed(), before)
	assert_false(_screen._route.text.contains(tr("The river mills")))
	assert_true(
		_screen._route.text.contains(
			(
				tr("March destination: %s · %s left")
				% [tr("The quarry post"), tr("%d h %02d m") % [0, 36]]
			)
		)
	)
	_screen._pause_clock()
	assert_eq(_campaign.snapshot.turn.minute(), 9)
	assert_eq(_screen.clock_commits, 1)
	assert_true(_signed() != before)
	assert_true(
		_screen._route.text.contains(
			(
				tr("March destination: %s · %s left")
				% [tr("The quarry post"), tr("%d h %02d m") % [0, 36]]
			)
		)
	)


func test_story_journal_flushes_elapsed_minutes_before_opening_and_respects_modal() -> void:
	await _open(_travel_fixture(), "journal")
	var requests: Array[int] = []
	var signal_name := &"story_journal_requested"
	assert_true(_screen.has_signal(signal_name))
	if not _screen.has_signal(signal_name):
		return
	_screen.connect(signal_name, func() -> void: requests.append(_campaign.snapshot.turn.minute()))
	_screen.select_place("quarry_post")
	_screen.confirm_march()
	_screen._process(7.5 * StrategicMapScreen.DAY_SECONDS / StrategicTurn.DAY_MINUTES)
	var button := _screen.get("_journal") as Button
	assert_true(button != null and not button.disabled)
	button.pressed.emit()
	assert_eq(requests, [7], "opening journal sees the last durable minute")
	assert_eq(_campaign.snapshot.turn.minute(), 7)
	assert_true(_screen._paused)
	_screen.set_dialogue_blocked(true)
	assert_true(button.disabled)
	button.pressed.emit()
	assert_eq(requests, [7], "blocked modal cannot request another journal")
	var back: Array[bool] = []
	_screen.connect(&"dialogue_back_requested", func() -> void: back.append(true))
	_screen.close()
	assert_eq(back, [true], "modal owner decides whether Back closes its view")
	assert_true(_screen.visible)


func _touch(target: Control) -> void:
	var center := tree.root.get_final_transform() * target.get_global_rect().get_center()
	assert_true(Input.emulate_mouse_from_touch)
	for pressed: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = center
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
