extends TestCase
## Production map button, repeated physical input and stale authentic slot recovery.

const Journal = preload("res://src/ui/strategic_story_journal.gd")
var _host: Control
var _window: Vector2i
var _mode: Window.ContentScaleMode


func before_each() -> void:
	_window = tree.root.size
	_mode = tree.root.content_scale_mode
	tree.root.size = Vector2i(1280, 720)
	tree.root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	_host = Control.new()
	tree.root.add_child(_host)
	_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func after_each() -> void:
	_host.queue_free()
	tree.root.content_scale_mode = _mode
	tree.root.size = _window
	await frames(4)


func _start(slot: String) -> StrategicCampaign:
	var chapter := StrategicChapter.load_default(GameDB.load_default(SimWorld.TICK_RATE))
	return StrategicCampaign.begin(chapter, "story_modal_probe", slot)


func _screen(campaign: StrategicCampaign) -> StrategicMapScreen:
	var screen := StrategicMapScreen.new()
	_host.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	StrategicMapStory.mount(screen)
	screen.open(campaign)
	screen.set_process(false)
	return screen


static func _bytes(campaign: StrategicCampaign) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(
		StoryCampaignCheckpoint.slot_path(campaign.snapshot.run_id, campaign.snapshot.slot_id)
	)


func _click(at: Vector2, repeated: bool = false) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = at
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.double_click = repeated and pressed
		tree.root.push_input(event, true)


func test_pointer_repeat_stays_preview() -> void:
	var campaign := _start("repeat")
	var screen := _screen(campaign)
	await frames(6)
	var talk := screen.dialogue_host().get_node("StrategicTalk") as StrategicTalk
	var initial := _bytes(campaign)
	var first := talk._options.get_child(0) as Button
	var first_at := first.get_global_rect().get_center()
	_click(first_at)
	await frames(2)
	assert_false(talk._confirming)
	assert_eq(talk._selected, "listen")
	var confirm := talk._options.get_child(0) as Button
	_click(first_at, true)
	await frames(3)
	assert_true(_bytes(campaign) == initial, "double click on the original answer must not commit")
	assert_false(talk._confirming)
	# Deliberate pointer movement is accepted immediately, not after a global cooldown.
	var moved := confirm.get_global_rect().get_center() + Vector2(100, 0)
	assert_true(confirm.get_global_rect().has_point(moved))
	_click(moved)
	await frames(2)
	assert_true(talk._confirming)
	assert_eq(campaign.snapshot.story.choice_for("fork_council"), "listen")


func test_stale_save_refuses_and_exits_to_authoritative_reopen() -> void:
	var canonical := _start("stale")
	var stale := StrategicCampaign.load_slot(
		canonical.chapter, canonical.snapshot.run_id, canonical.snapshot.slot_id
	)
	assert_true(stale != null)
	var screen := _screen(stale)
	await frames(4)
	var talk := screen.dialogue_host().get_node("StrategicTalk") as StrategicTalk
	var initial := _bytes(stale)
	(talk._options.get_child(0) as Button).pressed.emit()
	assert_eq(_bytes(stale), initial)
	assert_true(canonical.choose_story("fork_council", "independent"))
	var authoritative := _bytes(canonical)
	(talk._options.get_child(0) as Button).pressed.emit()
	assert_eq(_bytes(canonical), authoritative)
	assert_false(talk._confirming)
	assert_eq(stale.snapshot.story.choice_for("fork_council"), "")
	assert_true(talk._refused)
	assert_true(
		talk._notice.text.contains(tr("You may return to the main menu and reopen the chapter."))
	)
	assert_eq((talk._options.get_child(2) as Button).text, tr("Back to main menu"))
	screen.close()  # Explicit Back after refusal does not commit or overwrite the saved decision.
	assert_false(
		screen.visible, "persistent save refusal must allow safe exit to reopen authoritative slot"
	)
	assert_eq(_bytes(canonical), authoritative)
	var restored := StrategicCampaign.load_slot(
		canonical.chapter, canonical.snapshot.run_id, canonical.snapshot.slot_id
	)
	assert_true(restored != null)
	if restored != null:
		screen.open(restored)
		await frames(4)
		assert_true(talk.visible)
		assert_false(talk._confirming or talk._refused)
		assert_eq(talk._current.id, "fork_inventory")
		assert_eq(restored.snapshot.story.choice_for("fork_council"), "independent")
		assert_true(_bytes(restored) == authoritative)


func _touch(at: Vector2, repeated: bool = false) -> void:
	assert_true(Input.emulate_mouse_from_touch)
	for pressed: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = at
		event.pressed = pressed
		event.double_tap = repeated and pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()


func test_touch_repeat_does_not_commit_and_keyboard_confirmation_remains_available() -> void:
	var campaign := _start("touch_repeat")
	var screen := _screen(campaign)
	await frames(6)
	var talk := screen.dialogue_host().get_node("StrategicTalk") as StrategicTalk
	var initial := _bytes(campaign)
	var at := (talk._options.get_child(0) as Button).get_global_rect().get_center()
	_touch(at)
	await frames(2)
	assert_eq(talk._selected, "listen")
	assert_true(_bytes(campaign) == initial)
	_touch(at, true)
	await frames(2)
	assert_true(_bytes(campaign) == initial, "double tap must not confirm the newly swapped button")
	assert_false(talk._confirming)
	# Exercise the unflagged emulated-pointer guard independently of scheduling.
	# This is a fresh same-position synthetic press, not a real phone timing claim.
	talk._answer_press_at = Time.get_ticks_msec()
	_click(at)
	await frames(2)
	assert_true(_bytes(campaign) == initial)
	assert_false(talk._confirming)
	var confirm := talk._options.get_child(0) as Button
	confirm.grab_focus()
	for pressed: bool in [true, false]:
		var event := InputEventAction.new()
		event.action = &"ui_accept"
		event.pressed = pressed
		tree.root.push_input(event)
	await frames(2)
	assert_true(talk._confirming, "deliberate keyboard action is not delayed by pointer guard")
	assert_eq(campaign.snapshot.story.choice_for("fork_council"), "listen")


func test_real_map_journal_button_pauses_commits_and_back_cannot_skip_mandatory_story() -> void:
	var campaign := _start("journal_button")
	var screen := _screen(campaign)
	await frames(6)
	var talk := screen.dialogue_host().get_node("StrategicTalk") as StrategicTalk
	var journal := screen.dialogue_host().get_node("StrategicStoryJournal") as Journal
	var opening := _bytes(campaign)
	assert_true(screen._journal.disabled)
	screen.close()
	assert_true(screen.visible and talk.visible and screen._dialogue_blocked)
	assert_true(_bytes(campaign) == opening)
	(talk._options.get_child(0) as Button).pressed.emit()
	assert_eq(talk._selected, "listen")
	screen.close()
	assert_eq(talk._selected, "")
	assert_true(screen.visible and talk.visible and screen._dialogue_blocked)
	assert_true(_bytes(campaign) == opening)
	# Complete both mandatory opening scenes through their real UI actions.
	for i in 5:
		(talk._options.get_child(0) as Button).pressed.emit()
		await frames(2)
	assert_false(talk.visible or screen._dialogue_blocked)
	assert_false(screen._journal.disabled)
	var before := _bytes(campaign)
	_click(screen._journal.get_global_rect().get_center())
	await frames(3)
	assert_true(journal.visible and screen._dialogue_blocked and screen._journal.disabled)
	assert_true(_bytes(campaign) == before)
	assert_true(screen._paused)
	screen.close()
	assert_true(screen.visible)
	assert_false(journal.visible or screen._dialogue_blocked)
	assert_true(_bytes(campaign) == before)
	# Opening the journal during motion is a real pause action: commit whole
	# elapsed minutes once; no hidden extra commit while reading/closing it.
	screen.select_place("river_post")
	screen.confirm_march()
	assert_false(screen._paused)
	var minute := campaign.snapshot.turn.minute()
	screen._process(0.75)
	var elapsed := floori(screen._elapsed)
	assert_true(elapsed > 0)
	var commits := screen.clock_commits
	_click(screen._journal.get_global_rect().get_center())
	await frames(3)
	assert_true(journal.visible and screen._paused)
	assert_eq(campaign.snapshot.turn.minute(), minute + elapsed)
	assert_eq(screen.clock_commits, commits + 1)
	var paused := _bytes(campaign)
	for i in 30:
		screen._process(0.1)
	screen.close()
	assert_false(journal.visible or screen._dialogue_blocked)
	assert_true(_bytes(campaign) == paused)
