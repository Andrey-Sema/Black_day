extends TestCase
## Real authored icons inside the same numbered location hit targets, not
## extra controls that compete with the map, list or signed march.

const LOOK = preload("res://src/ui/strategic_map_look.gd")
const FACE = preload("res://src/view/strategic_map_pin_face.gd")
var _screen: StrategicMapScreen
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


func after_each() -> void:
	tree.root.content_scale_mode = _mode as Window.ContentScaleMode
	tree.root.content_scale_aspect = _aspect as Window.ContentScaleAspect
	tree.root.content_scale_size = _reference
	tree.root.size = _window_size
	TranslationServer.set_locale(_locale)
	if is_instance_valid(_screen):
		_screen.queue_free()
	await frames(4)


func test_real_ru_numbered_icons_keep_every_hit_rect_and_existing_route_selection() -> void:
	TranslationServer.set_locale("ru")
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var chapter := StrategicChapter.load_default(db, true)
	assert_empty(chapter.errors)
	var campaign := StrategicCampaign.begin(chapter, "numbered_art", "route")
	assert_true(campaign != null)
	if campaign == null:
		return
	_screen = StrategicMapScreen.new()
	tree.root.add_child(_screen)
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen.set_process(false)
	_screen.open(campaign)
	tree.root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	tree.root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	tree.root.content_scale_size = Vector2i(1920, 1080)
	var original := FileAccess.get_file_as_bytes(
		StoryCampaignCheckpoint.slot_path(campaign.snapshot.run_id, campaign.snapshot.slot_id)
	)
	for output: Vector2i in [
		Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(740, 380), Vector2i(390, 844)
	]:
		tree.root.size = output
		await frames(8)
		var board := _screen.board
		assert_true(board._numbered)
		var visible_art := 0
		var hits: Array[Rect2] = []
		for node: String in chapter.places():
			var pin := board.place_button(node)
			var face := pin.get_node_or_null("NumberedFace") as FACE
			assert_true(face != null, "numbered face exists for %s" % node)
			var local := Rect2(Vector2.ZERO, pin.size)
			var physical := LOOK.window_transform(pin) * local
			assert_true(pin.visible and physical.size.x >= 43.9 and physical.size.y >= 43.9)
			for prior: Rect2 in hits:
				assert_false(physical.intersects(prior))
			hits.append(physical)
			assert_eq(pin.text, str(board.number(node)))
			assert_true(pin.accessibility_name.begins_with(tr(chapter.place(node))))
			var index := chapter.places().find(node) + 1
			assert_true(
				_screen._itinerary._places.get_item_text(index).contains(tr(chapter.place(node)))
			)
			if face == null:
				continue
			assert_eq(face.mouse_filter, Control.MOUSE_FILTER_IGNORE)
			assert_eq(face.focus_mode, Control.FOCUS_NONE)
			if not face.visible:
				assert_true(pin.get_theme_color("font_color").a > 0.9, "readable fallback")
				continue
			visible_art += 1
			var mission := LOOK.mission_icon(campaign.mission_at(node))
			var expected := (
				mission if mission != null else LOOK.icon(str(LOOK.PLACE_ICONS.get(node, "")))
			)
			assert_true(face.art == expected and expected != null)
			assert_eq(face.number_text, pin.text)
			assert_true(local.encloses(face.icon_rect) and local.encloses(face.badge_rect))
			var icon_area := LOOK.window_transform(face) * face.icon_rect
			var badge_area := LOOK.window_transform(face) * face.badge_rect
			assert_true(icon_area.size.x >= 21.9 and icon_area.size.y >= 21.9)
			assert_true(badge_area.size.x >= 14.9 and badge_area.size.y >= 13.9)
			assert_eq(pin.get_theme_color("font_color").a, 0.0, "no duplicate centered number")
		assert_eq(visible_art, chapter.places().size(), "all real graphical badges at %s" % output)
		# The decorative child's own center is the real parent's tap target.
		var target := board.place_button("north_track")
		if output.x >= 1280:
			_click(target)
		else:
			_touch(target)
		await frames(2)
		assert_eq(_screen._destination, "north_track")
		assert_true(target.button_pressed)
		var press := target.get_theme_stylebox("pressed") as StyleBoxFlat
		assert_eq(press.border_color, LOOK.GOLD)
		assert_false(_screen._confirm.disabled)
		assert_eq(_screen._preview["route"], PackedStringArray(["west_fork", "north_track"]))
	assert_eq(
		FileAccess.get_file_as_bytes(
			StoryCampaignCheckpoint.slot_path(campaign.snapshot.run_id, campaign.snapshot.slot_id)
		),
		original
	)


func test_tiny_or_missing_art_fallback_keeps_normal_button_ink_and_restores_it() -> void:
	var pin := Button.new()
	tree.root.add_child(pin)
	pin.text = "10"
	FACE.style(pin, LOOK.FRIENDLY, false)
	var face := FACE.new()
	pin.add_child(face)
	face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pin.size = Vector2(44, 44)
	var icon := LOOK.icon("place_fork")
	assert_true(icon != null)
	face.configure(pin, icon, 1.0, true)
	assert_true(face.visible)
	assert_eq(pin.get_theme_color("font_color").a, 0.0)
	face.configure(pin, icon, 0.25, true)
	assert_false(face.visible)
	assert_eq(pin.get_theme_color("font_color"), LOOK.INK)
	face.configure(pin, icon, 1.0, true)
	assert_true(face.visible)
	face.configure(pin, null, 1.0, true)
	assert_false(face.visible)
	assert_eq(pin.get_theme_color("font_color"), LOOK.INK)
	assert_eq(pin.text, "10")
	pin.queue_free()
	await frames(2)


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
	assert_true(Input.emulate_mouse_from_touch)
	for pressed: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = center
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
