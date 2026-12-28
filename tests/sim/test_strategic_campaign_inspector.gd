extends TestCase
## The developer panel reads the same signed estate as the native integration probe.
## It cannot create, settle, or advance an operation. Exercise actual GUI input headlessly.

const Fixture = preload("res://tools/qa/strategic_campaign/fixture.gd")
const InspectorScene = preload("res://tools/qa/strategic_campaign_panel/panel.tscn")
const Tx = preload("res://src/core/story_strategic_transactions.gd")

var _viewport: SubViewport


func after_each() -> void:
	if is_instance_valid(_viewport):
		_viewport.queue_free()
		await frames(2)


func test_desktop_inspector_click_reads_signed_snapshot_without_writing() -> void:
	await _exercise(Vector2i(1200, 768), "desktop")


func test_narrow_inspector_click_reads_signed_snapshot_without_writing() -> void:
	await _exercise(Vector2i(480, 800), "narrow")


func _exercise(dimensions: Vector2i, slot: String) -> void:
	var run := "qa_inspector_ui"
	_viewport = SubViewport.new()
	_viewport.size = dimensions
	tree.root.add_child(_viewport)
	var panel := InspectorScene.instantiate() as PanelContainer
	panel.set("run_id", run)
	panel.set("slot_id", slot)
	_viewport.add_child(panel)
	await frames(3)
	_assert_layout(panel, dimensions)
	var status := panel.find_child("SnapshotStatus", true, false) as Label
	var money := panel.find_child("Treasury", true, false) as Label
	var holdings := panel.find_child("Holdings", true, false) as Label
	var armies := panel.find_child("Armies", true, false) as Label
	var clock := panel.find_child("Clock", true, false) as Label
	var button := panel.find_child("RefreshSnapshot", true, false) as Button
	assert_true(status.text.contains("Нет проверенного"), "missing slot must not show fake values")
	assert_eq(money.text, "Нет данных.")
	var db := Fixture.load_db(true)
	var roads := Fixture.map()
	var initial := Fixture.initial(roads, db, true, run, slot)
	if initial == null:
		fail("actual estate fixture did not prepare")
		return
	if not _save(initial):
		return
	var path := StoryCampaignCheckpoint.slot_path(run, slot)
	var original := FileAccess.get_file_as_string(path)
	_click(button)
	await frames(3)
	assert_true(status.text.contains("Проверенный снимок"))
	assert_true(money.text.contains("%d золота" % Fixture.INITIAL_GOLD))
	assert_true(money.text.contains("Текущий резерв: нет"))
	assert_true(holdings.text.contains("keep_stock: %d пороха" % Fixture.OCCUPIED_STOCK))
	assert_true(holdings.text.contains("Титул: qa_enemy"))
	assert_true(armies.text.contains("годных:"))
	assert_true(clock.text.contains("День 1"))
	assert_eq(FileAccess.get_file_as_string(path), original, "refresh must never rewrite the slot")
	var pending := Tx.advance(initial, Fixture.MARCH_MINUTES)
	if not _save(pending):
		return
	var request := pending.pending_request()
	var commissioned := Tx.stage_launch(pending, Fixture.prepared(db, request.mission_id), db)
	if not _save(commissioned):
		return
	var funded := FileAccess.get_file_as_string(path)
	_click(button)
	await frames(3)
	assert_true(money.text.contains("%d золота" % (Fixture.INITIAL_GOLD - Fixture.FIRST_GOLD)))
	assert_true(money.text.contains("Текущий резерв op_1"))
	assert_true(money.text.contains("Золото: %d (qa_player)" % Fixture.FIRST_GOLD))
	assert_true(clock.text.contains("Операция op_1"))
	assert_true(clock.text.contains("Подписанное боевое поколение: такт 0"))
	assert_eq(FileAccess.get_file_as_string(path), funded)
	_assert_layout(panel, dimensions)


func _save(snapshot: StoryStrategicSnapshot) -> bool:
	if snapshot == null:
		fail("a detached legitimate fixture must exist")
		return false
	var error := StoryCampaignCheckpoint.save_strategic_slot(
		snapshot.run_id, snapshot.slot_id, snapshot
	)
	assert_eq(error, OK, "save through the authoritative slot")
	return error == OK


func _click(button: Button) -> void:
	var point := button.get_global_rect().get_center()
	var move := InputEventMouseMotion.new()
	move.position = point
	move.global_position = point
	_viewport.push_input(move, true)
	for pressed: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.position = point
		click.global_position = point
		click.button_index = MOUSE_BUTTON_LEFT
		click.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		click.pressed = pressed
		_viewport.push_input(click, true)


func _assert_layout(panel: PanelContainer, dimensions: Vector2i) -> void:
	var cards := panel.find_child("SnapshotCards", true, false) as GridContainer
	var scroll := panel.find_child("SnapshotScroll", true, false) as ScrollContainer
	var button := panel.find_child("RefreshSnapshot", true, false) as Button
	assert_eq(cards.columns, 1 if dimensions.x < 920 else 2)
	assert_true(button.get_global_rect().position.x >= 0.0)
	assert_true(button.get_global_rect().end.x <= dimensions.x)
	assert_true(button.get_global_rect().end.y <= dimensions.y)
	assert_true(scroll.size.y > 0.0)
	assert_true(cards.size.x <= scroll.size.x)
	for id: String in ["Clock", "Treasury", "Holdings", "Armies", "Outcome"]:
		var label := panel.find_child(id, true, false) as Label
		assert_true(label != null and label.size.x > 0.0)
		assert_true(label.get_global_rect().end.x <= dimensions.x, id + " must not clip")
