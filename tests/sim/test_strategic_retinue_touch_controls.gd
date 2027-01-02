extends TestCase
## Narrow numeric controls and identity text, sharing the ordinary retinue
## preparation fixture. These are projected window tests, not physical Android.
const PanelFixture = preload("res://tests/sim/test_strategic_retinue_panel.gd")
const OutcomeLayout = preload("res://src/ui/strategic_retinue_layout.gd")

var _panel: StrategicRetinuePanel
var _host: Control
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


func after_each() -> void:
	TranslationServer.set_locale(_previous_locale)
	if is_instance_valid(_host):
		_host.queue_free()
		_host = null
	_panel = null
	tree.root.content_scale_size = _previous_reference
	tree.root.content_scale_mode = _previous_mode
	tree.root.content_scale_aspect = _previous_aspect
	tree.root.size = _previous_size
	await frames(3)


func _small_window() -> void:
	tree.root.content_scale_size = Vector2i(1920, 1080)
	tree.root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	tree.root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	tree.root.size = Vector2i(740, 380)
	_host = Control.new()
	tree.root.add_child(_host)
	_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _tap(control: Control) -> void:
	await _tap_point(PanelFixture._projected(control).get_center())


func _tap_point(center: Vector2) -> void:
	for pressed: bool in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.position = center
		touch.pressed = pressed
		Input.parse_input_event(touch)
		Input.flush_buffered_events()
	await frames(3)


## The built-in SpinBox arrows remain the actual controls, not separately
## implemented amounts. Tap their newly enlarged physical corner/center
## targets and enforce stock/cap plus explicit confirmation on two viewports.
func test_compact_amount_arrows_have_real_touch_targets_and_keep_the_draft() -> void:
	TranslationServer.set_locale("ru")
	_small_window()
	_panel = StrategicRetinuePanel.new()
	_host.add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel.offer(PanelFixture._offer())
	var submitted: Array[Array] = []
	_panel.requested.connect(
		func(
			deploy: PackedInt32Array,
			reserve: PackedInt32Array,
			gold: int,
			powder: int,
			source: String
		) -> void:
			submitted.append([deploy, reserve, gold, powder, source])
	)
	await frames(6)
	await _tap(_panel._resource_toggle)
	for extent: Vector2i in [Vector2i(740, 380), Vector2i(390, 740)]:
		tree.root.size = extent
		await frames(6)
		assert_true(_panel._compact and _panel._resource_page.visible)
		var footer := PanelFixture._projected(_panel._risk)
		_panel._gold.value = 42
		_panel._source.select(0)
		_panel._source.item_selected.emit(0)
		_panel._powder.value = 3
		for spin: SpinBox in [_panel._gold, _panel._powder]:
			var bounds := PanelFixture._projected(spin)
			var hit_width := (
				spin.get_theme_constant("buttons_width")
				* PanelFixture._window_transform(spin).get_scale().x
			)
			assert_true(hit_width >= 43.9, "actual arrow width")
			assert_true(bounds.size.y * 0.5 >= 43.9, "actual height of each arrow")
			assert_true(
				PanelFixture._projected(_panel._scroll).encloses(bounds),
				"both arrows initially visible"
			)
			assert_true(spin.has_theme_icon_override("up") and spin.has_theme_icon_override("down"))
			var value := spin.value
			await _tap_arrow(spin, true, true)
			assert_eq(spin.value, value + 1.0, "tap near upper arrow's outer edge")
			await _tap_arrow(spin, false, false)
			assert_eq(spin.value, value, "tap lower arrow")
		# The existing source selection still clamps the one powder value.
		_panel._source.select(1)
		_panel._source.item_selected.emit(1)
		assert_eq(_panel._powder.max_value, 2.0)
		assert_eq(_panel._powder.value, 2.0)
		await _tap_arrow(_panel._powder, true, false)
		assert_eq(_panel._powder.value, 2.0)
		await _tap_arrow(_panel._powder, false, true)
		assert_eq(_panel._powder.value, 1.0)
		assert_true(_panel._risk.text.contains("42"))
		assert_true(_panel._limits.text.contains("5 / 5"))
		assert_true(_panel._limits.text.contains("3 / 3"))
		assert_eq(PanelFixture._projected(_panel._risk), footer)
		# ScrollContainer uses integer scroll positions; go all the way to its
		# reachable bottom rather than testing ensure_control_visible's floor.
		var track := _panel._scroll.get_v_scroll_bar()
		_panel._scroll.scroll_vertical = ceili(track.max_value - track.page)
		await frames(4)
		assert_true(
			PanelFixture._projected(_panel._scroll).grow(0.01).encloses(
				PanelFixture._projected(_panel._resource_summary)
			),
			"full quote can be scrolled into view"
		)
		assert_eq(PanelFixture._projected(_panel._risk), footer)
		assert_true(
			PanelFixture._projected(_host).encloses(PanelFixture._projected(_panel._confirm))
		)
		assert_true(PanelFixture._projected(_host).encloses(PanelFixture._projected(_panel._back)))
		assert_true(submitted.is_empty(), "amount arrows do not launch a battle")
		_panel._scroll.scroll_vertical = 0
		await frames(3)
	var draft := _panel.draft()
	tree.root.size = Vector2i(1920, 1080)
	await frames(6)
	for spin: SpinBox in [_panel._gold, _panel._powder]:
		assert_false(spin.has_theme_constant_override("buttons_width"))
		assert_false(spin.has_theme_icon_override("up"))
		assert_false(spin.has_theme_stylebox_override("up_background"))
		assert_eq(spin.custom_minimum_size.y, OutcomeLayout.TOUCH_HEIGHT)
	assert_eq(_panel.draft(), draft)
	await _tap(_panel._confirm)
	assert_eq(submitted.size(), 1)
	if submitted.size() == 1:
		assert_eq(
			submitted[0],
			[PackedInt32Array([1, 2, 3, 4, 5]), PackedInt32Array([6, 7, 8]), 42, 1, "site"]
		)


func _tap_arrow(spin: SpinBox, up: bool, edge: bool) -> void:
	var bounds := PanelFixture._projected(spin)
	var width := (
		spin.get_theme_constant("buttons_width")
		* PanelFixture._window_transform(spin).get_scale().x
	)
	var center := Vector2(
		bounds.end.x - (width - 4.0 if edge else width * 0.5),
		bounds.position.y + bounds.size.y * (0.25 if up else 0.75)
	)
	await _tap_point(center)


func test_narrow_squad_identity_keeps_xp_with_its_label_and_restores_desktop() -> void:
	TranslationServer.set_locale("ru")
	_small_window()
	tree.root.size = Vector2i(390, 740)
	var offer := PanelFixture._offer()
	var squad: Dictionary = offer["roster"][0]
	squad.kind = "spearman"
	squad.id = 15
	squad.xp = 0
	var defaults: Dictionary = offer["defaults"]
	defaults.deployed = [15, 2, 3, 4, 5]
	var full := StrategicRetinueText.squad(squad)
	_panel = StrategicRetinuePanel.new()
	_host.add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel.offer(offer)
	var base := StrategicBasePanel.new()
	_host.add_child(base)
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var campaign := StrategicCampaign.new()
	campaign.chapter = StrategicChapter.load_default(GameDB.load_default(SimWorld.TICK_RATE))
	var base_offer := PanelFixture._base_value()
	base_offer.roster = offer.roster
	base.offer(base_offer, campaign)
	await frames(6)
	var retinue_label := _panel._card_rows[0].get_child(0).get_child(1) as Label
	var base_label := base._card_rows[0].get_child(0).get_child(1) as Label
	for label: Label in [retinue_label, base_label]:
		assert_true(
			label.text.contains("опыт\u00a00"),
			"XP and value cannot be split by the ordinary word wrap"
		)
		assert_eq(label.text.replace("\u00a0", " "), full)
		var word := (
			label
			. get_theme_font("font")
			. get_string_size(
				"опыт\u00a00",
				HORIZONTAL_ALIGNMENT_LEFT,
				-1.0,
				label.get_theme_font_size("font_size")
			)
			. x
		)
		assert_true(label.size.x > word, "the nonbreaking phrase fits the actual identity column")
	assert_eq(
		_panel._choices[15].accessibility_name, full, "original accessible identity remains intact"
	)
	tree.root.size = Vector2i(740, 380)
	await frames(6)
	assert_true(retinue_label.text.contains("опыт\u00a00"))
	assert_true(base_label.text.contains("опыт\u00a00"))
	tree.root.size = Vector2i(1920, 1080)
	await frames(6)
	assert_eq(retinue_label.text, full)
	assert_eq(base_label.text, full)
