extends TestCase
## Optional raid lifecycle flag; malformed authenticated metadata must not change phases.
const NIGHT := "res://tests/sim/fixtures/salt_road_d2_night.json"
const PHASE := CampaignState.Phase


func _legacy(db: GameDB) -> CampaignState:
	var source := FileAccess.get_file_as_string(NIGHT)
	var envelope: Dictionary = DataConvert.parse_json(source)
	assert_false((envelope["state"] as Dictionary).has("raided"), "historical fixture")
	var state := CampaignCodec.decode(source, db, false, true)
	assert_true(state != null and state.verified, CampaignCodec.trouble)
	return state


func _edited(text: String, value: Variant, resign := true, absent := false) -> String:
	var envelope: Dictionary = DataConvert.parse_json(text)
	var data: Dictionary = envelope["state"]
	if absent:
		data.erase("raided")
	else:
		data["raided"] = value
	if resign:
		envelope["signature"] = Seal.signature_of(JSON.stringify(data))
	return JSON.stringify(envelope)


func test_legacy_pre_raid_night_and_active_raid_are_distinct() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _legacy(db)
	if state == null:
		return
	assert_eq(state.phase, PHASE.NIGHT)
	assert_false(state.raided)
	assert_true(CampaignBattle.raid_due(state))
	var night := CampaignCodec.encode(state)
	var explicit_false := CampaignCodec.decode(_edited(night, false), db, false, true)
	assert_true(explicit_false != null and not explicit_false.raided)
	assert_true(CampaignBattle.begin(state, true))
	assert_true(state.raided)
	var saved := CampaignCodec.encode(state)
	var envelope: Dictionary = DataConvert.parse_json(saved)
	assert_eq((envelope["state"] as Dictionary).get("raided"), true)
	var active := CampaignCodec.decode(saved, db, true, true)
	assert_true(active != null and active.verified and active.raided)
	# Old active raid saves lack the flag but the authenticated phase identifies it.
	var legacy_active := CampaignCodec.decode(_edited(saved, null, true, true), db, true, true)
	assert_true(legacy_active != null and legacy_active.verified and legacy_active.raided)
	if legacy_active != null:
		assert_eq(CampaignCodec.encode(legacy_active), saved)
	for bad: Variant in [false, 0, 1, "true", [], {}, null]:
		assert_eq(CampaignCodec.decode(_edited(saved, bad), db, true, true), null, str(bad))
	assert_eq(CampaignCodec.decode(_edited(saved, false, false), db, true, true), null)


func test_new_morning_assault_and_legitimate_skipped_night_flags() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _legacy(db)
	if state == null:
		return
	# The game's explicit trial skip marks the night without a paid raid receipt.
	CampaignLedger.mark_trial(state)
	assert_false(TrialPowers._skip(state).is_empty())
	assert_true(state.raided)
	var skipped := CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	assert_true(skipped != null and skipped.raided and not CampaignBattle.raid_due(skipped))
	if skipped == null:
		return
	assert_true(skipped.advance())
	assert_eq(skipped.phase, PHASE.MORNING)
	assert_false(skipped.raided)
	var morning := CampaignCodec.encode(skipped)
	assert_eq(CampaignCodec.decode(_edited(morning, true), db, false, true), null)
	assert_true(CampaignBattle.begin(skipped, false))
	assert_false(skipped.raided)
	var assault := CampaignCodec.encode(skipped)
	assert_eq(CampaignCodec.decode(_edited(assault, true), db, true, true), null)
