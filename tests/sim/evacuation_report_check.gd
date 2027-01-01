extends RefCounted
## Called by the genuine native cargo fixture only after signed settlement and reopen.
## No fabricated manifest and no additional battles. All controls remain read-only.

const Report = preload("res://src/ui/strategic_evacuation_report.gd")
const LOOK = preload("res://src/ui/strategic_map_look.gd")


static func check(
	test: TestCase, campaign: StrategicCampaign, gold: int, powder: int, extent: Vector2i
) -> void:
	var before_locale := TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	var viewport := SubViewport.new()
	viewport.size = extent
	viewport.disable_3d = true
	test.tree.root.add_child(viewport)
	var screen := StrategicMapScreen.new()
	viewport.add_child(screen)
	screen.size = Vector2(extent)
	screen.open(campaign)
	screen.set_process(false)
	var safe := Rect2(Vector2(18, 14), Vector2(extent) - Vector2(36, 28))
	screen.layout_safe(safe)
	await test.frames(5)
	var panel: Report = screen._evacuation_report
	var path := StoryCampaignCheckpoint.slot_path(
		campaign.snapshot.run_id, campaign.snapshot.slot_id
	)
	var durable := FileAccess.get_file_as_bytes(path)
	var manifest := campaign.snapshot.evacuation
	var expected := _expected(manifest, gold, powder)
	test.assert_true(panel.visible and panel.toggle.visible)
	test.assert_false(panel.summary.visible, "historical report starts closed")
	test.assert_eq(panel.summary.text, expected)
	(
		test
		. assert_true(
			panel.toggle.size.y * LOOK.projected_scale(panel.toggle) >= 42.0,
			"report toggle has a usable touch target",
		)
	)
	screen.select_place("river_post")
	await test.frames(2)
	test.assert_false(screen._confirm.disabled, "report cannot impede the normal route CTA")
	var compact := extent.x < 920
	test.assert_eq(screen._dock.visible, compact)
	if compact:
		test.assert_true(
			safe.encloses(screen._confirm.get_global_rect()), "route CTA stays in dock"
		)
	panel.toggle.grab_focus()
	screen._scroll.ensure_control_visible(panel.toggle)
	await test.frames(4)
	test.assert_true(safe.encloses(panel.toggle.get_global_rect()), "toggle scrolls into safe view")
	_click(viewport, panel.toggle)
	await test.frames(4)
	test.assert_true(panel.summary.visible, "a real GUI click opens the report")
	test.assert_eq(panel.summary.text, expected)
	test.assert_true(panel.summary.get_global_rect().end.x <= safe.end.x, "report does not clip")
	if compact:
		test.assert_true(
			safe.encloses(screen._confirm.get_global_rect()), "CTA survives open report"
		)
	test.assert_eq(FileAccess.get_file_as_bytes(path), durable, "showing report never writes")
	# A real treasury dawn changes today's purse. The report keeps the signed original.
	var old_gold := campaign.gold()
	var income := StrategicMapPreview.nearest_income(campaign)
	var until_dawn := (
		StrategicTurn.DAY_MINUTES - campaign.snapshot.turn.minute() % StrategicTurn.DAY_MINUTES
	)
	test.assert_true(campaign.advance(until_dawn) == until_dawn)
	test.assert_true(income > 0, "fixture owns an actual source of income")
	test.assert_eq(campaign.gold(), old_gold + income)
	screen.refresh_from_campaign()
	await test.frames(3)
	test.assert_true(panel.summary.visible, "refresh does not collapse a player's open report")
	test.assert_eq(panel.summary.text, expected, "new treasury money does not amend the report")
	var after_dawn := FileAccess.get_file_as_bytes(path)
	var reopened := StrategicCampaign.load_slot(
		campaign.chapter, campaign.snapshot.run_id, campaign.snapshot.slot_id
	)
	test.assert_true(reopened != null)
	if reopened != null:
		screen.open(reopened)
		await test.frames(3)
		test.assert_false(panel.summary.visible, "a reopened screen is compact")
		test.assert_eq(panel.summary.text, expected, "reopened signed report is identical")
		test.assert_eq(
			FileAccess.get_file_as_bytes(path), after_dawn, "view did not rewrite the slot"
		)
	viewport.free()
	TranslationServer.set_locale(before_locale)


static func _expected(manifest: StoryOperationEvacuated, gold: int, powder: int) -> String:
	return (
		"\n"
		. join(
			PackedStringArray(
				[
					(
						"Evacuation on day 8: %d people, including %d civilians"
						% [manifest.people, manifest.civilians]
					),
					"Gold · loaded 745 / delivered %d" % gold,
					"Powder · loaded 11 / delivered %d" % powder,
					"Original evacuation report, not today's stocks.",
				]
			)
		)
	)


static func _click(viewport: SubViewport, button: Button) -> void:
	var point := button.get_global_rect().get_center()
	var move := InputEventMouseMotion.new()
	move.position = point
	move.global_position = point
	viewport.push_input(move, true)
	for pressed: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.position = point
		click.global_position = point
		click.button_index = MOUSE_BUTTON_LEFT
		click.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		click.pressed = pressed
		viewport.push_input(click, true)
