extends RefCounted
## Additional assertions on the actual native UI fixture, not a second fabricated battle.


static func victory(
	test: TestCase, campaign: StrategicCampaign, outcome: StrategicBattleOutcome
) -> void:
	var fit := 0
	var recovering := 0
	var lost := 0
	for row: Array in campaign.snapshot.receipt.strategic.originals().values():
		fit += DataConvert.to_int(row[3])
		recovering += DataConvert.to_int(row[4]) + DataConvert.to_int(row[5])
		lost += DataConvert.to_int(row[6])
	test.assert_true(
		outcome._summary.text.contains(
			(
				TranslationServer.translate(
					"Deployed people returned: %d · recovering: %d · lost: %d"
				)
				% [fit + recovering, recovering, lost]
			)
		)
	)
	var historical := StrategicBattleOutcome.last_settled(campaign)
	test.assert_eq(historical["mission"], campaign.snapshot.receipt.request.mission_id)
	test.assert_eq(
		historical["people"], {"returned": fit + recovering, "recovering": recovering, "lost": lost}
	)


static func retreat(
	test: TestCase, campaign: StrategicCampaign, outcome: StrategicBattleOutcome, next: Dictionary
) -> void:
	var recovering := 0
	for row: Dictionary in next["squads"] as Array:
		recovering += DataConvert.to_int(row["wounded_return"])
	test.assert_true(
		outcome._summary.text.contains(
			(
				TranslationServer.translate(
					"Deployed people returned: %d · recovering: %d · lost: %d"
				)
				% [next["people_return"], recovering, next["people_lost"]]
			)
		)
	)
	var settled := StoryOperationRetreat.adjusted_originals(campaign.snapshot.receipt)
	for id: Variant in settled:
		var row: Array = settled[id]
		test.assert_true(
			outcome._detail.text.contains(
				(
					TranslationServer.translate("%s #%d: %d fit, %d wounded, %d escaped, %d lost")
					% [UiText.unit(StringName(str(row[1]))), id, row[3], row[4], row[5], row[6]]
				)
			),
			"per-squad receipt reflects confirmed retreat losses, not the pre-penalty facts"
		)
	var reloaded := StrategicCampaign.load_slot(
		campaign.chapter, campaign.snapshot.run_id, campaign.snapshot.slot_id
	)
	test.assert_true(reloaded != null)
	if reloaded != null:
		var historical := StrategicBattleOutcome.last_settled(reloaded)
		test.assert_eq(historical["finance"], next)
		test.assert_eq(
			historical["people"],
			{
				"returned": next["people_return"],
				"recovering": recovering,
				"lost": next["people_lost"]
			}
		)
		var before := reloaded.snapshot.write()
		var journal := preload("res://src/ui/strategic_story_journal.gd").new()
		test.tree.root.add_child(journal)
		journal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		test.assert_true(journal.show_record(reloaded))
		var lines := PackedStringArray()
		for child: Node in journal._list.get_children():
			if child is Label:
				lines.append((child as Label).text)
		test.assert_true(TranslationServer.translate("Last verified battle (historical)") in lines)
		test.assert_true(
			(
				(
					TranslationServer.translate(
						"Deployed people returned: %d · recovering: %d · lost: %d"
					)
					% [next["people_return"], recovering, next["people_lost"]]
				)
				in lines
			)
		)
		test.assert_eq(reloaded.snapshot.write(), before, "history is read-only")
		journal.free()
