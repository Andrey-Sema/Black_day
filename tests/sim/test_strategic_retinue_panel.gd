extends TestCase
## UI-only preparation layout and numeric display, not a mock native result.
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
	# The dummy display defaults to 64×36. Use a real-size desktop for the
	# original local-extent test, then explicitly resize for projection tests.
	tree.root.size = Vector2i(1920, 1080)


func after_each() -> void:
	TranslationServer.set_locale(_previous_locale)
	if is_instance_valid(_panel):
		_panel.queue_free()
		_panel = null
	if is_instance_valid(_host):
		_host.queue_free()
		_host = null
	tree.root.content_scale_size = _previous_reference
	tree.root.content_scale_mode = _previous_mode
	tree.root.content_scale_aspect = _previous_aspect
	tree.root.size = _previous_size
	await frames(3)


func _choice(panel: StrategicRetinuePanel, id: int, role: int) -> void:
	var control := panel._choices[id]
	control.select(role)
	control.item_selected.emit(role)


static func _offer() -> Dictionary:
	var rows: Array[Dictionary] = []
	for i in 10:
		rows.append(
			{
				"id": i + 1,
				"kind": "militia",
				"name": "",
				"tier": 1,
				"fit": 5 if i < 9 else 0,
				"wounded": [] if i < 9 else [3, 5],
				"xp": i,
				"training_locked": i == 8
			}
		)
	return {
		"enabled": true,
		"can_prepare": true,
		"roster": rows,
		"deploy_limit": 5,
		"reserve_limit": 3,
		"gold_cap": 100,
		"gold_available": 80,
		"powder_cap": 10,
		"powder_carried": 6,
		"powder_site": 2,
		"pending_plan": {},
		"defaults":
		{
			"deployed": [1, 2, 3, 4, 5],
			"reserve": [6, 7, 8],
			"gold": 70,
			"powder": 6,
			"source": "carried"
		}
	}


func test_preparation_panel_has_bounded_selection_and_explicit_risk_on_phone() -> void:
	_panel = StrategicRetinuePanel.new()
	tree.root.add_child(_panel)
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
	_panel.offer(_offer())
	for extent: Vector2 in [Vector2(1920, 1080), Vector2(1280, 720), Vector2(704, 344)]:
		_panel.position = Vector2(20, 16)
		_panel.size = extent
		await frames(4)
		assert_true(Rect2(_panel.position, extent).encloses(_panel._confirm.get_global_rect()))
		assert_true(Rect2(_panel.position, extent).encloses(_panel._back.get_global_rect()))
		assert_true(Rect2(_panel.position, extent).encloses(_panel._limits.get_global_rect()))
		assert_true(Rect2(_panel.position, extent).encloses(_panel._risk.get_global_rect()))
	assert_true(_panel._choices[9].is_item_disabled(StrategicRetinuePanel.DEPLOY))
	assert_true(_panel._choices[10].is_item_disabled(StrategicRetinuePanel.DEPLOY))
	assert_false(_panel._confirm.disabled)
	_choice(_panel, 6, StrategicRetinuePanel.DEPLOY)
	assert_true(_panel._confirm.disabled, "six deployed squads are not accepted")
	_choice(_panel, 1, StrategicRetinuePanel.UNASSIGNED)
	assert_false(_panel._confirm.disabled)
	_panel._source.select(1)
	_panel._source.item_selected.emit(1)
	assert_eq(_panel._powder.max_value, 2.0)
	assert_eq(_panel._powder.value, 2.0, "changing source never risks a larger stock")
	_panel._gold.value = 61
	_panel._powder.value = 1
	assert_true(_panel._risk.text.contains("61"))
	assert_true(_panel._limits.text.contains("5 / 5"))
	# Native touch-to-mouse path at the narrow layout, not a direct method call.
	var center := tree.root.get_final_transform() * _panel._confirm.get_global_rect().get_center()
	for pressed: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = center
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
	await frames(2)
	assert_eq(submitted.size(), 1)
	assert_eq(
		submitted[0], [PackedInt32Array([2, 3, 4, 5, 6]), PackedInt32Array([7, 8]), 61, 1, "site"]
	)


## Exercise actual root Window sizing with the project's canvas_items/expand stretch,
## rather than only assigning a small design-coordinate rectangle to the panel.
func test_projected_narrow_panel_keeps_risk_limit_and_buttons_outside_scrolling_cards() -> void:
	TranslationServer.set_locale("ru")
	_small_window()
	_panel = StrategicRetinuePanel.new()
	_host.add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel.offer(_offer())
	await frames(6)
	assert_eq(_panel._list.columns, 1, "physical width wins over the wide design canvas")
	assert_true(_panel._layout.frame.scale.x > 2.0, "compensates the tiny projected UI")
	var safe := _projected(_host)
	assert_true(absf(safe.size.x - 740.0) < 2.0 and absf(safe.size.y - 380.0) < 2.0)
	var risk_scale := _window_transform(_panel._risk).get_scale().y
	assert_true(_panel._risk.get_theme_font_size("font_size") * risk_scale >= 15.0)
	for control: Control in [_panel._risk, _panel._limits, _panel._confirm, _panel._back]:
		assert_true(safe.encloses(_projected(control)))
		assert_false(_panel._scroll.is_ancestor_of(control), "summary/action must not scroll")
	assert_true(_projected(_panel._confirm).size.y >= 42.0)
	assert_true(_projected(_panel._back).size.y >= 42.0)
	var before := _projected(_panel._risk)
	_panel._scroll.scroll_vertical = 1000
	_panel._gold.value = 47
	await frames(3)
	assert_true(_panel._scroll.scroll_vertical > 0)
	assert_eq(_projected(_panel._risk), before, "gold updates without moving the footer")
	assert_true(_panel._risk.text.contains("47"))
	assert_true(_panel._limits.text.contains("5 / 5"))
	assert_true(_panel._limits.text.contains("3 / 3"))

	tree.root.size = Vector2i(1280, 720)
	await frames(6)
	assert_eq(_panel._list.columns, 2)
	assert_true(_projected(_host).encloses(_projected(_panel._risk)))
	assert_true(_projected(_host).encloses(_projected(_panel._confirm)))


func test_defeat_exact_quote_stays_in_view_with_actions_when_details_scroll() -> void:
	TranslationServer.set_locale("ru")
	_small_window()
	var panel := StrategicBattleOutcome.new()
	_host.add_child(panel)
	var rows: Array[Dictionary] = []
	for i in 20:
		(
			rows
			. append(
				{
					"id": i + 1,
					"kind": "militia",
					"extra_fit": 2,
					"extra_wounded": 0,
					"extra_escaped": 0,
					"fit_return": 1,
					"wounded_return": 0,
				}
			)
		)
	(
		panel
		. show_defeat(
			{
				"token": "test-quote",
				"local_day": 1,
				"gold_open": 100,
				"powder_open": 13,
				"people_open": 63,
				"gold_lost": 51,
				"powder_lost": 7,
				"people_lost": 43,
				"gold_native_lost": 25,
				"gold_extra_lost": 26,
				"powder_native_lost": 3,
				"powder_extra_lost": 4,
				"people_return": 20,
				"people_native_lost": 3,
				"people_native_wounded": 0,
				"people_native_escaped": 0,
				"people_extra_lost": 40,
				"gold_return": 49,
				"powder_return": 6,
				"squads": rows,
			}
		)
	)
	await frames(6)
	var safe := _projected(_host)
	var summary := _projected(panel._summary)
	var icon := panel._outcome_icon
	if icon.visible:
		var projected_icon := _projected(icon)
		assert_true(safe.encloses(projected_icon))
		assert_true(absf(projected_icon.size.x - 30.0) < 1.0)
		assert_true(absf(projected_icon.size.y - 30.0) < 1.0)
		assert_false(projected_icon.intersects(summary))
		assert_true(icon.texture == OutcomeLayout.art("risk"))
	assert_true(panel._summary.visible)
	assert_eq(
		panel._summary.text, tr("Retreat losses: %d gold, %d powder, %d people") % [51, 7, 43]
	)
	assert_true(safe.encloses(summary))
	assert_true(
		panel._detail.text.contains(tr("At risk: %d gold, %d powder, %d people") % [100, 13, 63])
	)
	assert_true(
		panel._detail.text.contains(tr("If you retreat: %d gold and %d powder returned") % [49, 6])
	)
	for action: Button in [panel._retry, panel._retreat]:
		assert_true(safe.encloses(_projected(action)))
		assert_true(_projected(action).size.y >= 42.0)
		assert_false(summary.intersects(_projected(action)))
	panel._detail.scroll_to_line(18)
	await frames(3)
	assert_true(panel._detail.get_v_scroll_bar().value > 0.0)
	assert_eq(_projected(panel._summary), summary)
	assert_false(panel._retreat.disabled)

	panel.show_defeat({})
	await frames(3)
	assert_false(panel._summary.visible, "stale quote is not shown for an unavailable quote")
	assert_true(panel._retreat.disabled, "no confirmation without an exact quote")
	assert_true(icon.texture == OutcomeLayout.art("risk"))


func test_base_keeps_treasury_and_recruitment_visible_after_scrolling_roster() -> void:
	TranslationServer.set_locale("ru")
	_small_window()
	var base := StrategicBasePanel.new()
	_host.add_child(base)
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var campaign := StrategicCampaign.new()
	campaign.chapter = StrategicChapter.load_default(GameDB.load_default(SimWorld.TICK_RATE))
	var value := {
		"node": "reinhard_lands",
		"training_available": true,
		"gold_available": 61,
		"equipment_available": 1,
		"building": "tiltyard",
		"from": "militia",
		"to": "swordsman",
		"training_days": 2,
		"min_xp": 10,
		"roster": _offer()["roster"],
		"training_quotes":
		[{"squad": 1, "from": "militia", "ok": true, "gold": 16, "equipment": 1}],
		"recruit_quote": {"to": "militia", "men": 5, "gold": 11, "ok": true},
	}
	base.offer(value, campaign)
	await frames(6)
	var safe := _projected(_host)
	assert_eq(base._list.columns, 1)
	assert_true(base._train_buttons.has(1), "training still has its own priced squad action")
	assert_true(base._stocks.text.contains("61"))
	assert_true(base._stocks.text.contains("1"))
	for control: Control in [base._stocks, base._recruit_button, base._back]:
		assert_true(safe.encloses(_projected(control)))
		assert_false(base._scroll.is_ancestor_of(control))
	assert_true(_projected(base._recruit_button).size.y >= 42.0)
	var before := _projected(base._recruit_button)
	base._scroll.scroll_vertical = 1000
	await frames(3)
	assert_true(base._scroll.scroll_vertical > 0)
	assert_eq(_projected(base._recruit_button), before)


func _small_window() -> void:
	tree.root.content_scale_size = Vector2i(1920, 1080)
	tree.root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	tree.root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	tree.root.size = Vector2i(740, 380)
	_host = Control.new()
	tree.root.add_child(_host)
	_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


static func _window_transform(control: Control) -> Transform2D:
	return control.get_viewport().get_final_transform() * control.get_global_transform_with_canvas()


static func _projected(control: Control) -> Rect2:
	return _window_transform(control) * Rect2(Vector2.ZERO, control.size)


func test_retinue_compact_roster_and_touch_targets_on_four_viewports() -> void:
	TranslationServer.set_locale("ru")
	_small_window()
	_panel = StrategicRetinuePanel.new()
	_host.add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel.offer(_offer())
	for extent: Vector2i in [
		Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(740, 380), Vector2i(390, 740)
	]:
		tree.root.size = extent
		await frames(6)
		var scroll := _projected(_panel._scroll)
		var visible := 0
		for card: Control in _panel._list.get_children():
			if scroll.encloses(_projected(card)):
				visible += 1
		print(
			"RETINUE_DENSITY ",
			extent,
			" cards=",
			visible,
			" scroll=",
			scroll.size,
			" card=",
			_projected(_panel._cards[1]).size,
			" footer=",
			_projected(_panel._risk).size
		)
		assert_true(
			visible >= (8 if extent.x >= 1280 else (3 if extent.x < 400 else 2)),
			"squads visible without an initial scroll"
		)
		for button: Control in [
			_panel._confirm, _panel._back, _panel._choices[1], _panel._names[1].edit
		]:
			print("RETINUE_CTA ", extent, " touch=", _projected(button).size.y)
			assert_true(_projected(button).size.y >= 43.9, "physical touch target")
		assert_true(_projected(_host).encloses(_projected(_panel._confirm)))


func test_compact_preparation_switches_resources_without_changing_plan() -> void:
	TranslationServer.set_locale("ru")
	_small_window()
	_panel = StrategicRetinuePanel.new()
	_host.add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel.offer(_offer())
	await frames(6)
	assert_true(_panel._resource_toggle.visible)
	assert_true(_panel._roster_page.visible)
	assert_false(_panel._resource_page.visible)
	assert_false(_panel._muster_art.visible)
	assert_true(_projected(_panel._resource_toggle).size.y >= 42.0)
	_choice(_panel, 1, StrategicRetinuePanel.UNASSIGNED)
	_choice(_panel, 6, StrategicRetinuePanel.DEPLOY)
	var plan := _panel.draft()
	_panel._scroll.scroll_vertical = 120
	await frames(3)
	var previous_scroll := _panel._scroll.scroll_vertical
	await _tap(_panel._resource_toggle)
	assert_true(_panel._resource_page.visible)
	assert_false(_panel._roster_page.visible)
	assert_eq(_panel.draft(), plan)
	assert_true(_panel._resource_summary.text.contains("100"))
	assert_true(_panel._resource_summary.text.contains("80"))
	assert_true(_projected(_panel._scroll).encloses(_projected(_panel._gold)))
	assert_true(_projected(_panel._gold).size.y >= 42.0)
	_panel._source.select(1)
	_panel._source.item_selected.emit(1)
	_panel._gold.value = 42
	var edited_plan := _panel.draft()
	await _tap(_panel._resource_toggle)
	assert_true(_panel._roster_page.visible)
	assert_false(_panel._resource_page.visible)
	assert_eq(_panel.draft(), edited_plan)
	assert_eq(_panel._scroll.scroll_vertical, previous_scroll)
	assert_true(_panel._risk.text.contains("42"))
	tree.root.size = Vector2i(1920, 1080)
	await frames(6)
	assert_true(_panel._roster_page.visible and _panel._resource_page.visible)
	assert_false(_panel._resource_toggle.visible)
	assert_true(_panel._muster_art.texture != null and _panel._muster_art.visible)
	assert_eq(_panel.draft(), edited_plan)


static func _base_value() -> Dictionary:
	return {
		"node": "reinhard_lands",
		"training_available": true,
		"gold_available": 61,
		"equipment_available": 1,
		"building": "tiltyard",
		"from": "militia",
		"to": "swordsman",
		"training_days": 2,
		"min_xp": 10,
		"roster": _offer()["roster"],
		"training_quotes":
		[{"squad": 1, "from": "militia", "ok": true, "gold": 16, "equipment": 1}],
		"recruit_quote": {"to": "militia", "men": 5, "gold": 11, "ok": true},
	}


func test_base_compact_roster_and_touch_targets_on_four_viewports() -> void:
	TranslationServer.set_locale("ru")
	_small_window()
	var base := StrategicBasePanel.new()
	_host.add_child(base)
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var campaign := StrategicCampaign.new()
	campaign.chapter = StrategicChapter.load_default(GameDB.load_default(SimWorld.TICK_RATE))
	base.offer(_base_value(), campaign)
	for extent: Vector2i in [
		Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(740, 380), Vector2i(390, 740)
	]:
		tree.root.size = extent
		await frames(6)
		var scroll := _projected(base._scroll)
		var visible := 0
		for card: Control in base._list.get_children():
			if scroll.encloses(_projected(card)):
				visible += 1
		print("RETINUE_BASE_DENSITY ", extent, " cards=", visible, " scroll=", scroll.size)
		assert_true(visible >= (8 if extent.x >= 1280 else 2))
		for button: Button in [base._recruit_button, base._back]:
			print("BASE_CTA ", extent, " touch=", _projected(button).size.y)
			assert_true(_projected(button).size.y >= 43.9, "physical touch target")
			assert_true(_projected(_host).encloses(_projected(button)), "no unsafe clipping")


func test_compact_training_details_and_priced_actions_remain_reachable() -> void:
	TranslationServer.set_locale("ru")
	_small_window()
	var base := StrategicBasePanel.new()
	_host.add_child(base)
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var campaign := StrategicCampaign.new()
	campaign.chapter = StrategicChapter.load_default(GameDB.load_default(SimWorld.TICK_RATE))
	base.offer(_base_value(), campaign)
	await frames(6)
	assert_true(base._training_toggle.visible and base._list.visible)
	assert_false(base._briefing_plate.visible)
	assert_false(base._training_art.visible)
	assert_true(_projected(base._training_toggle).size.y >= 42.0)
	await _tap(base._training_toggle)
	assert_true(base._briefing_plate.visible)
	assert_false(base._list.visible)
	await _tap(base._training_toggle)
	assert_true(base._list.visible)
	assert_true(_projected(base._scroll).encloses(_projected(base._train_buttons[1])))
	var trained: Array[int] = []
	base.training_requested.connect(func(id: int) -> void: trained.append(id))
	await _tap(base._train_buttons[1])
	assert_eq(trained, [1], "only the priced squad action emits its id")
	tree.root.size = Vector2i(1920, 1080)
	await frames(6)
	assert_true(base._briefing_plate.visible and base._list.visible)
	assert_false(base._training_toggle.visible)
	assert_true(base._training_art.texture != null and base._training_art.visible)


func _tap(control: Control) -> void:
	var center := _projected(control).get_center()
	for pressed: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = center
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
	await frames(5)


func test_scaled_modal_fonts_are_scoped_and_portrait_heading_does_not_split_words() -> void:
	TranslationServer.set_locale("ru")
	_small_window()
	tree.root.size = Vector2i(390, 740)
	var outside := Label.new()
	_host.add_child(outside)
	var original := outside.get_theme_font("font") as FontFile
	assert_true(original != null and original.has_char(0x041F))
	var before := original.oversampling
	_panel = StrategicRetinuePanel.new()
	_host.add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel.offer(_offer())
	await frames(6)
	var crisp := _panel._confirm.get_theme_font("font") as FontFile
	assert_true(crisp != original, "scaled modal uses its own vector font")
	assert_eq(crisp.oversampling, 1.0, "explicit physical-pixel font rasterization")
	assert_eq(original.oversampling, before, "global font unchanged")
	assert_true(outside.get_theme_font("font") == original)
	assert_true(_panel._risk.get_theme_font("font") == crisp)
	assert_true(_panel._gold.get_line_edit().get_theme_font("font") == crisp)
	assert_true(_panel._choices[1].get_popup().get_theme_font("font") == crisp)
	assert_true(_panel._source.get_popup().get_theme_font("font") == crisp)
	var title: Label
	for node: Node in _panel.find_children("*", "Label", true, false):
		var label := node as Label
		if label.text == "Prepare the retinue":
			title = label
			break
	assert_true(title != null)
	if title != null:
		var word := (
			title
			. get_theme_font("font")
			. get_string_size(
				"Подготовить",
				HORIZONTAL_ALIGNMENT_LEFT,
				-1.0,
				title.get_theme_font_size("font_size")
			)
			. x
		)
		print("MODAL_HEADING portrait_width=", title.size.x, " first_word=", word)
		assert_true(title.size.x >= word, "first heading word fits without a mid-word split")
		_panel._resource_toggle.pressed.emit()
		await frames(4)
		assert_true(title.size.x >= word, "first word also fits on the resources page")
	var base := StrategicBasePanel.new()
	_host.add_child(base)
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var campaign := StrategicCampaign.new()
	campaign.chapter = StrategicChapter.load_default(GameDB.load_default(SimWorld.TICK_RATE))
	base.offer(_base_value(), campaign)
	await frames(6)
	assert_true(base._back.get_theme_font("font") == crisp, "same cached font across scaled modals")
	tree.root.size = Vector2i(1920, 1080)
	await frames(6)
	assert_true(_panel._confirm.get_theme_font("font") == original, "desktop font restored")
	assert_true(base._back.get_theme_font("font") == original, "desktop font restored")
	assert_eq(original.oversampling, before)
