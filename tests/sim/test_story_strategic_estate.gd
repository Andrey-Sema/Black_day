extends TestCase

const Fixture = preload("res://tools/qa/strategic_campaign/fixture.gd")
const Tx = preload("res://src/core/story_strategic_transactions.gd")
const Store = preload("res://src/core/story_campaign_checkpoint.gd")
const IDLE_SLOT := "estate"


func test_signed_estate_slot_is_separate_and_cannot_be_downgraded() -> void:
	var source := _start("qa_estate_version")
	if source == null:
		return
	var raw := Store.encode_strategic(source.run_id, source.slot_id, source)
	var map := source.turn.road_map()
	var restored := Store.decode_strategic(raw, source.run_id, source.slot_id, map)
	assert_true(restored != null and restored.estate != null, "same signed scope restores")
	if restored == null:
		return
	assert_eq(restored.write(), source.write())
	assert_true(Store.decode_strategic(raw, source.run_id, "other", map) == null)
	assert_true(Store.decode(raw, source.run_id, source.slot_id) == null)
	var older := StoryStrategicSnapshot.capture(
		source.run_id, source.story, source.turn, source.slot_id
	)
	_clean(source)
	assert_eq(_save(source), OK)
	assert_eq(_save(older), ERR_INVALID_DATA, "cannot discard estate while retaining bare story")
	assert_eq(_bytes(source), raw.to_utf8_buffer())
	_clean(source)


func test_wrong_scope_or_unauthored_funds_cannot_replace_signed_slot() -> void:
	var initial := _start("qa_estate_money")
	if initial == null:
		return
	_clean(initial)
	assert_eq(_save(initial), OK)
	var original := _bytes(initial)
	var forged := StoryStrategicSnapshot.read(initial.turn.road_map(), initial.write())
	if forged == null:
		fail("valid detached clone")
		return
	assert_true(
		forged.estate.treasury.transfer("wild_transfer", "qa_player", "qa_enemy", {"gold": 1}),
		"typed treasury accepts conservation but campaign must authorize transfer"
	)
	assert_eq(_save(forged), ERR_INVALID_DATA)
	assert_eq(_bytes(initial), original)
	_clean(initial)


func test_only_exact_dawn_payouts_and_preexisting_routes_are_committable() -> void:
	var initial := _start("qa_estate_dawn")
	if initial == null:
		return
	var map := initial.turn.road_map()
	initial.turn = StrategicTurn.start(map, {Fixture.GUARDS: Fixture.CAMP})
	_clean(initial)
	assert_eq(_save(initial), OK)
	var previous := _bytes(initial)
	var invalid := StoryStrategicSnapshot.read(map, initial.write())
	if invalid == null:
		fail("valid detached clone")
		return
	assert_eq(invalid.turn.advance(StrategicTurn.DAY_MINUTES), StrategicTurn.DAY_MINUTES)
	assert_true(invalid.estate.treasury.post_dawn(2, []), "a valid but incomplete treasury journal")
	assert_eq(_save(invalid), ERR_INVALID_DATA, "expected grants are replayed from site rules")
	assert_eq(_bytes(initial), previous)
	var next := Tx.advance(initial, StrategicTurn.DAY_MINUTES)
	if next == null:
		fail("calendar reaches dawn")
		return
	assert_eq(next.estate.treasury.balance("qa_player"), Fixture.INITIAL_GOLD + 100)
	assert_eq(_save(next), OK)
	assert_eq(_save(initial), ERR_INVALID_DATA)
	assert_eq(next.estate.treasury.last_dawn(), next.turn.day())
	_clean(initial)


func test_authored_reserve_uses_central_gold_and_only_local_controlled_powder() -> void:
	var start := _start("qa_estate_sources")
	if start == null:
		return
	var pending := _pending(start)
	if pending == null:
		return
	var request := pending.pending_request()
	var commissioned := Tx.commission(pending)
	if commissioned == null:
		fail("valid on-location funding")
		return
	var reserve := commissioned.estate.treasury.reservation(request.operation_id)
	assert_eq(reserve["accounts"], {"gold": "qa_player", "powder": "keep_stock"})
	assert_eq(
		commissioned.estate.treasury.balance("qa_player"), Fixture.INITIAL_GOLD - Fixture.FIRST_GOLD
	)
	assert_eq(
		commissioned.estate.treasury.balance("keep_stock", "powder"),
		Fixture.DEFENSE_STOCK - Fixture.POWDER
	)
	assert_eq(commissioned.estate.treasury.balance("camp_stock", "powder"), 20)
	assert_eq(pending.estate.treasury.balance("qa_player"), Fixture.INITIAL_GOLD)
	assert_true(Tx.commission(commissioned) == null, "only one reservation")
	var raw := pending.write()
	raw["estate"]["permits"][Fixture.DEFENSE]["site"] = "camp_site"
	var remote := StoryStrategicSnapshot.read(start.turn.road_map(), raw)
	if remote == null:
		return
	var proof := remote.write()
	assert_true(Tx.commission(remote) == null, "powder cannot come from a remote controlled fort")
	assert_eq(remote.write(), proof)


func test_checkpoint_rejects_deleted_or_reordered_funded_operation_window() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var db := Fixture.load_db(true)
	var map := Fixture.map()
	var start := Fixture.initial(map, db, true, "qa_funded_window_guard", IDLE_SLOT)
	if start == null:
		fail("valid funded chain")
		return
	_clean(start)
	assert_eq(_save(start), OK)
	var unopened := Tx.advance(start, Fixture.MARCH_MINUTES)
	assert_true(unopened != null and unopened.pending_request() != null)
	if unopened == null:
		return
	assert_eq(_save(unopened), OK)
	assert_eq(
		StoryOperationBattle.prune_generations(
			unopened.run_id, unopened.slot_id, unopened.pending_request(), ""
		),
		OK
	)
	var active := Tx.stage_launch(
		unopened, Fixture.prepared(db, unopened.pending_request().mission_id), db
	)
	assert_true(active != null and active.active_tick == 0)
	if active == null:
		return
	assert_eq(_save(active), OK)
	var committed := _bytes(active)
	assert_eq(
		_save(unopened), ERR_INVALID_DATA, "same minute cannot erase authored window or escrow"
	)
	assert_eq(_bytes(active), committed)
	var changed := active.write()
	changed["turn"]["operation_window"]["following"][0]["mission_id"] = "bad_replacement"
	var altered := StoryStrategicSnapshot.read(map, changed)
	assert_true(altered != null, "competing schedule is individually well formed")
	if altered != null:
		assert_eq(_save(altered), ERR_INVALID_DATA, "cannot replace durable future phase")
	assert_eq(_bytes(active), committed)
	var removed := active.write()
	(removed["turn"] as Dictionary).erase("operation_window")
	var missing := StoryStrategicSnapshot.read(map, removed)
	assert_true(missing != null, "the competing same-day packet is independently well formed")
	if missing != null:
		assert_eq(_save(missing), ERR_INVALID_DATA, "cannot delete the committed window")
	assert_eq(_bytes(active), committed)
	_clean(active)
	assert_eq(
		StoryOperationBattle.prune_generations(
			active.run_id, active.slot_id, active.active_request, ""
		),
		OK
	)


func test_legal_choice_and_grant_are_atomic_and_stale_choice_cannot_erase_grant() -> void:
	var start := _start("qa_estate_legal")
	if start == null:
		return
	_clean(start)
	assert_eq(_save(start), OK)
	var story := StoryCampaignState.read(start.story.to_dict())
	assert_true(story.record_choice("qa_land_offer", "qa_accept_grant"))
	var next := Tx.apply_story(start, story)
	if next == null:
		fail("legal grant needs the committed authored choice")
		return
	assert_eq(next.estate.holdings.title_of("scout_site"), "qa_player")
	assert_eq(start.estate.holdings.title_of("scout_site"), "qa_enemy")
	assert_eq(_save(next), OK)
	var committed := _bytes(next)
	assert_eq(_save(start), ERR_INVALID_DATA)
	assert_eq(_bytes(start), committed)
	assert_eq(_save(next), OK, "same persisted receipt is idempotent as a save, not a new transfer")
	assert_eq(_bytes(start), committed)
	_clean(start)


func test_same_minute_v4_replays_route_and_order_instead_of_teleport_or_queue_edit() -> void:
	var initial := _start("qa_estate_roads")
	if initial == null:
		return
	var map := initial.turn.road_map()
	initial.turn = StrategicTurn.start(
		map, {Fixture.GUARDS: Fixture.CAMP, Fixture.SCOUTS: Fixture.ROAD}
	)
	_clean(initial)
	assert_eq(_save(initial), OK)
	var path := PackedStringArray([Fixture.CAMP, Fixture.KEEP])
	var planned := Tx.plan(initial, Fixture.GUARDS, path, Fixture.DEFENSE)
	if planned == null:
		fail("authorized planning candidate")
		return
	assert_eq(_save(planned), OK)
	var arrived := planned.write()
	arrived["turn"]["armies"][Fixture.GUARDS] = {"node": Fixture.KEEP, "route": [], "elapsed": 0}
	arrived["turn"]["intent"] = {}
	var teleport := StoryStrategicSnapshot.read(map, arrived)
	var prior := _bytes(initial)
	assert_true(teleport != null, "teleported state is individually valid but not a transition")
	if teleport != null:
		assert_eq(_save(teleport), ERR_INVALID_DATA)
	assert_eq(_bytes(initial), prior)
	var scheduled := Tx.schedule(
		planned,
		"authorized",
		440,
		Fixture.SCOUTS,
		PackedStringArray([Fixture.ROAD, Fixture.REFUGE])
	)
	if scheduled == null:
		fail("authorized deferred order candidate")
		return
	assert_eq(_save(scheduled), OK)
	prior = _bytes(initial)
	var changed := scheduled.write()
	changed["turn"]["orders"][0]["minute"] = 441
	var replaced := StoryStrategicSnapshot.read(map, changed)
	assert_true(replaced != null)
	if replaced != null:
		assert_eq(_save(replaced), ERR_INVALID_DATA)
	assert_eq(_bytes(initial), prior)
	_clean(initial)


func test_exhausted_roster_refuses_order_and_reservation_before_treasury_debit() -> void:
	var initial := _start("qa_estate_exhausted")
	if initial == null:
		return
	var roster := initial.estate.rosters[Fixture.GUARDS].write()
	roster["squads"] = []
	initial.estate.rosters[Fixture.GUARDS] = StrategicArmyRoster.read(roster)
	assert_false(initial.estate.can_deploy(Fixture.GUARDS, 1))
	var pending := _pending(initial)
	if pending == null:
		return
	var before := pending.write()
	assert_true(Tx.commission(pending) == null, "no-fit must be refused before escrow")
	assert_eq(pending.write(), before)
	assert_eq(pending.estate.treasury.balance("qa_player"), Fixture.INITIAL_GOLD)
	assert_eq(pending.estate.treasury.active_count(), 0)
	initial.turn = StrategicTurn.start(initial.turn.road_map(), {Fixture.GUARDS: Fixture.CAMP})
	var march := PackedStringArray([Fixture.CAMP, Fixture.KEEP])
	assert_true(Tx.plan(initial, Fixture.GUARDS, march, Fixture.DEFENSE) == null)
	assert_true(Tx.plan(initial, Fixture.GUARDS, march) != null, "can still travel without battle")


func test_exhausted_success_stops_only_the_next_phase_not_the_verified_outcome() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var dawn := _assault_dawn_for_unit_receipts()
	if dawn == null:
		return
	# Synthetic signed disposition shapes to test the policy boundary. Actual paid native
	# victories/defeats and genuine receipts are exercised by tools/qa/strategic_campaign.
	var alive := _typed_assault_result(dawn, false)
	var lost := _typed_assault_result(dawn, true)
	var continues := Tx.settle(dawn, alive)
	var exhausted := Tx.settle(dawn, lost)
	if continues == null or exhausted == null:
		fail("both signed-format dispositions have a valid policy resolution")
		return
	assert_true(continues.pending_request() != null and continues.estate.chain_stop.is_empty())
	assert_true(exhausted.pending_request() == null and exhausted.receipt.succeeded())
	assert_eq(exhausted.estate.chain_stop["reason"], "army_exhausted")
	assert_eq(exhausted.estate.chain_stop["mission"], Fixture.FOLLOW)
	assert_eq(exhausted.estate.chain_stop["day"], dawn.turn.day())
	assert_eq(exhausted.estate.treasury.active_count(), 0)
	assert_eq(exhausted.estate.treasury.balance("qa_player"), Fixture.INITIAL_GOLD + 40)
	var forged := _forced_chain_stop(dawn, continues, alive)
	if forged == null:
		fail("individually well-formed fake stop")
		return
	var before := _bytes(dawn)
	assert_eq(_save(forged), ERR_INVALID_DATA, "ready soldiers mean next phase is not exhausted")
	assert_eq(_bytes(dawn), before)
	assert_eq(_save(exhausted), OK)
	var recovered := Store.load_strategic_slot(dawn.run_id, dawn.slot_id, dawn.turn.road_map())
	assert_true(recovered != null and recovered.estate.chain_stop == exhausted.estate.chain_stop)
	_clean(dawn)


func _forced_chain_stop(
	before: StoryStrategicSnapshot, after: StoryStrategicSnapshot, result: StoryOperationResult
) -> StoryStrategicSnapshot:
	var raw := after.write()
	var cursor := StrategicTurn.read(before.turn.road_map(), before.turn.write())
	if not cursor.resolve_operation(result, before.run_id, before.slot_id, false):
		return null
	raw["turn"] = cursor.write()
	raw["estate"]["chain_stop"] = {
		"reason": "army_exhausted",
		"source": result.request.operation_id,
		"mission": Fixture.FOLLOW,
		"day": before.turn.day(),
	}
	return StoryStrategicSnapshot.read(before.turn.road_map(), raw)


func _assault_dawn_for_unit_receipts() -> StoryStrategicSnapshot:
	var db := Fixture.load_db(true)
	var start := Fixture.initial(Fixture.map(), db, true, "qa_exhausted_chain", IDLE_SLOT)
	if start == null:
		return null
	_clean(start)
	assert_eq(_save(start), OK)
	var pending := _pending(start)
	if pending == null:
		return null
	assert_eq(_save(pending), OK)
	var request := pending.pending_request()
	var admitted := Tx.stage_launch(pending, Fixture.prepared(db, request.mission_id), db)
	if admitted == null:
		fail("genuine map checkpoint for the exhaustion policy test")
		return null
	assert_eq(_save(admitted), OK)
	return _untouched_dawn(admitted)


static func _typed_assault_result(
	snapshot: StoryStrategicSnapshot, empty: bool
) -> StoryOperationResult:
	var request := snapshot.pending_request()
	var roster := snapshot.estate.rosters[request.army_id]
	var rows: Array[Array] = []
	var native_id := 20
	for row: Dictionary in roster.squads():
		var size: int = row["fit"]
		var fit := 0 if empty else size
		rows.append([row["id"], row["kind"], size, fit, 0, 0, size - fit, native_id, 0])
		native_id += 1
	var facts := (
		StoryOperationReturn
		. read(
			{
				"v": StoryOperationReturn.VERSION,
				"roster": roster.digest_at(request.day),
				"finance":
				{
					"gold_open": Fixture.FIRST_GOLD,
					"gold_spent": 0,
					"gold_local_credits": 0,
					"gold_return": Fixture.FIRST_GOLD,
					"powder_open": 0,
					"powder_spent": 0,
					"powder_lost": 0,
					"powder_return": 0,
					"gold_rows": [],
				},
				"squads": rows,
			}
		)
	)
	return (
		StoryOperationResult
		. _issue(
			snapshot.run_id,
			snapshot.slot_id,
			request,
			1,
			"won",
			500,
			"siege-v18:" + "a".repeat(64),
			null,
			{
				"generation": snapshot.active_generation,
				"fingerprint": snapshot.active_digest,
				"strategic": facts,
			}
		)
	)


func test_actual_native_cancellation_refunds_exact_accounts_and_does_not_rewind() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var initial := _start("qa_estate_cancel")
	if initial == null:
		return
	var dawn := _untouched_dawn(_funded_pending(initial))
	if dawn == null:
		return
	var battle := StoryOperationBattle.new()
	var db := Fixture.load_db(false)
	assert_true(
		battle.resume(dawn.active_request, db, 2, dawn.run_id, dawn.slot_id, dawn.active_binding())
	)
	var result := battle.cancel()
	if result == null:
		fail("untouched native cancellation")
		return
	var cancelled := Tx.cancel(dawn, result)
	if cancelled == null:
		fail("matching native cancellation")
		return
	assert_eq(cancelled.turn.minute(), dawn.turn.minute())
	assert_eq(cancelled.estate.treasury.balance("qa_player"), Fixture.INITIAL_GOLD + 100)
	assert_eq(cancelled.estate.treasury.balance("keep_stock", "powder"), Fixture.DEFENSE_STOCK)
	assert_eq(cancelled.estate.treasury.active_count(), 0)
	assert_eq(_save(cancelled), OK)
	assert_true(Tx.cancel(cancelled, result) == null)
	_clean(initial)


func test_legacy_native_checkpoint_cannot_claim_a_funded_reservation() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var initial := _start("qa_estate_funding_pin")
	if initial == null:
		return
	_clean(initial)
	assert_eq(_save(initial), OK)
	var pending := _pending(initial)
	if pending == null:
		return
	assert_eq(_save(pending), OK)
	var commissioned := Tx.commission(pending)
	if commissioned == null:
		fail("valid funded commission")
		return
	assert_eq(_save(commissioned), ERR_INVALID_DATA, "no funded commit before actual t0 admission")
	var frozen := _bytes(initial)
	var db := Fixture.load_db(false)
	var prepared := Fixture.prepared(db, Fixture.DEFENSE)
	var battle := StoryOperationBattle.new()
	var request := commissioned.pending_request()
	assert_true(battle.begin(request, prepared, db, 1, initial.run_id, initial.slot_id))
	battle.step(3)
	var pin := battle.suspend()
	assert_false(pin.is_empty(), "genuine but unfunded native generation")
	if not pin.is_empty():
		assert_true(Tx.checkpoint(commissioned, pin) == null, "different funding provenance")
	assert_eq(_bytes(initial), frozen)
	assert_eq(
		StoryOperationBattle.prune_generations(initial.run_id, initial.slot_id, request, ""), OK
	)
	_clean(initial)


func test_admission_failure_leaves_no_durable_reserve_or_native_pointer() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var initial := _start("qa_estate_refusal")
	if initial == null:
		return
	var map := initial.turn.road_map()
	var raw := initial.write()
	# A large lawful strategic wallet is not a valid local tactical purse.
	raw["estate"]["treasury"]["seed_balances"]["qa_player"]["gold"] = 2000000
	raw["estate"]["permits"][Fixture.DEFENSE]["amounts"]["gold"] = 1000000
	var financed := StoryStrategicSnapshot.read(map, raw)
	if financed == null:
		fail("well-formed strategic budget")
		return
	_clean(financed)
	assert_eq(_save(financed), OK)
	var pending := _pending(financed)
	if pending == null:
		return
	assert_eq(_save(pending), OK)
	assert_true(Tx.commission(pending) != null, "detached reserve is affordable")
	var committed := _bytes(pending)
	var db := Fixture.load_db(false)
	assert_true(Tx.stage_launch(pending, Fixture.prepared(db, Fixture.DEFENSE), db) == null)
	assert_eq(_bytes(pending), committed, "authored native preparation rejected the local cap")
	var after := Store.load_strategic_slot(pending.run_id, pending.slot_id, map)
	assert_true(after != null and after.active_request == null)
	if after != null:
		assert_eq(after.estate.treasury.active_count(), 0)
		assert_eq(after.estate.treasury.balance("qa_player"), 2000000)
		assert_eq(after.estate.treasury.balance("keep_stock", "powder"), Fixture.DEFENSE_STOCK)
	_clean(pending)


func _funded_pending(initial: StoryStrategicSnapshot) -> StoryStrategicSnapshot:
	_clean(initial)
	assert_eq(_save(initial), OK)
	var pending := _pending(initial)
	if pending == null:
		return null
	assert_eq(_save(pending), OK)
	var db := Fixture.load_db(false)
	var pin := Tx.stage_launch(pending, Fixture.prepared(db, Fixture.DEFENSE), db)
	if pin == null:
		fail("valid funded admission with t0 generation")
		return null
	assert_eq(_save(pin), OK)
	return pin


func _untouched_dawn(pin: StoryStrategicSnapshot) -> StoryStrategicSnapshot:
	if pin == null:
		return null
	var dawn := Tx.advance(pin, Fixture.BASE_DAY)
	if dawn == null:
		fail("advance with live native generation")
		return null
	assert_eq(_save(dawn), OK)
	return dawn


func _start(run: String) -> StoryStrategicSnapshot:
	var state := Fixture.initial(Fixture.map(), Fixture.load_db(false), false, run, IDLE_SLOT)
	if state == null:
		fail("verifiable fixture")
	return state


func _pending(initial: StoryStrategicSnapshot) -> StoryStrategicSnapshot:
	var pending := Tx.advance(initial, Fixture.MARCH_MINUTES)
	if pending == null or pending.pending_request() == null:
		fail("advance into the authored encounter")
		return null
	return pending


static func _save(snapshot: StoryStrategicSnapshot) -> Error:
	return Store.save_strategic_slot(snapshot.run_id, snapshot.slot_id, snapshot)


static func _bytes(snapshot: StoryStrategicSnapshot) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(Store.slot_path(snapshot.run_id, snapshot.slot_id))


static func _clean(snapshot: StoryStrategicSnapshot) -> void:
	var path := Store.slot_path(snapshot.run_id, snapshot.slot_id)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
