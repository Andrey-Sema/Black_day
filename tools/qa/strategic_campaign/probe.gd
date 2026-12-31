extends Node
## Native, replayable map -> battle -> map proof for the funded campaign owner.

const Fixture = preload("res://tools/qa/strategic_campaign/fixture.gd")
const AssaultBot = preload("res://tools/act1_assault_bot.gd")
const Funded = preload("res://tools/qa/story_operation_funded/fixture.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const Tx = preload("res://src/core/story_strategic_transactions.gd")
const SNAP_TICK := 24
const TERMINAL_CAP := 30000

var _assault := false
var _map: StrategicRoadMap
var _db: GameDB
var _bot: AssaultBot
var _accepted: int
var _paused_for_fault := false


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() not in [2, 3] or args[0] not in ["defense", "assault"]:
		get_tree().quit(2)
		return
	_assault = args[0] == "assault"
	_db = Fixture.load_db(_assault)
	_map = Fixture.map()
	if not _check(
		_db != null and _db.story.errors.is_empty() and _map != null and NativeBridge.available(),
		"fixture, map, real C++ bridge"
	):
		get_tree().quit(1)
		return
	var ok := _dispatch(args[1], args[2] if args.size() == 3 else "")
	if not _paused_for_fault:
		get_tree().quit(0 if ok else 1)


func _dispatch(mode: String, orphan: String) -> bool:
	var ok := false
	match mode:
		"prepare":
			ok = _prepare()
		"pending":
			ok = _durable_request() != null
		"launch_crash":
			ok = _crash_before_launch_commit()
		"resume_launch":
			ok = _recover_launch(orphan)
		"continuous":
			ok = _prepare() and _resolve_first(false) and (not _assault or _resolve_next())
		"resolve":
			ok = _resolve_first(false)
		"crash":
			ok = _resolve_first(true)
		"followup":
			ok = _resolve_next()
		"audit":
			ok = _audit()
		_:
			_check(false, "unknown mode " + mode)
	return ok


func _durable_request() -> StoryStrategicSnapshot:
	var snapshot := Fixture.initial(_map, _db, _assault)
	if not _commit(snapshot):
		return null
	var story := StoryCampaignState.read(snapshot.story.to_dict())
	if not story.record_choice("qa_land_offer", "qa_accept_grant"):
		return null
	var granted := Tx.apply_story(snapshot, story)
	if (
		not _check(
			(
				granted != null
				and granted.estate.holdings.title_of("scout_site") == "qa_player"
				and granted.estate.holdings.controller_of("scout_site") == "qa_player"
			),
			"signed prior choice, not occupation alone, changes legal title"
		)
		or not _commit(granted)
	):
		return null
	var pending := Tx.advance(granted, Fixture.MARCH_MINUTES)
	return pending if _commit(pending) else null


func _prepare() -> bool:
	return _commit_launch(_durable_request())


func _crash_before_launch_commit() -> bool:
	var candidate := _admit(_load())
	if not _check(candidate != null and candidate.active_tick == 0, "real uncommitted t0"):
		return false
	_paused_for_fault = true
	print("STRATEGIC_CAMPAIGN_LAUNCH_CRASH_READY ", candidate.active_generation)
	return true


func _recover_launch(orphan: String) -> bool:
	var pending := _load()
	if (
		pending == null
		or pending.pending_request() == null
		or pending.active_request != null
		or pending.estate.treasury.active_count() != 0
		or _generation(pending, orphan).is_empty()
	):
		return _check(false, "old uncharged request, no authoritative orphan")
	if (
		StoryCampaignCheckpoint.recover_strategic_slot(pending.run_id, pending.slot_id, _map) != OK
		or not _generation(pending, orphan).is_empty()
	):
		return _check(false, "recovery prunes only the staged uncommitted generation")
	return _commit_launch(pending)


func _generation(snapshot: StoryStrategicSnapshot, id: String) -> Dictionary:
	return StoryOperationBattle.generation_binding(
		snapshot.run_id, snapshot.slot_id, snapshot.pending_request(), id
	)


func _commit_launch(pending: StoryStrategicSnapshot) -> bool:
	var commissioned := _admit(pending)
	if not _commit(commissioned):
		return false
	if (
		commissioned == null
		or not _check(
			(
				commissioned.estate.treasury.balance("qa_player")
				== Fixture.INITIAL_GOLD - Fixture.FIRST_GOLD
			),
			"one funded reservation and no spendable duplicate"
		)
	):
		return false
	var snapshot_at_dawn := _stage_native(commissioned)
	if snapshot_at_dawn == null:
		return false
	if not _check(
		(
			snapshot_at_dawn.turn.day() == 2
			and snapshot_at_dawn.estate.treasury.last_dawn() == 2
			and (
				snapshot_at_dawn.estate.treasury.balance("qa_player")
				== Fixture.INITIAL_GOLD - Fixture.FIRST_GOLD + (40 if _assault else 100)
			)
			and snapshot_at_dawn.estate.treasury.balance("qa_enemy") == (60 if _assault else 0)
			and not snapshot_at_dawn.turn.position(Fixture.SCOUTS).has("node")
		),
		"explicit first dawn applies two distinct payouts as scouts move; guards stay locked"
	):
		return false
	return _visible("STRATEGIC_CAMPAIGN_PREPARED", snapshot_at_dawn)


func _admit(pending: StoryStrategicSnapshot) -> StoryStrategicSnapshot:
	if pending == null or pending.pending_request() == null:
		return null
	var state := Fixture.prepared(_db, pending.pending_request().mission_id)
	return Tx.stage_launch(pending, state, _db)


func _stage_native(commissioned: StoryStrategicSnapshot) -> StoryStrategicSnapshot:
	var request := commissioned.active_request
	var battle := _resume(commissioned, 0)
	if battle == null:
		return null
	var world := battle.world()
	if not _assault:
		var cmd := MoveCommand.create(
			1, PackedInt32Array([world.squads[0].id]), world.siege.fortress.yard.get_center()
		)
		if not _check(battle.queue(cmd), "real defense accepts movement"):
			return null
	if request.mission_id == Fixture.FOLLOW:
		var original_ids := world.supplies.deployment.keys()
		original_ids.sort()
		if (
			original_ids.is_empty()
			or not Funded.lose_orders(battle, DataConvert.to_int(original_ids[0]))
		):
			_check(false, "paid follow-up deploys only one surviving original and one militia hire")
			return null
	battle.step(SNAP_TICK - world.tick)
	if not _check(world.cpp_ticks == SNAP_TICK and not Proof.claim(world).is_empty(), "native t24"):
		return null
	var pinned := battle.suspend()
	var with_battle := Tx.checkpoint(commissioned, pinned)
	if not _commit(with_battle):
		return null
	var dawn := Tx.advance(with_battle, Fixture.BASE_DAY)
	return dawn if _commit(dawn) else null


func _resolve_first(fault: bool) -> bool:
	var persisted := _load()
	var battle := _resume(persisted)
	if battle == null:
		return false
	var result := _play(battle, _assault)
	if not _check(
		(
			result != null
			and result.succeeded()
			and (_assault == (result.player_team() == 1))
			and not result.funding_evidence().is_empty()
		),
		"genuine scoped funded victory: " + battle.problem
	):
		return false
	var next := Tx.settle(persisted, result)
	if not _check(
		next != null and _finance_matches(persisted, next, result),
		"authoritative financial and roster settlement"
	):
		_print_failure(result)
		return false
	if fault:
		_paused_for_fault = true
		print("STRATEGIC_CAMPAIGN_CRASH_READY ", result.proof)
		return true
	if not _commit(next) or not _reject_duplicate(next, result):
		return false
	return (
		(
			not _assault
			or _check(
				(
					next.pending_request() != null
					and next.pending_request().mission_id == Fixture.FOLLOW
					and next.pending_request().operation_id != result.request.operation_id
					and next.pending_request().day == 2
					and next.estate.holdings.title_of("keep_site") == "qa_enemy"
					and next.estate.holdings.controller_of("keep_site") == "qa_player"
					and (
						next.estate.treasury.balance("keep_stock", "powder")
						== Fixture.OCCUPIED_STOCK
					)
				),
				"first win occupies without changing title or moving warehouse stock"
			)
		)
		and _visible("STRATEGIC_CAMPAIGN_FIRST", next)
	)


func _resolve_next() -> bool:
	if not _assault:
		return false
	var prior := _load()
	var commissioned := _admit(prior)
	if not _commit(commissioned):
		return false
	var dawn := _stage_native(commissioned)
	if (
		dawn == null
		or not _check(
			(
				dawn.turn.day() == 3
				and dawn.estate.treasury.last_dawn() == 3
				and dawn.estate.treasury.balance("qa_enemy") == 60
				and (
					dawn.estate.treasury.balance("qa_player")
					== prior.estate.treasury.balance("qa_player") - Fixture.NEXT_GOLD + 40
				)
				and str(dawn.turn.position(Fixture.SCOUTS).get("node")) == Fixture.CAMP
			),
			"next dawn no occupied tax; NPC march continues through the two-day lock"
		)
	):
		return false
	var battle := _resume(dawn)
	if battle == null:
		return false
	var result := _play(battle, false)
	if not _check(
		result != null and not result.succeeded() and result.player_team() == 1,
		"second distinct funded operation is a real defeat: " + battle.problem
	):
		return false
	return _retreat_followup(dawn, result)


func _retreat_followup(dawn: StoryStrategicSnapshot, result: StoryOperationResult) -> bool:
	var pending := Tx.record_defeat(dawn, result)
	if not (
		_check(Tx.settle(dawn, result) == null, "defeat must wait for player choice")
		and _commit(pending)
	):
		return false
	var quote := StoryOperationRetreat.quote(result)
	var next := Tx.retreat(pending, str(quote.get("token", "")))
	return (
		_check(next != null and _finance_matches(dawn, next, result), "retreat conserves stores")
		and _commit(next)
		and _reject_duplicate(next, result)
		and _visible("STRATEGIC_CAMPAIGN_LAST", next)
	)


func _resume(snapshot: StoryStrategicSnapshot, tick: int = SNAP_TICK) -> StoryOperationBattle:
	if snapshot == null or snapshot.active_request == null:
		return null
	var battle := StoryOperationBattle.new()
	if not _check(
		battle.resume(
			snapshot.active_request,
			_db,
			2,
			snapshot.run_id,
			snapshot.slot_id,
			snapshot.active_binding()
		),
		"exact funded native reopen: " + battle.problem
	):
		return null
	var world := battle.world()
	return (
		battle
		if _check(
			world.cpp_ticks == tick and Proof.claim(world) == snapshot.active_proof,
			"restored exact signed tick proof"
		)
		else null
	)


func _play(battle: StoryOperationBattle, paid: bool) -> StoryOperationResult:
	if not paid:
		return Funded.finish(battle, TERMINAL_CAP)
	_bot = AssaultBot.new(Replay.new())
	_accepted = 0
	var world := battle.world()
	while world.tick < TERMINAL_CAP and world.get_winner() == SimWorld.NO_WINNER:
		var previous := world.tick
		if Funded.paid_tick(battle, _bot):
			_accepted += 1
		if world.cpp_ticks != world.tick or world.tick <= previous or world.cpp_failed:
			_check(false, "native ticks: " + battle.problem)
			return null
	if not _check(_accepted > 0, "paid attack queues real orders"):
		return null
	return battle.take_result()


func _finance_matches(
	before: StoryStrategicSnapshot, after: StoryStrategicSnapshot, result: StoryOperationResult
) -> bool:
	var evidence := result.funding_evidence()
	var gold_delta := (
		after.estate.treasury.balance("qa_player") - before.estate.treasury.balance("qa_player")
	)
	var powder_delta := (
		after.estate.treasury.balance("keep_stock", "powder")
		- before.estate.treasury.balance("keep_stock", "powder")
	)
	var policy_verified := (
		DataConvert.to_int(evidence["gold_spent"]) > 0
		if _assault
		else DataConvert.to_int(evidence["powder_spent"]) > 0
	)
	var expected := evidence if result.succeeded() else StoryOperationRetreat.quote(result)
	return (
		policy_verified
		and gold_delta == DataConvert.to_int(expected["gold_return"])
		and powder_delta == DataConvert.to_int(expected["powder_return"])
	)


func _print_failure(result: StoryOperationResult) -> void:
	print("UNSETTLED_FUNDED_RESULT ", JSON.stringify(result.funding_evidence()))


func _audit() -> bool:
	var snapshot := _load()
	if not _check(
		(
			snapshot != null
			and snapshot.receipt != null
			and snapshot.pending_request() == null
			and snapshot.estate.treasury.active_count() == 0
		),
		"only committed settlement, no active escrow"
	):
		return false
	return _visible("STRATEGIC_CAMPAIGN_AUDIT", snapshot)


func _reject_duplicate(snapshot: StoryStrategicSnapshot, result: StoryOperationResult) -> bool:
	var path := StoryCampaignCheckpoint.slot_path(Fixture.RUN, Fixture.SLOT)
	var before := FileAccess.get_file_as_bytes(path)
	return _check(
		Tx.settle(snapshot, result) == null and FileAccess.get_file_as_bytes(path) == before,
		"same disposition cannot spend or pay twice"
	)


func _visible(label: String, snapshot: StoryStrategicSnapshot) -> bool:
	var estate := snapshot.estate
	var row := {
		"day": snapshot.turn.day(),
		"minute": snapshot.turn.minute(),
		"treasury": estate.treasury.balance("qa_player"),
		"camp_powder": estate.treasury.balance("camp_stock", "powder"),
		"enemy_gold": estate.treasury.balance("qa_enemy"),
		"warehouse_powder": estate.treasury.balance("keep_stock", "powder"),
		"title": estate.holdings.title_of("keep_site"),
		"control": estate.holdings.controller_of("keep_site"),
		"roster": estate.rosters[Fixture.GUARDS].write(),
		"scouts": snapshot.turn.position(Fixture.SCOUTS),
		"orders": snapshot.turn.order_receipts(),
		"signed_bytes":
		(
			FileAccess
			. get_file_as_bytes(
				StoryCampaignCheckpoint.slot_path(snapshot.run_id, snapshot.slot_id)
			)
			. size()
		),
	}
	if snapshot.receipt != null:
		row["proof"] = snapshot.receipt.proof
		row["verdict"] = snapshot.receipt.ending
		row["money"] = snapshot.receipt.funding_evidence()
		row["ticks"] = snapshot.receipt.ticks
		row["operation"] = snapshot.receipt.request.operation_id
		row["army_return"] = _returns_summary(snapshot.receipt.strategic)
	print(label + " " + JSON.stringify(row))
	return true


static func _returns_summary(facts: StoryOperationReturn) -> Dictionary:
	var originals := facts.originals().values()
	var paid := facts.paid_recruits()
	return {"original": _count_fates(originals), "hired": _count_fates(paid)}


static func _count_fates(rows: Array) -> Dictionary:
	var result := {"fit": 0, "injured": 0, "escaped": 0, "lost": 0}
	for row: Array in rows:
		result["fit"] += DataConvert.to_int(row[3])
		result["injured"] += DataConvert.to_int(row[4])
		result["escaped"] += DataConvert.to_int(row[5])
		result["lost"] += DataConvert.to_int(row[6])
	return result


func _load() -> StoryStrategicSnapshot:
	return StoryCampaignCheckpoint.load_strategic_slot(Fixture.RUN, Fixture.SLOT, _map)


func _commit(candidate: StoryStrategicSnapshot) -> bool:
	if not _check(candidate != null, "detached strategic candidate"):
		return false
	var error := StoryCampaignCheckpoint.save_strategic_slot(Fixture.RUN, Fixture.SLOT, candidate)
	return _check(error == OK, "atomic strategic save: " + error_string(error))


func _check(condition: bool, description: String) -> bool:
	if not condition:
		printerr("STRATEGIC_CAMPAIGN_REFUSAL: " + description)
	return condition
