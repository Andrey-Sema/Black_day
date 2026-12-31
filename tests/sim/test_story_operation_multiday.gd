extends TestCase

const RUN := "test_operation_multiday"
const SLOT := "three_days"
const Tx = preload("res://src/core/story_strategic_transactions.gd")
const OperationStore = preload("res://src/core/story_operation_checkpoint.gd")
const Store = preload("res://src/core/story_campaign_checkpoint.gd")


func after_each() -> void:
	for slot: String in [SLOT, "doomed"]:
		var path := ProjectSettings.globalize_path(Store.slot_path(RUN, slot))
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _chapter(doomed := false) -> StrategicChapter:
	var data: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StrategicChapter.PATH)
	)
	data["stocks"]["player_gold"]["gold"] = 1000
	data["permits"]["river_watch"]["amounts"] = {"gold": 100, "powder": 10}
	data["permits"]["river_watch"]["minutes"] = 4320
	var entry: Dictionary = data["entries"][0]
	entry["days"] = 3
	entry["calendar"] = [
		{
			"day": 1,
			"clock": 60,
			"vanguard": 0,
			"crowd": 100,
			"marches": [{"at": 55, "from": "east", "kind": "militia", "men": 4}]
		},
		{
			"day": 3,
			"clock": 60,
			"vanguard": 0,
			"crowd": 100,
			"marches": [{"at": 55, "from": "east", "kind": "militia", "men": 4}]
		}
	]
	if doomed:
		data["armies"][0]["party"] = ["archer"]
		(entry["calendar"][0] as Dictionary)["clock"] = 600
		(entry["calendar"][0] as Dictionary)["marches"] = [
			{"at": 5, "from": "east", "kind": "halberdier", "men": 200}
		]
	return StrategicChapter.parse(JSON.stringify(data), GameDB.load_default(SimWorld.TICK_RATE))


func _finish_day(battle: StoryOperationBattle) -> void:
	for i in 40:
		if battle.world().get_winner() != SimWorld.NO_WINNER:
			return
		battle.step(100)


# gdlint: disable=max-returns
func test_two_native_days_one_quiet_day_single_escrow() -> void:
	var chapter := _chapter()
	assert_empty(chapter.errors)
	if not chapter.valid():
		return
	var campaign := StrategicCampaign.begin(chapter, RUN, SLOT)
	assert_true(campaign != null)
	if campaign == null:
		return
	assert_true(campaign.march("river_post"))
	assert_eq(campaign.advance(600), 600)
	assert_true(campaign.fight(11), campaign.problem)
	if campaign.battle == null:
		return
	assert_eq(campaign.gold(), 900)
	campaign.battle.step(100)
	assert_true(campaign.suspend(), campaign.problem)
	campaign = StrategicCampaign.load_slot(chapter, RUN, SLOT)
	assert_true(campaign.fight(12), campaign.problem)
	if campaign.battle == null:
		return
	assert_eq(campaign.battle.world().tick, 100)
	assert_eq(campaign.battle.local_day(), 1)
	assert_false(campaign.battle.opening_preparations().is_empty())
	_finish_day(campaign.battle)
	assert_true(campaign.battle.has_next_day())
	assert_true(campaign.battle.take_result() == null, "intermediate verdict is not map settlement")
	var day_one_ticks := campaign.battle.world().tick
	assert_true(campaign.battle.advance_day(13), campaign.battle.problem)
	if campaign.battle.world() == null:
		return
	assert_eq(campaign.battle.local_day(), 3)
	assert_eq(campaign.battle.world().tick, 0)
	assert_true(campaign.suspend(), campaign.problem)
	if campaign.battle != null:
		return
	assert_eq(campaign.snapshot.active_tick, day_one_ticks)
	assert_eq(campaign.snapshot.turn.minute(), 600, "pin commits before calendar")
	assert_eq(
		OperationStore.binding_day(
			RUN, SLOT, campaign.snapshot.active_request, campaign.snapshot.active_binding()
		),
		3
	)
	assert_eq(campaign.gold(), 900)
	campaign = StrategicCampaign.load_slot(chapter, RUN, SLOT)
	assert_true(campaign.fight(14), campaign.problem)
	if campaign.battle == null:
		return
	assert_eq(campaign.battle.local_day(), 3)
	_reject_divergent_checkpoint(campaign)
	assert_eq(
		campaign.snapshot.turn.minute(), 600, "crash recovery sees previous clock and next day pin"
	)
	assert_eq(
		campaign.advance(2880), 2880, "clock catches up to the admitted day without re-paying"
	)
	assert_false(campaign.battle.opening_preparations().is_empty())
	assert_false(campaign.withdraw(), "not an untouched operation even at local tick zero")
	campaign.battle.step(100)
	assert_true(campaign.suspend(), campaign.problem)
	campaign = StrategicCampaign.load_slot(chapter, RUN, SLOT)
	assert_true(campaign.fight(15), campaign.problem)
	if campaign.battle == null:
		return
	assert_eq(campaign.battle.world().tick, 100)
	_finish_day(campaign.battle)
	var result := campaign.battle.take_result()
	assert_true(result != null, campaign.battle.problem)
	if result == null:
		return
	assert_true(result.strategic.multiday())
	assert_eq(result.ticks, day_one_ticks + 1200)
	var facts := result.strategic.write()
	var proofs: Array = (facts["calendar"] as Dictionary)["proofs"]
	assert_eq(proofs[1], [2, 0, ""])
	assert_true(DataConvert.to_int(result.strategic.funding_evidence()["gold_local_credits"]) > 0)
	assert_eq(result.strategic.funding_evidence()["gold_open"], 100)
	assert_eq(result.strategic.funding_evidence()["powder_open"], 10)
	assert_true(
		OperationStore.terminal_continues(
			RUN, SLOT, campaign.snapshot.active_request, campaign.snapshot.active_binding(), result
		)
	)
	(facts["calendar"] as Dictionary)["prefix"] = "f".repeat(64)
	var divergent := _issue_with(result, StoryOperationReturn.read(facts))
	assert_true(divergent != null)
	assert_false(
		OperationStore.terminal_continues(
			RUN,
			SLOT,
			campaign.snapshot.active_request,
			campaign.snapshot.active_binding(),
			divergent
		)
	)
	assert_eq(campaign.advance(1440), 1440)
	var next := Tx.settle(campaign.snapshot, result)
	assert_true(next != null)
	if next == null:
		return
	var bad := Tx.settle(campaign.snapshot, divergent)
	assert_true(bad != null, "fixture is shape-valid but does not preserve the pin")
	if bad != null:
		assert_true(Store.save_strategic_slot(RUN, SLOT, bad) != OK)
	assert_eq(Store.save_strategic_slot(RUN, SLOT, next), OK)
	assert_eq(next.turn.minute(), 4920)
	assert_true(Tx.settle(next, result) == null, "receipt cannot settle twice")


func _issue_with(result: StoryOperationResult, facts: StoryOperationReturn) -> StoryOperationResult:
	return StoryOperationResult._issue(
		RUN,
		SLOT,
		result.request,
		result.winner,
		result.ending,
		result.ticks,
		result.proof,
		null,
		{
			"generation": result.origin_generation,
			"fingerprint": result.origin_fingerprint,
			"strategic": facts
		}
	)


func _reject_divergent_checkpoint(campaign: StrategicCampaign) -> void:
	var pin := campaign.snapshot.active_binding()
	var request := campaign.snapshot.active_request
	var replay := Replay.from_dict(
		campaign.battle.presentation_replay().to_dict().duplicate(true), true
	)
	var raw: Dictionary = replay.setup[StoryOperationDayChain.KEY]
	var rows: Array = raw["days"]
	var row: Dictionary = rows[0]
	var old_proof: String = row["proof"]
	row["proof"] = old_proof.get_slice(":", 0) + ":" + "c".repeat(64)
	assert_true(StoryOperationDayChain.read(raw) != null)
	var divergent := OperationStore.stage(
		RUN,
		SLOT,
		request,
		campaign.battle.world(),
		replay,
		CampaignCodec.encode(campaign.battle.presentation_state()),
		{"generation": pin["generation"], "fingerprint": pin["fingerprint"]}
	)
	assert_false(divergent.is_empty())
	assert_false(OperationStore.continues(RUN, SLOT, request, pin, divergent))
	var next := Tx.checkpoint(campaign.snapshot, divergent)
	if next != null:
		assert_true(Store.save_strategic_slot(RUN, SLOT, next) != OK)
	assert_eq(OperationStore.prune(RUN, SLOT, request, str(pin["generation"])), OK)


func test_early_native_defeat_never_turns_into_three_day_result() -> void:
	var chapter := _chapter(true)
	assert_empty(chapter.errors)
	var campaign := StrategicCampaign.begin(chapter, RUN, "doomed")
	assert_true(campaign != null)
	if campaign == null:
		return
	assert_true(campaign.march("river_post"))
	assert_eq(campaign.advance(600), 600)
	assert_true(campaign.fight(21), campaign.problem)
	var battle := campaign.battle
	if battle == null:
		return
	for i: int in 140:
		if battle.world().get_winner() != SimWorld.NO_WINNER:
			break
		battle.step(100)
	assert_eq(battle.world().get_winner(), 1)
	assert_false(battle.has_next_day())
	assert_false(battle.advance_day(22))
	assert_true(battle.take_result() == null)
	assert_eq(campaign.snapshot.turn.minute(), 600)
	assert_eq(campaign.gold(), 900)
	assert_true(battle.abandon_to_committed())
	campaign.battle = null
	assert_true(campaign.fight(23), campaign.problem)
	assert_eq(campaign.battle.local_day(), 1)
	assert_eq(campaign.battle.world().tick, 0)
	assert_true(campaign.battle.abandon_to_committed())
	campaign.battle = null
	assert_eq(OperationStore.prune(RUN, "doomed", campaign.snapshot.active_request, ""), OK)
