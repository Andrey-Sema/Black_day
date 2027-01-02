extends TestCase
## Move only the two existing authored route choices into the unused desktop
## tail. Geometry, current selection, focus, disabled state and signed orders
## must survive both responsive parents without a duplicated action.

const LOOK = preload("res://src/ui/strategic_map_look.gd")
const STORE = preload("res://src/core/story_campaign_checkpoint.gd")
const TX = preload("res://src/core/story_strategic_transactions.gd")
const RUN := "map_approach_shelf"
var _screen: StrategicMapScreen
var _campaign: StrategicCampaign
var _window_size: Vector2i
var _reference: Vector2i
var _mode: int
var _aspect: int
var _locale: String


func before_each() -> void:
	_window_size = tree.root.size
	_reference = tree.root.content_scale_size
	_mode = tree.root.content_scale_mode
	_aspect = tree.root.content_scale_aspect
	_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("ru")


func after_each() -> void:
	tree.root.content_scale_mode = _mode as Window.ContentScaleMode
	tree.root.content_scale_aspect = _aspect as Window.ContentScaleAspect
	tree.root.content_scale_size = _reference
	tree.root.size = _window_size
	TranslationServer.set_locale(_locale)
	if is_instance_valid(_screen):
		_screen.queue_free()
	await frames(4)


func _fixture(expanded: bool = true) -> StrategicChapter:
	var path := StrategicChapter.EXPANDED_PATH if expanded else StrategicChapter.PATH
	var raw: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	raw["armies"][0]["party"] = ["militia"]
	raw["stocks"]["player_gold"]["gold"] = 100
	raw["orders"] = []
	for road: Dictionary in raw["roads"]:
		road["minutes"] = 10
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	db.get_unit(&"militia").cost_gold = 17
	db.get_unit(&"militia").squad_size = 4
	return StrategicChapter.parse(JSON.stringify(raw), db)


func _open(slot: String, expanded: bool = true) -> void:
	var chapter := _fixture(expanded)
	assert_empty(chapter.errors)
	_campaign = StrategicCampaign.begin(chapter, RUN, slot)
	assert_true(_campaign != null)
	if _campaign == null:
		return
	_screen = StrategicMapScreen.new()
	tree.root.add_child(_screen)
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen.set_process(false)
	_screen.open(_campaign)
	tree.root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	tree.root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	tree.root.content_scale_size = Vector2i(1920, 1080)
	await frames(5)


func _resize(output: Vector2i) -> void:
	tree.root.size = output
	await frames(10)


func _signed() -> PackedByteArray:
	return FileAccess.get_file_as_bytes(
		STORE.slot_path(_campaign.snapshot.run_id, _campaign.snapshot.slot_id)
	)


func _bounds(control: Control) -> Rect2:
	return LOOK.window_transform(control) * Rect2(Vector2.ZERO, control.size)


func _shelf() -> HBoxContainer:
	return _screen.board.get_node_or_null("ApproachShelf") as HBoxContainer


func _expect_shelf(north: Button, south: Button) -> bool:
	var shelf := _shelf()
	assert_true(shelf != null and shelf.visible, "desktop uses measured free chart tail")
	if shelf == null or not shelf.visible:
		return false
	assert_true(north.get_parent() == shelf and south.get_parent() == shelf)
	assert_eq(shelf.get_child_count(), 2, "no duplicate controls")
	var chart := LOOK.window_transform(_screen.board) * _screen.board._map_rect
	var legend := _bounds(_screen.board._legend)
	var board := _bounds(_screen.board)
	var a := _bounds(north)
	var b := _bounds(south)
	for hit: Rect2 in [a, b]:
		assert_true(board.grow(0.5).encloses(hit))
		assert_true(hit.position.y >= legend.end.y and hit.position.y >= chart.end.y)
		assert_true(hit.size.x >= 43.9 and hit.size.y >= 43.9)
	assert_false(a.intersects(b))
	assert_true(a.position.is_equal_approx(Vector2(chart.position.x, a.position.y)))
	assert_true(is_equal_approx(a.position.y, b.position.y))
	return true


func _expect_sidebar(north: Button, south: Button) -> void:
	var plan := _screen._itinerary
	assert_true(
		north.get_parent() == plan and south.get_parent() == plan, "original responsive order"
	)
	assert_eq(north.get_index(), plan._place_list.get_index() + 1)
	assert_eq(south.get_index(), north.get_index() + 1)
	var shelf := _shelf()
	assert_true(shelf == null or not shelf.visible)


func test_only_roomy_desktop_moves_both_controls_and_reveals_useful_information() -> void:
	await _open("layout")
	if _campaign == null:
		return
	await _resize(Vector2i(390, 740))
	_screen.select_place("river_post")
	var plan := _screen._itinerary
	var north := plan._north
	var south := plan._south
	var original_text := [north.text, south.text, north.tooltip_text, south.tooltip_text]
	var route := _screen._preview
	var saved := _signed()
	_expect_sidebar(north, south)
	for output: Vector2i in [Vector2i(1920, 1080), Vector2i(1280, 720)]:
		await _resize(output)
		if not _expect_shelf(north, south):
			continue
		var sidebar := _bounds(_screen._margin._details_scroll)
		assert_true(
			sidebar.grow(1).encloses(_bounds(_screen._road._intel)),
			"scouting information above fold"
		)
		if output.x == 1920:
			assert_true(
				sidebar.grow(1).encloses(_bounds(_screen._road._scout)),
				"scout action visible without sidebar scroll"
			)
		var first := _bounds(north)
		_screen._margin._details_scroll.scroll_vertical = int(
			_screen._margin._details_scroll.get_v_scroll_bar().max_value
		)
		await frames(3)
		assert_true(_bounds(north).is_equal_approx(first), "route choices fixed as details scroll")
		assert_eq([north.text, south.text, north.tooltip_text, south.tooltip_text], original_text)
		assert_eq(_screen._preview, route)
		assert_true(_signed() == saved)
		_screen._margin.show_map()
	for output: Vector2i in [Vector2i(1024, 600), Vector2i(740, 380), Vector2i(390, 740)]:
		await _resize(output)
		_expect_sidebar(north, south)
		assert_true(_bounds(north).size.y >= 43.9 and _bounds(south).size.y >= 43.9)
		assert_eq([north.text, south.text, north.tooltip_text, south.tooltip_text], original_text)
		assert_eq(_screen._preview, route)
		assert_true(_signed() == saved)


func test_focus_selection_and_authoritative_march_survive_reparent_and_no_alternatives() -> void:
	await _open("march")
	if _campaign == null:
		return
	await _resize(Vector2i(1920, 1080))
	var plan := _screen._itinerary
	var north := plan._north
	var south := plan._south
	if not _expect_shelf(north, south):
		return
	_click(north)
	await frames(2)
	assert_eq(_screen._destination, "north_track")
	assert_true(north.visible and not north.disabled)
	north.grab_focus()
	await frames(2)
	assert_true(north.has_focus())
	var before := _signed()
	var preview := _screen._preview
	await _resize(Vector2i(1024, 600))
	_expect_sidebar(north, south)
	assert_true(north.has_focus(), "keyboard focus survives desktop fallback")
	assert_eq(_screen._preview, preview)
	assert_true(_signed() == before)
	await _resize(Vector2i(1280, 720))
	if not _expect_shelf(north, south):
		return
	assert_true(north.has_focus(), "keyboard focus follows existing Button into shelf")
	# Actual keyboard accept on the reparented other route selects, not marches.
	south.grab_focus()
	for pressed: bool in [true, false]:
		var event := InputEventAction.new()
		event.action = &"ui_accept"
		event.pressed = pressed
		tree.root.push_input(event)
	await frames(2)
	assert_eq(_screen._destination, "south_track")
	assert_true(_signed() == before)
	var route: PackedStringArray = _screen._preview["route"]
	var mission := str(_screen._preview["mission"])
	var expected := TX.plan(_campaign.snapshot, _campaign.chapter.army, route, mission)
	assert_true(expected != null)
	if expected == null:
		return
	_click(_screen._confirm)
	await frames(2)
	assert_true(_campaign.snapshot.write() == expected.write(), "same owner plan")
	assert_true(
		(
			_signed()
			== STORE.encode_strategic(RUN, _campaign.snapshot.slot_id, expected).to_utf8_buffer()
		)
	)
	assert_eq(_campaign.advance(10), 10)
	_screen.refresh_from_campaign()
	await frames(5)
	_expect_sidebar(north, south)
	assert_false(north.visible or south.visible, "no alternatives away from fork")
	var arrived := _signed()
	north.pressed.emit()
	assert_true(_signed() == arrived)


func test_wait_and_classic_do_not_expose_stale_shelf_actions() -> void:
	await _open("wait")
	if _campaign == null:
		return
	await _resize(Vector2i(1920, 1080))
	var plan := _screen._itinerary
	var north := plan._north
	var south := plan._south
	if not _expect_shelf(north, south):
		return
	_screen.select_place("river_post")
	var destination := _screen._destination
	_screen.end_week()
	assert_true(_screen._skip.active)
	assert_true(north.disabled and south.disabled)
	var paused := _signed()
	tree.root.size = Vector2i(740, 380)
	north.pressed.emit()
	south.pressed.emit()
	assert_eq(_screen._destination, destination)
	assert_true(_signed() == paused, "disabled direct stale signals did not commit")
	await frames(2)
	if _screen._skip.active:
		assert_true(north.disabled and south.disabled)
		_screen._toggle_clock()
	await frames(8)
	_expect_sidebar(north, south)
	assert_false(_campaign.snapshot.turn.is_marching(_campaign.chapter.army))
	await _resize(Vector2i(1920, 1080))
	var classic := StrategicCampaign.begin(_fixture(false), RUN, "classic")
	assert_true(classic != null)
	if classic == null:
		return
	_screen.open(classic)
	await frames(10)
	_expect_sidebar(north, south)
	assert_false(north.is_visible_in_tree() or south.is_visible_in_tree())
	var classic_bytes := FileAccess.get_file_as_bytes(STORE.slot_path(RUN, "classic"))
	north.pressed.emit()
	assert_eq(_screen._destination, "")
	assert_true(FileAccess.get_file_as_bytes(STORE.slot_path(RUN, "classic")) == classic_bytes)


func test_actual_wrapped_caption_overflow_falls_back_and_recovers_without_clipping() -> void:
	await _open("overflow")
	if _campaign == null:
		return
	await _resize(Vector2i(1280, 720))
	var plan := _screen._itinerary
	var north := plan._north
	var south := plan._south
	if not _expect_shelf(north, south):
		return
	var saved := _signed()
	var caption := north.text
	north.text = "Северная дорога\n" + "Длинная локализованная подпись. ".repeat(80)
	await frames(12)
	_expect_sidebar(north, south)
	assert_true(north.is_visible_in_tree() and south.is_visible_in_tree())
	assert_true(_signed() == saved)
	north.text = caption
	_screen.refresh_from_campaign()
	await frames(12)
	_expect_shelf(north, south)
	assert_eq(north.text, caption)
	assert_true(_signed() == saved)


func _click(target: Control) -> void:
	var center := target.get_global_rect().get_center()
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = center
		event.pressed = pressed
		tree.root.push_input(event, true)
