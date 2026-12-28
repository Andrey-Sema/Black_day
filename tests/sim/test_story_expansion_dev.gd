extends TestCase
## An explicit developer scene only. This does not register a menu or a story chapter.

const Preview = preload("res://tools/qa/story_expansion/dev_panel.gd")
const Run = preload("res://tools/qa/story_expansion/dev_run.gd")

var _panel: Preview
var _surface: SubViewport
var _locale: String


func before_each() -> void:
	_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	_surface = SubViewport.new()
	_surface.size = Vector2i(1200, 900)
	_surface.disable_3d = true
	tree.root.add_child(_surface)
	_panel = Preview.new()
	_surface.add_child(_panel)


func after_each() -> void:
	if is_instance_valid(_surface):
		_surface.free()
	TranslationServer.set_locale(_locale)


func test_the_fixture_view_stacks_on_a_small_viewport_and_keeps_touch_targets() -> void:
	_panel.size = Vector2(480, 800)
	await frames(3)
	assert_eq(_panel._grid.columns, 2)
	assert_eq(_panel._nodes.size(), 4)
	assert_true(_panel._grid.get_global_rect().end.x <= _panel.size.x)
	for button: BaseButton in [
		_panel._start,
		_panel._launch,
		_panel._move,
		_panel._step,
		_panel._play,
		_panel._week,
		_panel._actor_picker
	]:
		assert_true(button.custom_minimum_size.y >= 48.0, String(button.name))
		assert_true(button.get_global_rect().end.x <= _panel.size.x, String(button.name))
	_panel.size = Vector2(1200, 768)
	await frames(3)
	assert_eq(_panel._grid.columns, 4)
	assert_true(_panel._start.visible and not _panel._start.disabled)
	assert_true(_panel._preview.text.contains("Camp → Ford · 5040 min"))


func test_the_developer_preview_clicks_through_a_real_operation_and_two_viewpoints() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	_panel.size = Vector2(1200, 768)
	await frames(3)
	_click(_panel._start)
	assert_eq(_panel.run.stage(), Run.Stage.ROUTE_REPORT)
	assert_eq(_panel.run.turn.day(), 4)
	assert_eq(_panel.run.turn.minute(), 5040)
	assert_eq(_panel.run.pending_id(), "op_1")
	assert_eq(_panel.run.turn.position(Run.SCOUTS).get("elapsed"), 5040)
	await frames(2)
	var read := _panel._choices.get_node_or_null("read_route_report_accept_report") as Button
	if read == null:
		fail("the dispatch officer must get the briefing choice")
		return
	assert_eq(read.text, "Read the dispatch")
	var note := _panel._choices.get_node_or_null("Offer_read_route_report") as Label
	if note == null:
		fail("an eligible offer must display its authored title and body")
		return
	assert_eq(note.text, "Route dispatch\nA report for your eyes only.")
	_click(read)
	assert_true(_panel.run.story.knows("dispatch_officer", "route_report"))
	assert_true(_panel._knowledge.text.contains("Memory · Report · day 4 · Ford"))
	_actor(1)
	assert_false(_panel.run.story.knows("other_officer", "route_report"))
	assert_true(_panel._knowledge.text.contains("No confirmed route report"))
	assert_false(
		_panel._knowledge.text.contains("Memory ·"), "no memory leaks to the other officer"
	)
	assert_true(_panel.run.offers("other_officer").is_empty())
	await frames(2)
	_click(_panel._launch)
	assert_eq(_panel.run.stage(), Run.Stage.BATTLE)
	assert_true(_panel._readout.text.contains("native tick 0"))
	await frames(2)
	_click(_panel._move)
	assert_true(_panel.run.problem.is_empty(), _panel.run.problem)
	assert_eq(
		_panel.run._operation._replay.commands.size(), 1, "the pointer action queued a native order"
	)
	# The same button pressed by a user enqueues one real step, never a fake countdown.
	for index in 12:
		_click(_panel._step)
		assert_eq(_panel.run.battle_tick(), (index + 1) * 100)
	var receipt := _panel.run.receipt
	if receipt == null:
		fail("the developer panel must receive an authoritative tactical result")
		return
	assert_eq(receipt.winner, 0)
	assert_eq(receipt.ending, "held")
	assert_eq(receipt.ticks, 1200)
	assert_eq(_panel.run.stage(), Run.Stage.AFTERMATH)
	assert_true(_panel._readout.text.contains("Native receipt"))
	assert_true(receipt.evidence != null, "the preview uses actual native settlement evidence")
	assert_true(_panel._readout.text.contains("Tactical party"))
	assert_true(_panel.run.offers("other_officer").is_empty())
	assert_true(_panel._choices.get_node_or_null("Offer_other_follow_up") == null)
	assert_true(_panel._choices.get_node_or_null("Offer_follow_up") == null)
	assert_false(_panel.run.choose("other_officer", "other_follow_up", "claim_report"))
	TranslationServer.set_locale("ru")
	_actor(0)
	var followup := _panel._choices.get_node_or_null("follow_up_open_followup") as Button
	if followup == null:
		fail("only the dispatch officer can use the result")
		return
	assert_eq(followup.text, "Продолжить")
	var aftermath := _panel._choices.get_node_or_null("Offer_follow_up") as Label
	if aftermath == null:
		fail("the informed actor gets the translated follow-up")
		return
	assert_true(aftermath.text.begins_with("После обороны\n"))
	await frames(2)
	_click(followup)
	assert_eq(_panel.run.story.choice_for("follow_up"), "open_followup")
	assert_true(_panel.run.story.fact("followup_open"))
	assert_true(_panel.run.story.remembers("dispatch_officer", "dispatch_received"))
	assert_true(_panel.run.offers("dispatch_officer").is_empty())
	_click(_panel._week)
	assert_eq(_panel.run.stage(), Run.Stage.WEEK_DONE)
	assert_eq(_panel.run.turn.minute(), 10080)
	assert_eq(_panel.run.turn.position(Run.GUARDS), {"node": "qa_ford"})
	assert_eq(_panel.run.turn.position(Run.SCOUTS), {"node": "qa_camp"})
	assert_eq(
		_panel.run.turn.order_receipts(),
		[{"id": "scouts_report", "minute": 7000, "status": "accepted"}]
	)
	assert_false(_panel.run.turn.resolve_operation(receipt, Run.RUN, Run.SLOT))


func _actor(index: int) -> void:
	_panel._actor_picker.select(index)
	_panel._actor_picker.item_selected.emit(index)


func _click(button: Button) -> void:
	var input := InputEventMouseButton.new()
	input.button_index = MOUSE_BUTTON_LEFT
	input.position = button.get_global_rect().get_center()
	input.global_position = input.position
	var motion := InputEventMouseMotion.new()
	motion.position = input.position
	motion.global_position = input.position
	_surface.push_input(motion, true)
	input.pressed = true
	input.button_mask = MOUSE_BUTTON_MASK_LEFT
	_surface.push_input(input, true)
	var released := input.duplicate() as InputEventMouseButton
	released.pressed = false
	released.button_mask = 0
	_surface.push_input(released, true)
