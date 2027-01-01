# gdlint: disable=max-returns
extends "res://tools/qa/story_expansion/demo_contract.gd"
## Same synthetic event/route/operation inputs and four independent process proof,
## but the only durable map is the current funded strategic transaction path.

const Tx = preload("res://src/core/story_strategic_transactions.gd")
const Store = preload("res://src/core/story_campaign_checkpoint.gd")
const TREASURY := "qa_player_gold"
const STOCK := "qa_ford_stock"
const OPEN_GOLD := 1000
const RESERVE := 100
const WINDOW_MINUTES := 60  # Positive fixture window, independent of the 1200 native ticks.


func _launch_operation(suspend: bool) -> bool:
	var pending := _funded_request()
	if pending == null:
		return false
	var prepared := StoryProfile.new().prepare(db, MISSION)
	var active := Tx.stage_launch(pending, prepared, db)
	if not _save_checkpoint(active):
		return false
	var operation := _open_operation(active.active_request, active.active_binding())
	if operation == null or not _issue_movement(operation):
		return false
	if suspend:
		return _stage_report_checkpoint(active, operation)
	var receipt := _play_to_result(
		operation, active.active_request, active.active_generation, active.active_digest
	)
	return receipt != null and _settle_and_finish_week(active, receipt)


func _funded_request() -> StoryStrategicSnapshot:
	var turn := StrategicTurn.start(roads, fixture["armies"] as Dictionary)
	if turn == null:
		return null
	var unchanged := turn.write()
	if not _require(
		(
			_preview_matches(Orders.preview_week(turn, fixture))
			and turn.write() == unchanged
			and Orders.plan_week(turn, fixture)
		),
		"same authored preview, routes and NPC order; preview is read-only"
	):
		return null
	var bare := StoryStrategicSnapshot.capture(PROFILE, StoryCampaignState.new(), turn, SLOT)
	var opening := Tx.open(bare, _estate())
	if not _save_checkpoint(opening):
		return null
	# The same dawn event is taken on day 4, before the pending request locks the
	# map. The only persisted transitions use the funded transaction owner.
	var report_day := (4 - 1) * StrategicTurn.DAY_MINUTES
	var at_dawn := Tx.advance(opening, report_day)
	if not _save_checkpoint(at_dawn):
		return null
	var reported := _read_report(at_dawn.turn.day())
	var with_report := Tx.apply_story(at_dawn, reported)
	if not _save_checkpoint(with_report):
		return null
	var pending := Tx.advance(with_report, START_BATTLE_AT - report_day)
	if not _save_checkpoint(pending):
		return null
	if not _require(
		(
			pending.pending_request() != null
			and pending.turn.minute() == START_BATTLE_AT
			and pending.turn.day() == 4
			and pending.turn.position(GUARDS) == {"node": "qa_ford"}
			and (
				pending.turn.position(SCOUTS)
				== {
					"from": "qa_hamlet",
					"to": "qa_refuge",
					"elapsed": START_BATTLE_AT,
					"duration": 6000
				}
			)
			and Tx.advance(pending, 100) == null
			and _verified_report(pending.story)
			and pending.estate.treasury.balance(TREASURY) == OPEN_GOLD
			and pending.estate.treasury.active_count() == 0
		),
		"same stop at 5040/day4, NPC elapsed, actor isolation, uncharged request and calendar lock"
	):
		return null
	return pending


func _estate() -> Dictionary:
	var prepared := StoryProfile.new().prepare(db, MISSION)
	var roster := StrategicArmyRoster.capture(GUARDS, prepared, 1)
	var catalog := StrategicHoldingCatalog.read(
		roads,
		{
			"version": 1,
			"actors": {"qa_player": TREASURY},
			"sites":
			[
				{
					"id": "qa_ford_site",
					"node": "qa_ford",
					"title": "qa_player",
					"controller": "qa_player",
					"stock": STOCK,
					"yields": []
				}
			],
			"policies": []
		}
	)
	if roster == null or catalog == null:
		return {}
	var holdings := StrategicHoldings.start(catalog)
	var ledger := StrategicTreasury.start(
		{TREASURY: {"gold": OPEN_GOLD}, STOCK: {}},
		catalog.income_rules(),
		1,
		StrategicChapter.BATTLE_CREDITS
	)
	if holdings == null or ledger == null:
		return {}
	return {
		"version": StoryStrategicEstate.VERSION,
		"catalog": catalog.write(),
		"holdings": holdings.write(),
		"treasury": ledger.write(),
		"rosters": {GUARDS: roster.write()},
		"permits":
		{
			MISSION:
			{
				"army": GUARDS,
				"node": "qa_ford",
				"site": "qa_ford_site",
				"funder": "qa_player",
				"amounts": {"gold": RESERVE, "powder": 0},
				"minutes": WINDOW_MINUTES,
				"control": {},
				"following": []
			}
		},
		"recovery_days": 3,
		"chain_stop": {}
	}


func _stage_report_checkpoint(
	active: StoryStrategicSnapshot, operation: StoryOperationBattle
) -> bool:
	operation.step(SAVED_TICK)
	var world := operation.world()
	if not _require(
		world != null and world.cpp_ticks == SAVED_TICK and not Proof.claim(world).is_empty(),
		"the written siege reached its exact native checkpoint"
	):
		return false
	var proof := Proof.claim(world)
	var saved := Tx.checkpoint(active, operation.suspend())
	if not _save_checkpoint(saved):
		return false
	if not _require(
		(
			saved.turn.minute() == START_BATTLE_AT
			and saved.active_tick == SAVED_TICK
			and saved.estate.treasury.balance(TREASURY) == OPEN_GOLD - RESERVE
			and saved.estate.treasury.active_count() == 1
		),
		"native ticks did not reinterpret map minutes; reserve remains in escrow"
	):
		return false
	print(
		(
			"STORY_EXPANSION_PREPARED day=%d minute=%d native_tick=%d"
			% [saved.turn.day(), saved.turn.minute(), saved.active_tick]
		)
	)
	print("STORY_EXPANSION_CHECKPOINT_PROOF " + proof)
	return true


func _resume_operation() -> bool:
	var saved := Store.load_strategic_slot(PROFILE, SLOT, roads)
	if not _require(
		(
			saved != null
			and saved.estate != null
			and saved.active_request != null
			and saved.estate.treasury.active_count() == 1
		),
		"funded active checkpoint reopens"
	):
		return false
	if (
		not _verified_report(saved.story)
		or Store.recover_strategic_slot(PROFILE, SLOT, roads) != OK
	):
		return false
	var operation := _open_operation(saved.active_request, saved.active_binding())
	if not _require(
		(
			operation != null
			and saved.active_tick == SAVED_TICK
			and operation.world().cpp_ticks == SAVED_TICK
			and Proof.claim(operation.world()) == saved.active_proof
			and saved.turn.minute() == START_BATTLE_AT
		),
		"fresh process restores the same signed native tick, day and private report"
	):
		return false
	print("STORY_EXPANSION_CHECKPOINT_PROOF " + Proof.claim(operation.world()))
	var receipt := _play_to_result(
		operation, saved.active_request, saved.active_generation, saved.active_digest
	)
	return receipt != null and _settle_and_finish_week(saved, receipt)


func _settle_and_finish_week(active: StoryStrategicSnapshot, receipt: StoryOperationResult) -> bool:
	# Funded policy uses an explicit positive operation window. It stays within
	# day 4 so the original before/after narrative triggers are identical.
	if not _require(
		(
			active.turn.minute() == START_BATTLE_AT
			and active.turn.day() == receipt.request.day
			and not receipt.funding_evidence().is_empty()
			and Tx.settle(active, receipt) == null
		),
		"must finish the strategic window independently of native ticks"
	):
		return false
	var done := Tx.finish_success(active, receipt)
	if not _save_checkpoint(done):
		return false
	var funding := receipt.funding_evidence()
	if not _require(
		(
			done.turn.minute() == START_BATTLE_AT + WINDOW_MINUTES
			and done.turn.day() == receipt.request.day
			and done.receipt.write() == receipt.write()
			and done.estate.treasury.active_count() == 0
			and (
				done.estate.treasury.balance(TREASURY)
				== (OPEN_GOLD - RESERVE + DataConvert.to_int(funding["gold_return"]))
			)
			and Tx.settle(done, receipt) == null
		),
		"exact receipt and treasury once, no native-to-calendar conversion"
	):
		return false
	var narrative := _follow_up(StoryCampaignState.read(done.story.to_dict()), done.turn.day())
	var choices := Tx.apply_story(done, narrative)
	if not _save_checkpoint(choices):
		return false
	var final := Tx.advance(choices, END_WEEK_AT - choices.turn.minute())
	if not _save_checkpoint(final):
		return false
	if not _require(
		(
			final.turn.minute() == END_WEEK_AT
			and final.turn.pending_operation().is_empty()
			and final.turn.position(GUARDS) == {"node": "qa_ford"}
			and final.turn.position(SCOUTS) == {"node": "qa_camp"}
			and _npc_order_once(final.turn)
			and _verified_report(final.story)
		),
		"same week target, both armies arrive, NPC accepted exactly once and actor isolation survives"
	):
		return false
	var ledger := _comparison_ledger(final, receipt)
	if ledger.is_empty():
		return false
	var result := {
		"minute": final.turn.minute(),
		"guards": final.turn.position(GUARDS),
		"scouts": final.turn.position(SCOUTS),
		"narrative": final.story.to_dict(),
		"orders": final.turn.order_receipts(),
		"receipt": _comparison_receipt(receipt),
		"funding": funding,
		"treasury": ledger,
		"roster": final.estate.rosters[GUARDS].write(),
	}
	print("STORY_EXPANSION_RESULT " + JSON.stringify(result))
	return true


## Independent continuous/restart scopes have different immutable origin generations,
## so their signed receipt signatures must differ. Verify the stored signature against
## each actual receipt before normalizing *only* this provenance field in comparison.
## Every dawn, reserve, proof, finance entry, account and balance still compares.
func _comparison_ledger(
	snapshot: StoryStrategicSnapshot, receipt: StoryOperationResult
) -> Dictionary:
	var ledger := snapshot.estate.treasury.write().duplicate(true)
	var settlements := 0
	for segment: Array in ledger["segments"]:
		for row: Array in segment:
			if row[0] != "s":
				continue
			if not _require(
				(
					str(row[1]) == receipt.request.operation_id
					and str(row[2]) == receipt.proof
					and str(row[3]) == str(receipt.write()["signature"])
				),
				"ledger records the exact verified receipt and its origin signature"
			):
				return {}
			settlements += 1
			row[3] = "verified_scope_receipt"
	return ledger if _require(settlements == 1, "one exact settlement") else {}


func _audit_final_slot() -> bool:
	if not super._audit_final_slot():
		return false
	var saved := Store.load_strategic_slot(PROFILE, SLOT, roads)
	var raw := FileAccess.get_file_as_bytes(Store.slot_path(PROFILE, SLOT))
	if not _require(
		(
			saved != null
			and saved.estate != null
			and saved.estate.treasury.active_count() == 0
			and not saved.receipt.funding_evidence().is_empty()
			and not _comparison_ledger(saved, saved.receipt).is_empty()
			and Tx.settle(saved, saved.receipt) == null
			and FileAccess.get_file_as_bytes(Store.slot_path(PROFILE, SLOT)) == raw
		),
		"terminal funded state remains read-only, cannot credit receipt twice"
	):
		return false
	print("FUNDED_STORY_EXPANSION_AUDIT: exact signed funding survives independent restart")
	return true
