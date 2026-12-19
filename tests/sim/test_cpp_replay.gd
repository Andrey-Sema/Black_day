extends TestCase

const ReplayCheck = preload("res://tools/cpp_replay_check.gd")


func test_official_assault_bot_has_matching_bounded_checkpoints() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	assert_true(db.is_valid())
	var check := ReplayCheck.Checker.new(db)
	var result := check.scene("ridge_pass", false, 1, 500)
	assert_false(result.failed, result.message)
	assert_eq(result.verdict, ReplayCheck.Result.Verdict.INCOMPLETE)
	assert_false(result.complete, "A bounded run must not claim the whole scene passed")
	assert_true(result.bot_commands > 0, "The authored assault bot must issue ordinary orders")
	assert_eq(result.tick, 500)
	assert_eq(result.checksums, 6)
	assert_eq(result.validations, 4)

	NativeBridge.enabled = false
	var refused := check.scene("ridge_pass", false, 1, 1)
	NativeBridge.enabled = true
	assert_eq(refused.verdict, ReplayCheck.Result.Verdict.REFUSED)
	assert_false(refused.failed, refused.message)
	assert_eq(refused.tick, 0)


func test_different_campaign_advance_reports_scene_day_and_tick() -> void:
	var economy := RulesCatalog.Economy.new()
	var states: Array[CampaignState] = [CampaignState.new(economy), CampaignState.new(economy)]
	states[1].phase = CampaignState.Phase.DEFEAT
	var check := ReplayCheck.Checker.new(null)
	var result := ReplayCheck.Result.new()
	result.tick = 200
	assert_false(check._advance(states, result, "ridge_pass", 1))
	assert_true(result.failed)
	assert_eq(result.verdict, ReplayCheck.Result.Verdict.DIVERGED)
	assert_eq(result.message, "ridge_pass day 1 tick 200: campaigns differ after advance")


func test_snapshot_difference_ignores_generation_and_reports_first_word() -> void:
	var first := PackedInt64Array([22, 101, 200, 481, -1])
	var second := PackedInt64Array([22, 102, 200, 481, -1])
	assert_eq(ReplayCheck.Checker.first_snapshot_difference(first, second), "")
	second[3] = 482
	second[4] = 1
	assert_eq(
		ReplayCheck.Checker.first_snapshot_difference(first, second),
		"snapshot[3]: first=481 second=482"
	)
	second[3] = 481
	second[4] = -1
	second.append(0)
	assert_eq(
		ReplayCheck.Checker.first_snapshot_difference(first, second),
		"snapshot[5]: missing in first (first length=5, second length=6)"
	)


func test_authored_order_fixture_continues_on_a_fresh_native_owner() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	assert_true(db.is_valid())
	var check := ReplayCheck.Checker.new(db)
	var result := check.command_fixture(true)
	assert_false(result.failed, result.message)
	assert_true(result.complete, result.message)
	assert_eq(result.tick, 104)
	assert_eq(result.fixture_commands, 2)
	assert_eq(result.fixture_accepted_at, PackedInt32Array([98, 101]))
	assert_eq(result.fixture_committed_at, PackedInt32Array([99, 102]))
	assert_eq(result.fixture_checkpoint_commands, 1)
	assert_eq(result.fixture_handoff_tick, 100)
	assert_eq(result.first_differing_tick, -1)
	assert_eq(result.checksums, 106)
	assert_eq(result.validations, 6)
