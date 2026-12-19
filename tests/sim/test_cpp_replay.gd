extends TestCase

const ReplayCheck = preload("res://tools/cpp_replay_check.gd")


func test_one_native_scene_has_matching_checkpoints() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	assert_true(db.is_valid())
	var check := ReplayCheck.Checker.new(db)
	var result := check.scene("ridge_pass", false, 1, 500)
	assert_false(result.failed, result.message)
	assert_false(result.complete, "A bounded run must not claim the whole scene passed")
	assert_eq(result.tick, 500)
	assert_eq(result.checksums, 6)
	assert_eq(result.validations, 4)


func test_different_campaign_advance_reports_scene_day_and_tick() -> void:
	var economy := RulesCatalog.Economy.new()
	var states: Array[CampaignState] = [CampaignState.new(economy), CampaignState.new(economy)]
	states[1].phase = CampaignState.Phase.DEFEAT
	var check := ReplayCheck.Checker.new(null)
	var result := ReplayCheck.Result.new()
	result.tick = 200
	assert_false(check._advance(states, result, "ridge_pass", 1))
	assert_true(result.failed)
	assert_eq(result.message, "ridge_pass day 1 tick 200: campaigns differ after advance")
