extends TestCase
## Native evacuation, legal signed march, actual mandatory story choices and map UI.
## Short route is a test fixture only; production balance/canon remain untouched.

const LOOK = preload("res://src/ui/strategic_map_look.gd")
const SLOT := "arrival_ui"
const RUN := "arrival_report_test"
const GOAL := "reinhard_lands"

var _menu: GameMenu
var _previous_locale: String
var _previous_size: Vector2i
var _previous_reference: Vector2i
var _previous_mode: Window.ContentScaleMode
var _previous_aspect: Window.ContentScaleAspect


func before_each() -> void:
	_previous_locale = TranslationServer.get_locale()
	_previous_size = tree.root.size
	_previous_reference = tree.root.content_scale_size
	_previous_mode = tree.root.content_scale_mode
	_previous_aspect = tree.root.content_scale_aspect
	TranslationServer.set_locale("ru")
	tree.root.size = Vector2i(1280, 720)


func after_each() -> void:
	if is_instance_valid(_menu):
		_menu.queue_free()
	TranslationServer.set_locale(_previous_locale)
	tree.root.content_scale_size = _previous_reference
	tree.root.content_scale_mode = _previous_mode
	tree.root.content_scale_aspect = _previous_aspect
	tree.root.size = _previous_size
	await frames(4)


func _chapter() -> StrategicChapter:
	var raw: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StrategicChapter.EXPANDED_PATH)
	)
	raw["orders"] = []
	(raw["roads"] as Array).append({"a": "west_fork", "b": GOAL, "minutes": 1500})
	return StrategicChapter.parse(JSON.stringify(raw), GameDB.load_default(SimWorld.TICK_RATE))


func _evacuation() -> StoryOperationEvacuated:
	var fixture := preload("res://tests/sim/test_strategic_expanded_battle_ui.gd").new()
	var evidence: Dictionary = fixture._native_evacuation()
	failures.append_array(fixture.failures)
	return evidence.get("manifest") as StoryOperationEvacuated


func _bytes() -> PackedByteArray:
	return FileAccess.get_file_as_bytes(StoryCampaignCheckpoint.slot_path(RUN, SLOT))


func _talk(screen: StrategicMapScreen) -> StrategicTalk:
	return screen.dialogue_host().get_node("StrategicTalk") as StrategicTalk


func _report(screen: StrategicMapScreen) -> StrategicArrivalReport:
	return screen.dialogue_host().get_node("StrategicArrivalReport") as StrategicArrivalReport


func _dismiss_story(talk: StrategicTalk) -> void:
	for i in 16:
		if not talk.visible:
			return
		(talk._options.get_child(0) as Button).pressed.emit()
		await frames(2)
	fail("the authored scene sequence did not finish")


func _open(campaign: StrategicCampaign) -> StrategicMapScreen:
	_menu = GameMenu.new()
	tree.root.add_child(_menu)
	_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu.show_strategic(campaign, true)
	var screen := _menu.strategic_screen
	screen.set_process(false)
	await frames(5)
	return screen


func test_live_arrival_waits_for_final_authored_scene_and_never_writes_report() -> void:
	var chapter := _chapter()
	assert_empty(chapter.errors)
	var manifest := _evacuation()
	assert_true(manifest != null)
	if manifest == null:
		return
	var campaign := StrategicCampaign.begin_evacuated(chapter, RUN, SLOT, manifest)
	assert_true(campaign != null)
	if campaign == null:
		return
	var screen := await _open(campaign)
	var talk := _talk(screen)
	var report := _report(screen)
	assert_false(report.visible)
	assert_false(screen._margin.arrival.visible)
	await _dismiss_story(talk)
	screen.select_place(GOAL)
	assert_false(screen._confirm.disabled, campaign.problem)
	screen.confirm_march()
	screen._commit_clock(1440)
	await frames(3)
	assert_false(campaign.at_goal())
	assert_true(talk.visible, "dawn is mandatory along the route")
	await _dismiss_story(talk)
	screen._commit_clock(60)
	await frames(3)
	assert_true(campaign.at_goal())
	assert_true(talk.visible, "the council still blocks the arrival report")
	assert_false(report.visible)
	assert_false(screen._margin.arrival.visible)
	var before := _bytes()
	(talk._options.get_child(0) as Button).pressed.emit()  # preview council
	assert_eq(_bytes(), before, "preview does not commit")
	assert_false(report.visible)
	(talk._options.get_child(0) as Button).pressed.emit()  # explicit confirm
	assert_false(report.visible, "confirmation is not yet acknowledgement")
	(talk._options.get_child(0) as Button).pressed.emit()  # recorded council
	await frames(2)
	assert_true(talk.visible, "final authored response is still pending")
	assert_false(screen._margin.arrival.visible)
	assert_false(report.visible)
	(talk._options.get_child(0) as Button).pressed.emit()  # actual final response
	before = _bytes()
	assert_false(report.visible, "receipt acknowledgement remains visible")
	(talk._options.get_child(0) as Button).pressed.emit()  # finish final receipt
	await frames(4)
	assert_false(talk.visible)
	assert_true(report.visible, "observed live arrival shows the recap once")
	assert_true(screen._dialogue_blocked)
	assert_eq(_bytes(), before, "arrival report does not write a seen flag or anything else")
	var data := StrategicArrivalReport.record(campaign, StoryEventChapter.load_default())
	assert_eq(data["minute"], 1500)
	assert_eq(data["day"], 2)
	assert_eq(data["gold"], campaign.gold())
	assert_eq(data["powder"], campaign.carried_powder())
	assert_eq(data["evacuated"], manifest.people)
	assert_eq(data["civilians"], manifest.civilians)
	assert_empty(data["verdicts"] as Array, "no fictional fought missions")
	assert_eq(data["latest"], {}, "no fictional battle receipt")
	assert_eq((data["choices"] as Array).size(), 5)
	assert_true(report._base.visible, "the existing base remains reachable")
	await _projected_actions(report)
	assert_eq(_bytes(), before, "viewport rendering is read-only")

	report._base.pressed.emit()
	await frames(4)
	assert_false(report.visible)
	assert_true(screen._retinue.base.visible, "CTA opens current base, not another site")
	assert_eq(_bytes(), before, "opening base alone does not buy training")
	screen._retinue.base._back.pressed.emit()
	await frames(3)
	assert_false(screen._retinue.base.visible)
	assert_false(report.visible, "not re-opened after base")
	assert_true(screen._margin.arrival.visible, "persistent recap action after dismissal")
	assert_eq(_bytes(), before)

	screen._margin.arrival.pressed.emit()
	assert_true(report.visible)
	report._map.pressed.emit()
	assert_false(report.visible)
	assert_false(screen._dialogue_blocked)
	assert_eq(_bytes(), before)
	await _projected_direct_base(screen, before)

	# A completed route reopened from disk never forces the modal again.
	var reopened := StrategicCampaign.load_slot(chapter, RUN, SLOT)
	assert_true(reopened != null)
	if reopened == null:
		return
	_menu.show_strategic(reopened, true)
	await frames(4)
	assert_false(report.visible)
	assert_true(screen._margin.arrival.visible)
	screen._margin.arrival.pressed.emit()
	assert_true(report.visible)
	report._menu.pressed.emit()
	await frames(3)
	assert_false(screen.visible)
	assert_true(_menu.visible)
	assert_eq(_bytes(), before)


func _projected_actions(report: StrategicArrivalReport) -> void:
	tree.root.content_scale_size = Vector2i(1920, 1080)
	tree.root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	tree.root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	for output: Vector2i in [
		Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(740, 380), Vector2i(390, 740)
	]:
		tree.root.size = output
		await frames(10)
		var safe := _projected(report)
		for button: Button in [report._base, report._map, report._menu]:
			assert_true(
				safe.grow(1.0).encloses(_projected(button)), str(output) + " " + button.text
			)
			assert_true(
				_projected(button).size.y >= 44.0,
				str(output) + " target " + str(_projected(button).size.y)
			)
			assert_false(report._scroll.is_ancestor_of(button))
		for index: int in [0, 1, 2, 3]:
			var fact := report._list.get_child(index) as Control
			var exposed := _projected(fact).intersection(_projected(report._scroll))
			assert_true(exposed.size.y >= 18.0, str(output) + " initial readout " + str(index))
	tree.root.size = Vector2i(1280, 720)
	await frames(6)


static func _projected(control: Control) -> Rect2:
	return LOOK.window_transform(control) * Rect2(Vector2.ZERO, control.size)


## Same real goal slot, direct map base button (not the report's separate CTA).
func _projected_direct_base(screen: StrategicMapScreen, before: PackedByteArray) -> void:
	var button := screen._retinue.base_button
	var route := screen._route.text
	for output: Vector2i in [
		Vector2i(1920, 1080),
		Vector2i(1280, 720),
		Vector2i(740, 380),
		Vector2i(390, 740),
		Vector2i(1920, 1080),
	]:
		tree.root.size = output
		await frames(10)
		var compact := screen._columns.vertical
		var scroll := screen._scroll if compact else screen._margin._details_scroll
		assert_true(button.visible and not button.disabled, str(output) + " base available")
		scroll.ensure_control_visible(button)
		await frames(4)
		var target := _projected(button)
		var scale := LOOK.projected_scale(button)
		var font := button.get_theme_font_size("font_size")
		print(
			(
				"direct base %s target %.2fpx font %.2fpx compact=%s"
				% [output, target.size.y, font * scale, compact]
			)
		)
		assert_true(
			_projected(scroll).grow(1.0).encloses(target), str(output) + " base fully scrollable"
		)
		assert_true(not target.intersects(_projected(screen._margin.arrival)))
		assert_eq(screen._route.text, route)
		assert_true(screen._margin.arrival.visible and not screen._margin.arrival.disabled)
		if compact:
			assert_true(
				target.size.y >= 44.0 and target.size.x >= 44.0,
				str(output) + " direct base touch target"
			)
			assert_true(font * scale >= 14.0, str(output) + " direct base text readable")
			var center := tree.root.get_final_transform() * button.get_global_rect().get_center()
			assert_true(Input.emulate_mouse_from_touch)
			for pressed: bool in [true, false]:
				var event := InputEventScreenTouch.new()
				event.position = center
				event.pressed = pressed
				Input.parse_input_event(event)
				Input.flush_buffered_events()
			await frames(3)
			assert_true(screen._retinue.base.visible, "touch directly opens the current legal base")
			screen._retinue.base._back.pressed.emit()
			await frames(3)
			assert_false(screen._retinue.base.visible)
			assert_false(_report(screen).visible, "no duplicate arrival modal")
		else:
			assert_eq(button.custom_minimum_size, Vector2(0.0, 50.0))
			assert_eq(font, 19, "desktop retains original appearance")
			assert_near(target.size.y, 50.0 * scale, 0.1)
		assert_eq(_bytes(), before, "base layout, scroll and opening are read-only")
	tree.root.size = Vector2i(1280, 720)
	await frames(6)
