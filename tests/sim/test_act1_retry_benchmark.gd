extends TestCase

const Play = preload("res://tools/act1_play.gd")
const Retry = preload("res://tools/act1_retry_benchmark.gd")
var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func test_default_player_never_enables_test_grant() -> void:
	var player := Play.new(_db)
	assert_false(player.test_retry_gold)
	assert_false(player.test_daily_gold)
	assert_false(player.report_bot_prep)


func test_one_grant_per_loss_restores_signed_original_without_compounding() -> void:
	var story := StoryProfile.new()
	var morning := story.prepare(_db, "raven_keep")
	assert_true(morning != null)
	if morning == null:
		return
	var encoded := CampaignCodec.encode(morning)
	var one: CampaignState = Retry.after_losses(encoded, _db, 1)
	var two: CampaignState = Retry.after_losses(encoded, _db, 2)
	var repeat: CampaignState = Retry.after_losses(encoded, _db, 1)
	assert_true(one != null and two != null and repeat != null)
	if one == null or two == null or repeat == null:
		return
	assert_eq(one.gold, morning.gold + 500)
	assert_eq(two.gold, morning.gold + 1000)
	assert_eq(repeat.gold, one.gold)
	assert_eq(CampaignCodec.encode(repeat), CampaignCodec.encode(one))
	assert_eq(CampaignCodec.encode(morning), encoded)
	assert_false(one.verified)
	assert_false(two.verified)
	assert_empty(one.audit())
	assert_empty(two.audit())
	assert_true(CampaignCodec.decode(CampaignCodec.encode(two), _db) != null)
	assert_eq(str(one.ledger.entries.back()["reason"]), "bot_assist")
	assert_eq(DataConvert.to_int(one.ledger.entries.back()["amount"]), 500)


func test_invalid_retry_count_and_non_morning_rejected() -> void:
	var state := StoryProfile.new().prepare(_db, "raven_keep")
	assert_true(state != null)
	if state == null:
		return
	var encoded := CampaignCodec.encode(state)
	assert_true(Retry.after_losses(encoded, _db, 0) == null)
	assert_true(Retry.after_losses(encoded, _db, Retry.LIMIT + 1) == null)
	assert_true(Retry.after_losses("bad", _db, 1) == null)
	state.phase = CampaignState.Phase.NIGHT
	assert_true(Retry.after_losses(CampaignCodec.encode(state), _db, 1) == null)


func test_treasury_cap_does_not_mint_extra_credit() -> void:
	var state := StoryProfile.new().prepare(_db, "raven_keep")
	assert_true(state != null)
	if state == null:
		return
	state.earn("assault", state.gold_limit() - state.gold - 200)
	var retry: CampaignState = Retry.after_losses(CampaignCodec.encode(state), _db, 2)
	assert_true(retry != null)
	if retry == null:
		return
	assert_eq(retry.gold, state.gold_limit())
	assert_eq(DataConvert.to_int(retry.ledger.entries[-2]["amount"]), 200)
	assert_eq(DataConvert.to_int(retry.ledger.entries[-1]["amount"]), 0)
	assert_empty(retry.audit())


func test_retry_granted_state_still_starts_real_cpp_owner() -> void:
	var state := StoryProfile.new().prepare(_db, "raven_keep")
	assert_true(state != null)
	if state == null:
		return
	var retry: CampaignState = Retry.after_losses(CampaignCodec.encode(state), _db, 1)
	assert_true(retry != null)
	if retry == null:
		return
	StoryBot.prepare(_db, retry)
	assert_true(CampaignBattle.begin(retry, false))
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(retry, _db))
	var runner := SimRunner.new(world, false)
	assert_true(runner.begin_defense(retry, 99961))
	if runner.live == null:
		return
	runner.start(1)
	runner.collect()
	assert_eq(world.cpp_ticks, 1)
	assert_eq(runner.live.stopped, "")
	assert_empty(world.validate())


class DayStub:
	extends RefCounted
	var calls: int = 0
	var losses_before_win: int = 1

	func play(state: CampaignState, _scene: RefCounted) -> String:
		calls += 1
		if calls <= losses_before_win:
			return ": " + Retry.LOST
		state.day += 1
		return ""


func test_two_losses_credit_exactly_twice_and_accept_settled_retry() -> void:
	var story := StoryProfile.new()
	var morning := story.prepare(_db, "raven_keep")
	assert_true(morning != null)
	if morning == null:
		return
	var encoded := CampaignCodec.encode(morning)
	var scene := Play.Scene.new()
	var stub := DayStub.new()
	var result := Retry.run(
		_db, Callable(stub, "play"), story, scene, encoded, ": " + Retry.LOST, 0
	)
	assert_eq(result, "")
	assert_eq(stub.calls, 2)
	assert_eq(story.battle.gold, morning.gold + 1000)
	assert_eq(scene.retries.size(), 1)
	assert_true(scene.retries[0].begins_with("d1 "))
	assert_eq(story.battle.day, 2)
	assert_empty(story.battle.audit())
	assert_false(story.battle.verified)


func test_nonloss_does_not_award_or_replay() -> void:
	var story := StoryProfile.new()
	var morning := story.prepare(_db, "raven_keep")
	assert_true(morning != null)
	if morning == null:
		return
	var encoded := CampaignCodec.encode(morning)
	var scene := Play.Scene.new()
	var stub := DayStub.new()
	var result := Retry.run(
		_db, Callable(stub, "play"), story, scene, encoded, ": refused at tick 0", 0
	)
	assert_eq(result, ": refused at tick 0")
	assert_eq(stub.calls, 0)
	assert_eq(CampaignCodec.encode(story.battle), encoded)
