extends TestCase


func test_road_choices_are_atomic_and_directional() -> void:
	var book := StoryEventChapter.load_default()
	assert_empty(book.errors)
	var state := StoryCampaignState.new()
	var old := JSON.stringify(state.to_dict())
	var offers := book.offers(state, 1, "west_fork", false, false)
	assert_eq(offers[0].id, "fork_council")
	assert_true(book.resolve(state, 1, "", false, false, "fork_council", "listen") == null)
	assert_true(
		book.resolve(state, 1, "west_fork", false, false, "fork_inventory", "continue") == null
	)
	var chosen := book.resolve(state, 1, "west_fork", false, false, "fork_council", "listen")
	assert_true(chosen != null)
	assert_eq(JSON.stringify(state.to_dict()), old)
	assert_eq(chosen.relation("ferdinand", "bruno"), "trust")
	assert_eq(chosen.relation("bruno", "ferdinand"), "")
	assert_true(
		book.resolve(chosen, 1, "west_fork", false, false, "fork_council", "listen") == null
	)
	assert_eq(book.offers(chosen, 1, "west_fork", false, false)[0].id, "fork_inventory")


func test_observed_battle_and_control_are_separate_and_previous_choice_changes_answers() -> void:
	var book := StoryEventChapter.load_default()
	var state := StoryCampaignState.new()
	var chosen := book.resolve(state, 1, "west_fork", false, false, "fork_council", "independent")
	assert_true(chosen != null)
	assert_true(chosen.set_fact("river_watch_lost", true))
	var offers := book.offers(chosen, 2, "river_post", true, false)
	assert_eq(offers[0].id, "river_lost")
	assert_eq(offers[0].choices, PackedStringArray(["revise", "persist"]))
	assert_eq(offers[1].id, "river_occupation")
	assert_true(
		book.resolve(chosen, 2, "river_post", true, false, "river_lost", "credit") == null,
		"old answer cannot ignore the earlier relationship"
	)
	var next := book.resolve(chosen, 2, "river_post", true, false, "river_lost", "revise")
	assert_true(next != null)
	assert_eq(next.relation("ferdinand", "bruno"), "gratitude")
	var unchanged := book.offers(next, 2, "river_post", false, false)
	assert_eq(unchanged[0].id, "road_dawn")
	assert_eq(book.offers(next, 2, "river_post", true, false)[0].id, "river_occupation")
	assert_false(next.knows("reinhard", "river_watch_lost"))


func test_chosen_relationship_changes_final_scene_after_reload() -> void:
	var book := StoryEventChapter.load_default()
	for answer: String in ["trust_after_caution", "keep_caution"]:
		var state := StoryCampaignState.new()
		assert_true(state.set_relation("ferdinand", "reinhard", "caution"))
		assert_true(state.record_choice("road_dawn", "caution"))
		var next := book.resolve(
			state, 4, "reinhard_lands", false, false, "reinhard_council", answer
		)
		assert_true(next != null)
		var loaded := StoryCampaignState.read(next.to_dict())
		var final := "reinhard_open" if answer == "trust_after_caution" else "reinhard_reserved"
		assert_eq(book.offers(loaded, 4, "reinhard_lands", false, false)[0].id, final)
		assert_true(
			book.resolve(loaded, 4, "reinhard_lands", false, false, final, "continue") != null
		)
		assert_eq(loaded.relation("reinhard", "ferdinand"), "")


func test_missing_fallback_or_invalid_catalog_blocks_all_offers() -> void:
	var raw: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StoryEventChapter.PATH)
	)
	(raw["english"] as Dictionary).erase("road.fork_council.title")
	var invalid := StoryEventChapter.parse(JSON.stringify(raw))
	assert_false(invalid.errors.is_empty())
	assert_empty(invalid.offers(StoryCampaignState.new(), 1, "west_fork", false, false))


func test_dialogue_waits_for_an_accepted_receipt_before_showing_the_effect() -> void:
	var book := StoryEventChapter.load_default()
	var state := StoryCampaignState.new()
	var panel := StrategicTalk.new()
	tree.root.add_child(panel)
	panel.size = Vector2(600, 400)
	var calls: Array[String] = []
	var state_box: Array[StoryCampaignState] = [state]
	var allow: Array[bool] = [false]
	var chooser := func(event: String, option: String) -> bool:
		calls.append(event + "/" + option)
		if not allow[0]:
			return false
		var next := book.resolve(state_box[0], 1, "west_fork", false, false, event, option)
		if next == null:
			return false
		state_box[0] = next
		return true
	assert_true(
		panel.present(book.offers(state, 1, "west_fork", false, false), chooser, book.english)
	)
	await frames(1)
	var first := panel._options.get_child(0) as Button
	first.pressed.emit()
	assert_eq(calls.size(), 0, "the preview cannot call the transaction")
	assert_eq(state_box[0], state)
	assert_false(panel._confirming)
	var confirm := panel._options.get_child(0) as Button
	confirm.pressed.emit()
	assert_eq(calls.size(), 1)
	assert_eq(state_box[0], state)
	assert_false(panel._confirming)
	allow[0] = true
	confirm.pressed.emit()
	assert_true(panel._confirming)
	assert_eq(state_box[0].relation("ferdinand", "bruno"), "trust")
	first.pressed.emit()
	confirm.pressed.emit()
	assert_eq(calls.size(), 2, "a late old button cannot commit a second choice")
	assert_true(panel.visible)
	var proceed := panel._options.get_child(0) as Button
	proceed.pressed.emit()
	assert_false(panel.visible)
	assert_true(
		panel.present(
			book.offers(state_box[0], 1, "west_fork", false, false), chooser, book.english
		)
	)
	assert_eq(panel._current.id, "fork_inventory")
	panel.free()
	await frames(1)


func test_dawn_can_interrupt_a_march_without_inventing_an_arrival_or_battle() -> void:
	var book := StoryEventChapter.load_default()
	var state := StoryCampaignState.new()
	assert_eq(book.offers(state, 1, "", false, false).size(), 0)
	assert_true(state.set_fact("river_watch_lost", true))
	var offers := book.offers(state, 2, "", true, true)
	assert_eq(offers.size(), 1)
	assert_eq(offers[0].id, "road_dawn")
	var next := book.resolve(state, 2, "", true, true, "road_dawn", "hope")
	assert_true(next != null)
	assert_eq(next.relation("ferdinand", "reinhard"), "hope")
	assert_eq(book.offers(next, 2, "", true, true).size(), 0)
