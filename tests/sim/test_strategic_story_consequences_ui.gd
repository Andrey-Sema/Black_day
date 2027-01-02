extends TestCase
## Actual signed slot, real map housing and the production story panel. No new
## authority in UI; these tests do not simulate a human narrative playtest.

const LOOK = preload("res://src/ui/strategic_map_look.gd")
const Journal = preload("res://src/ui/strategic_story_journal.gd")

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
	TranslationServer.set_locale("ru")
	tree.root.size = Vector2i(1280, 720)
	_host = Control.new()
	tree.root.add_child(_host)
	_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func after_each() -> void:
	if is_instance_valid(_host):
		_host.queue_free()
	TranslationServer.set_locale(_previous_locale)
	tree.root.content_scale_size = _previous_reference
	tree.root.content_scale_mode = _previous_mode
	tree.root.content_scale_aspect = _previous_aspect
	tree.root.size = _previous_size
	await frames(4)


static func _start(slot: String) -> StrategicCampaign:
	var chapter := StrategicChapter.load_default(GameDB.load_default(SimWorld.TICK_RATE))
	return StrategicCampaign.begin(chapter, "story_consequences_ui", slot)


static func _bytes(campaign: StrategicCampaign) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(
		StoryCampaignCheckpoint.slot_path(campaign.snapshot.run_id, campaign.snapshot.slot_id)
	)


func _talk(campaign: StrategicCampaign) -> StrategicTalk:
	var panel := StrategicTalk.new()
	_host.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	assert_true(
		panel.present(
			campaign.story_offers(), campaign.choose_story, campaign.story_words(), campaign
		)
	)
	return panel


func test_branch_preview_never_writes_signed_slot_or_calls_transaction() -> void:
	var campaign := _start("preview")
	assert_true(campaign != null)
	if campaign == null:
		return
	var panel := _talk(campaign)
	await frames(3)
	var initial := _bytes(campaign)
	var first := panel._options.get_child(0) as Button
	first.pressed.emit()
	assert_eq(_bytes(campaign), initial, "preview is not a committed decision")
	assert_eq(campaign.snapshot.story.choice_for("fork_council"), "")
	assert_false(panel._confirming)
	assert_eq(panel._selected, "listen")
	assert_true(
		panel._notice.text.contains(tr("Nothing is recorded until you confirm the decision."))
	)
	# A refresh of the same offer does not discard preview; a removed choice button
	# cannot replay, even before the queued scene-tree deletion.
	assert_true(
		panel.present(
			campaign.story_offers(), campaign.choose_story, campaign.story_words(), campaign
		)
	)
	first.pressed.emit()
	assert_eq(_bytes(campaign), initial)
	assert_eq(panel._selected, "listen")
	(panel._options.get_child(1) as Button).pressed.emit()
	assert_eq(_bytes(campaign), initial, "changing the selected answer is free")
	(panel._options.get_child(1) as Button).pressed.emit()
	assert_eq(panel._selected, "independent")
	var confirm := panel._options.get_child(0) as Button
	confirm.pressed.emit()
	assert_true(panel._confirming)
	assert_eq(campaign.snapshot.story.choice_for("fork_council"), "independent")
	assert_eq(campaign.snapshot.story.relation("ferdinand", "bruno"), "independence")
	assert_eq(campaign.snapshot.story.relation("bruno", "ferdinand"), "")
	var committed := _bytes(campaign)
	assert_true(committed != initial)
	confirm.pressed.emit()
	first.pressed.emit()
	assert_eq(_bytes(campaign), committed, "stale confirmation is not another receipt")
	assert_eq(campaign.snapshot.story.choices().size(), 1)
	var loaded := StrategicCampaign.load_slot(
		campaign.chapter, campaign.snapshot.run_id, campaign.snapshot.slot_id
	)
	assert_true(loaded != null)
	if loaded != null:
		assert_eq(loaded.snapshot.story.choice_for("fork_council"), "independent")
		assert_true(
			panel.present(loaded.story_offers(), loaded.choose_story, loaded.story_words(), loaded)
		)
		assert_false(panel._confirming, "a cold reopen cannot inherit stale receipt UI")
		assert_eq(panel._current.id, "fork_inventory")


func test_switching_owner_discards_uncommitted_selection() -> void:
	var first := _start("owner_a")
	var second := _start("owner_b")
	assert_true(first != null and second != null)
	if first == null or second == null:
		return
	var panel := _talk(first)
	var a := _bytes(first)
	var b := _bytes(second)
	(panel._options.get_child(0) as Button).pressed.emit()
	var stale := panel._options.get_child(0) as Button
	assert_true(
		panel.present(second.story_offers(), second.choose_story, second.story_words(), second)
	)
	stale.pressed.emit()
	assert_eq(panel._selected, "")
	assert_eq(_bytes(first), a)
	assert_eq(_bytes(second), b)
	assert_eq(second.snapshot.story.choice_for("fork_council"), "")


func test_journal_after_reload_has_only_recorded_public_choices() -> void:
	var campaign := _start("journal")
	assert_true(campaign != null)
	if campaign == null:
		return
	assert_true(campaign.choose_story("fork_council", "independent"))
	assert_true(campaign.choose_story("fork_inventory", "continue"))
	var signed_before := _bytes(campaign)
	var loaded := StrategicCampaign.load_slot(
		campaign.chapter, campaign.snapshot.run_id, campaign.snapshot.slot_id
	)
	assert_true(loaded != null)
	if loaded == null:
		return
	var state := loaded.snapshot.story
	var book := StoryEventChapter.load_default()
	var rows := Journal.recorded(state, book)
	assert_eq(rows.size(), 2)
	assert_eq(rows[0]["id"], "fork_council")
	assert_eq(rows[0]["answer"], "road.fork_council.independent")
	assert_eq(rows[1]["id"], "fork_inventory")
	var journal := Journal.new()
	_host.add_child(journal)
	journal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	assert_true(journal.show_record(loaded))
	await frames(3)
	assert_true(journal._summary.text.contains("2"))
	var outlook := journal._list.get_child(1) as Label
	assert_true(outlook.text.contains(tr("Independence")))
	assert_false(outlook.text.contains(tr("Gratitude")), "future outcomes are not forecast")
	assert_eq(_bytes(loaded), signed_before)
	journal._close.pressed.emit()
	assert_false(journal.visible)
	assert_eq(_bytes(loaded), signed_before)
	# The presentation filter never enumerates arbitrary story facts and private
	# relationship/knowledge. These sentinel values exist only in an isolated state.
	var isolated := StoryCampaignState.read(state.to_dict())
	assert_true(isolated.record_choice("unknown_secret_decision", "reveal"))
	assert_true(isolated.record_choice("mill_road", "invalid_answer"))
	assert_true(isolated.set_relation("bruno", "ferdinand", "gratitude"))
	assert_true(isolated.observe("reinhard", "private_fact", "spy", "confirmed", 1))
	assert_eq(Journal.recorded(isolated, book), rows)


func test_all_authored_dialogue_scenes_have_matching_illustrations() -> void:
	var raw: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StoryEventChapter.PATH)
	)
	var events: Array = raw["events"]
	assert_eq(StrategicTalk.ILLUSTRATION.size(), events.size())
	for value: Dictionary in events:
		var id := str(value["id"])
		var scene := str(StrategicTalk.ILLUSTRATION.get(id, ""))
		assert_false(scene.is_empty(), id)
		var art := LOOK.texture(LOOK.ART + "ui_story_" + scene + ".webp")
		assert_true(art != null, id)
		if art != null:
			assert_true(art.get_width() > 0 and art.get_height() > 0, id)


func test_narrow_russian_dialogue_and_journal_keep_actions_out_of_scroll() -> void:
	tree.root.content_scale_size = Vector2i(1920, 1080)
	tree.root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	tree.root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	tree.root.size = Vector2i(740, 380)
	await frames(4)
	var campaign := _start("narrow")
	assert_true(campaign != null)
	if campaign == null:
		return
	var panel := _talk(campaign)
	await frames(8)
	var safe := _projected(_host)
	assert_near(safe.size.x, 740.0, 2.0)
	assert_near(safe.size.y, 380.0, 2.0)
	assert_true(panel._illustration.visible)
	for child: Node in panel._options.get_children():
		var button := child as Button
		assert_true(safe.encloses(_projected(button)))
		assert_true(_projected(button).size.y >= 42.0)
		assert_false(panel._scroll.is_ancestor_of(button))
	var selected := panel._options.get_child(0) as Button
	selected.pressed.emit()
	await frames(6)
	var confirm := panel._options.get_child(0) as Button
	var cancel := panel._options.get_child(1) as Button
	for button: Button in [confirm, cancel]:
		assert_true(safe.encloses(_projected(button)))
		assert_true(_projected(button).size.y >= 42.0)
		assert_false(panel._scroll.is_ancestor_of(button))
	confirm.pressed.emit()
	await frames(3)
	assert_true(safe.encloses(_projected(panel._options.get_child(0) as Button)))
	panel.hide()
	var journal := Journal.new()
	_host.add_child(journal)
	journal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	assert_true(journal.show_record(campaign))
	await frames(6)
	assert_true(safe.encloses(_projected(journal._close)))
	assert_true(_projected(journal._close).size.y >= 42.0)
	assert_false(journal._scroll.is_ancestor_of(journal._close))


static func _projected(control: Control) -> Rect2:
	return LOOK.window_transform(control) * Rect2(Vector2.ZERO, control.size)


func test_small_viewport_narrative_precedes_art_and_first_line_is_visible() -> void:
	tree.root.content_scale_size = Vector2i(1920, 1080)
	tree.root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	tree.root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	tree.root.size = Vector2i(740, 380)
	var campaign := _start("compact_art")
	assert_true(campaign != null)
	if campaign == null:
		return
	var panel := _talk(campaign)
	var signed := _bytes(campaign)
	for output: Vector2i in [Vector2i(740, 380), Vector2i(390, 740), Vector2i(1920, 1080)]:
		tree.root.size = output
		await frames(10)
		assert_true(panel._illustration.visible)
		var art_first := output.x >= 600 and output.y >= 560
		assert_eq(panel._illustration.get_index() < panel._body.get_index(), art_first)
		var exposed := _projected(panel._body).intersection(_projected(panel._scroll))
		assert_true(exposed.size.y >= 18.0, str(output) + " narrative visible without scrolling")
		assert_true(panel._scroll.scroll_vertical == 0)
		for child: Node in panel._options.get_children():
			var button := child as Button
			assert_true(_projected(_host).grow(1.0).encloses(_projected(button)))
			assert_true(_projected(button).size.y >= 44.0, str(output) + " choice target")
		assert_eq(_bytes(campaign), signed)
	# In the short preview and receipt, the selected/recorded text must be
	# visible before any decorative art. Choices remain fixed outside scroll.
	tree.root.size = Vector2i(740, 380)
	await frames(8)
	(panel._options.get_child(0) as Button).pressed.emit()
	await frames(5)
	assert_true(panel._notice.visible)
	assert_true(_projected(panel._notice).intersection(_projected(panel._scroll)).size.y >= 18.0)
	assert_eq(_bytes(campaign), signed)
	(panel._options.get_child(0) as Button).pressed.emit()
	await frames(5)
	assert_true(panel._confirming)
	assert_true(_projected(panel._notice).intersection(_projected(panel._scroll)).size.y >= 18.0)
	assert_true(
		_projected(_host).grow(1.0).encloses(_projected(panel._options.get_child(0) as Button))
	)
