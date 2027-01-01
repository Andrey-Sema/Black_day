class_name StoryStrategicTransactions
extends RefCounted
## Build detached candidates for the one authoritative map slot. Only an atomic checkpoint
## replacement commits them. Saving also replays these exact transitions from the old slot.

const Storage = preload("res://src/core/story_operation_checkpoint.gd")
const Road = preload("res://src/core/story_strategic_transactions_road.gd")
const MAX_ADVANCE := StoryStrategicEstate.MAX_DAYS_PER_COMMIT * StrategicTurn.DAY_MINUTES


static func open(
	source: StoryStrategicSnapshot, initial_estate: Dictionary
) -> StoryStrategicSnapshot:
	if source == null or source.estate != null:
		return null
	var next := _copy(source)
	if next == null or next.pending_request() != null or next.last_request() != null:
		return null
	next.estate = StoryStrategicEstate.read(next.turn.road_map(), initial_estate)
	return next if next.estate != null and next.estate.valid_for(next) else null


static func commission(before: StoryStrategicSnapshot) -> StoryStrategicSnapshot:
	var next := _funded_copy(before)
	if next == null:
		return null
	var request := next.pending_request()
	if request == null or next.active_request != null:
		return null
	if not next.estate.reserve(request, next.run_id, next.slot_id):
		return null
	if next.turn.operation_window().is_empty():
		var permit := next.estate.permits.permit(request)
		var end := next.turn.minute() + DataConvert.to_int(permit["minutes"])
		if not next.turn.begin_operation_window(end, next.estate.permits.following(request, end)):
			return null
	return next if next.estate.valid_for(next) else null


## Reserve in memory, prove the real funded native owner admits the exact roster
## and purse, then stage its untouched tick-zero generation. The caller commits
## escrow and the native pointer together against the already durable request.
static func stage_launch(
	before: StoryStrategicSnapshot, prepared: CampaignState, db: GameDB, generation: int = 1
) -> StoryStrategicSnapshot:
	var proposed := commission(before)
	if proposed == null:
		return null
	var request := proposed.pending_request()
	var battle := StoryOperationBattle.new()
	if not battle.begin_funded(
		request,
		prepared,
		db,
		generation,
		proposed.run_id,
		proposed.slot_id,
		proposed.estate.funded_input(request)
	):
		return null
	return checkpoint(proposed, battle.suspend())


static func advance(before: StoryStrategicSnapshot, minutes: int) -> StoryStrategicSnapshot:
	var next := _funded_copy(before)
	if next == null or next.pending_defeat != null or minutes < 1 or minutes > MAX_ADVANCE:
		return null
	var old := next.turn.minute()
	var old_contact := next.turn.pending_encounter()
	var request := next.pending_request()
	var locked_army := ""
	if request != null:
		if next.active_request == null or next.estate.funded_input(request).is_empty():
			return null
		locked_army = request.army_id
		next.turn.advance_operation(minutes)
	else:
		next.turn.advance(Road.advance_limit(next, minutes))
	var contact := next.turn.pending_encounter()
	if (
		(next.turn.minute() <= old and (contact.is_empty() or contact == old_contact))
		or not next.estate.advance_calendar(next.turn.day(), locked_army)
	):
		return null
	Road.after_advance(next)
	return next if next.estate.valid_for(next) else null


static func plan(
	before: StoryStrategicSnapshot, army: String, route: PackedStringArray, mission: String = ""
) -> StoryStrategicSnapshot:
	var next := _funded_copy(before)
	if (
		next == null
		or not Road.can_plan(next, army)
		or not StoryStrategicOrders.allowed(next.estate, army, route, mission, next.turn.day())
		or not next.turn.plan(army, route, mission)
	):
		return null
	return next


static func schedule(
	before: StoryStrategicSnapshot,
	id: String,
	due: int,
	army: String,
	route: PackedStringArray,
	mission: String = ""
) -> StoryStrategicSnapshot:
	var next := _funded_copy(before)
	if (
		next == null
		or not Road.can_plan(next, army)
		or not StoryStrategicOrders.allowed(next.estate, army, route, mission, next.turn.day())
		or not next.turn.schedule_order(id, due, army, route, mission)
	):
		return null
	return next


static func checkpoint(
	before: StoryStrategicSnapshot, binding: Dictionary
) -> StoryStrategicSnapshot:
	if (
		before == null
		or before.estate == null
		or before.pending_defeat != null
		or binding.is_empty()
	):
		return null
	var request := before.pending_request()
	if request == null or before.estate.funded_input(request).is_empty():
		return null
	var raw := before.write()
	if raw.is_empty():
		return null
	var row := binding.duplicate(true)
	row["request"] = request.write()
	raw["active"] = row
	return StoryStrategicSnapshot.read(before.turn.road_map(), raw)


static func apply_story(
	before: StoryStrategicSnapshot, story: StoryCampaignState
) -> StoryStrategicSnapshot:
	var next := _funded_copy(before)
	if (
		next == null
		or story == null
		or next.pending_request() != null
		or not story.preserves_history_of(before.story)
	):
		return null
	next.story = StoryCampaignState.read(story.to_dict())
	if (
		next.story == null
		or not next.estate.apply_choices(before.story, next.story, next.turn.day())
	):
		return null
	return next if not next.write().is_empty() else null


static func settle(
	before: StoryStrategicSnapshot, result: StoryOperationResult
) -> StoryStrategicSnapshot:
	var next := _funded_copy(before)
	if (
		next == null
		or result == null
		or not result.succeeded()
		or next.pending_defeat != null
		or not result.matches(next.run_id, next.slot_id, next.pending_request())
		or result.origin_generation != next.active_generation
		or result.origin_fingerprint != next.active_digest
		or result.ticks < next.active_tick
		or not next.turn.operation_ready()
	):
		return null
	if not next.estate.accept(result, next.turn.day()):
		return null
	var proceed := _chain_can_continue(next, result)
	if not next.turn.resolve_operation(result, next.run_id, next.slot_id, proceed):
		return null
	_clear_active(next)
	next.receipt = StoryOperationResult.read(result.write())
	next.cancellation = null
	next.retreat_token = ""
	return next if not next.write().is_empty() else null


static func _chain_can_continue(
	candidate: StoryStrategicSnapshot, result: StoryOperationResult
) -> bool:
	var remaining: Array = candidate.turn.operation_window().get("following", [])
	if (
		remaining.is_empty()
		or not result.succeeded()
		or result.ending not in ["held", "won"]
		or candidate.estate.can_deploy(result.request.army_id, candidate.turn.day())
	):
		return true
	var stopped: Dictionary = remaining[0]
	candidate.estate.chain_stop = {
		"reason": "army_exhausted",
		"source": result.request.operation_id,
		"mission": stopped["mission_id"],
		"day": candidate.turn.day(),
	}
	return false


static func cancel(
	before: StoryStrategicSnapshot, cancelled: StoryOperationCancellation
) -> StoryStrategicSnapshot:
	var next := _funded_copy(before)
	if (
		next == null
		or cancelled == null
		or next.pending_defeat != null
		or not cancelled.matches(next.run_id, next.slot_id, next.pending_request())
		or cancelled.origin_generation != next.active_generation
		or cancelled.origin_fingerprint != next.active_digest
		or next.active_tick != 0
		or not Storage.can_cancel(
			next.run_id, next.slot_id, next.active_request, next.active_binding()
		)
	):
		return null
	if not next.estate.cancel(cancelled, next.turn.day()):
		return null
	if not next.turn.cancel_operation(cancelled, next.run_id, next.slot_id):
		return null
	_clear_active(next)
	next.receipt = null
	next.retreat_token = ""
	next.cancellation = StoryOperationCancellation.read(cancelled.write())
	return next if not next.write().is_empty() else null


## Existing checkpoint code separately checks monotone narrative, exact generation chains
## and durable request/disposition identity. Here reconstruct every resource-affecting
## transition from the old signed snapshot, never from the candidate's resource numbers.
static func continues(before: StoryStrategicSnapshot, after: StoryStrategicSnapshot) -> bool:
	if (
		before.evacuation_record() != after.evacuation_record()
		or (before.live_road == null) != (after.live_road == null)
	):
		return false
	if before.estate == null:
		return after.estate == null and _bare_clock_continues(before, after)
	if after.estate == null:
		return false
	var old := before.pending_request()
	var new := after.pending_request()
	var elapsed := after.turn.minute() - before.turn.minute()
	if elapsed < 0 or elapsed > MAX_ADVANCE:
		return false
	if before.live_road != null and after.live_road != null:
		if after.live_road.sequence != before.live_road.sequence:
			return (
				elapsed == 0
				and _same_resources_and_turn(Road.step(before, after.live_road.action), after)
			)
		if (
			elapsed == 0
			and before.turn.pending_encounter().is_empty()
			and not after.turn.pending_encounter().is_empty()
		):
			return _same_resources_and_turn(advance(before, 1), after)
	if old != null and not old.same_as(new):
		if not after.retreat_token.is_empty():
			return _same_resources_and_turn(retreat(before, after.retreat_token), after)
		if elapsed != 0:
			return _same_resources_and_turn(finish_success(before, after.receipt), after)
		var terminal: StoryStrategicSnapshot = (
			settle(before, after.receipt)
			if after.receipt != null
			else cancel(before, after.cancellation)
		)
		return _same_resources_and_turn(terminal, after)
	if before.pending_defeat != null:
		if after.pending_defeat == null:
			return _same_resources_and_turn(retry(before, after.active_binding()), after)
		return (
			elapsed == 0
			and before.active_binding() == after.active_binding()
			and _same_resources_and_turn(before, after)
		)
	if after.pending_defeat != null:
		return (
			elapsed == 0
			and before.active_binding() == after.active_binding()
			and _same_resources_and_turn(record_defeat(before, after.pending_defeat), after)
		)
	if elapsed > 0:
		# Saving new map time and a new native generation together is unnecessary and
		# complicates ownership: finish either transaction and recommit from its result.
		if before.active_binding() != after.active_binding():
			return false
		return _same_resources_and_turn(advance(before, elapsed), after)
	if (
		before.estate.retinue_enabled()
		and after.estate.retinue_enabled()
		and before.estate.base_state.write() != after.estate.base_state.write()
	):
		return _same_resources_and_turn(_replay_base(before, after.estate.base_state), after)
	if before.estate.retinue_enabled() and after.estate.retinue_enabled():
		var army := str(before.estate.retinue_rules["army"])
		if not after.estate.rosters.has(army):
			return false
		if before.estate.rosters[army].write() != after.estate.rosters[army].write():
			return _same_resources_and_turn(_replay_rename(before, after), after)
	if old != null:
		if (
			before.estate.retinue_plan != after.estate.retinue_plan
			and before.active_request == null
			and after.active_request == null
		):
			return _same_resources_and_turn(
				configure_retinue(before, after.estate.retinue_plan), after
			)
		if before.estate.treasury.active_count() == 0 and after.estate.treasury.active_count() == 1:
			return _opening_unplayed(after) and _same_resources_and_turn(commission(before), after)
		return _same_resources_and_turn(before, after)
	# Idle authoring can add one legal order at this instant, but cannot teleport
	# an army, edit receipts, or skip the separate reservation/window transaction.
	if new != null or not after.turn.operation_window().is_empty():
		return false
	var with_story := apply_story(before, after.story)
	return (
		with_story != null
		and with_story.estate.write() == after.estate.write()
		and with_story.road_record() == after.road_record()
		and (before.live_road == null or Road.plan_continues(before, after))
		and StoryStrategicOrders.continues(before, after)
	)


static func _opening_unplayed(snapshot: StoryStrategicSnapshot) -> bool:
	if snapshot.active_request == null or snapshot.active_tick != 0:
		return false
	var source := Storage.restore_source(
		snapshot.run_id, snapshot.slot_id, snapshot.active_request, snapshot.active_binding()
	)
	return source != null and source.replay.commands.is_empty()


static func _same_resources_and_turn(
	expected: StoryStrategicSnapshot, after: StoryStrategicSnapshot
) -> bool:
	return (
		expected != null
		and expected.turn.write() == after.turn.write()
		and expected.road_record() == after.road_record()
		and expected.estate.write() == after.estate.write()
		and expected.story.to_dict() == after.story.to_dict()
		and expected.retreat_token == after.retreat_token
		and _defeat_row(expected.pending_defeat) == _defeat_row(after.pending_defeat)
	)


## The opt-in calendar can also be used by the bare v2 developer map. A stale
## equal-minute save may not erase/mutate its phase schedule. This check does
## not change any no-window v2 transition.
static func _bare_clock_continues(
	before: StoryStrategicSnapshot, after: StoryStrategicSnapshot
) -> bool:
	var old := before.turn.operation_window()
	var new := after.turn.operation_window()
	if old.is_empty() and new.is_empty():
		return true
	var copy := StrategicTurn.read(before.turn.road_map(), before.turn.write())
	if copy == null or before.pending_request() == null:
		return false
	var elapsed := after.turn.minute() - before.turn.minute()
	var same := before.pending_request().same_as(after.pending_request())
	if old.is_empty():
		if elapsed != 0 or not same:
			return false
		var end := StoryStrategicFunding.integer(new.get("end_minute"))
		var following: Array = new.get("following", [])
		if not copy.begin_operation_window(end, following):
			return false
	elif same:
		if elapsed > 0 and copy.advance_operation(elapsed) != elapsed:
			return false
	else:
		if elapsed > 0 and copy.advance_operation(elapsed) != elapsed:
			return false
		var resolved := (
			copy.resolve_operation(after.receipt, before.run_id, before.slot_id)
			if after.receipt != null
			else copy.cancel_operation(after.cancellation, before.run_id, before.slot_id)
		)
		if not resolved:
			return false
	return copy.write() == after.turn.write()


static func _clear_active(snapshot: StoryStrategicSnapshot) -> void:
	snapshot.pending_defeat = null
	snapshot.active_request = null
	snapshot.active_generation = ""
	snapshot.active_digest = ""
	snapshot.active_tick = 0
	snapshot.active_proof = ""
	snapshot.active_origin_generation = ""
	snapshot.active_origin_fingerprint = ""


static func _copy(source: StoryStrategicSnapshot) -> StoryStrategicSnapshot:
	if source == null or source.turn == null:
		return null
	return StoryStrategicSnapshot.read(source.turn.road_map(), source.write())


static func _funded_copy(source: StoryStrategicSnapshot) -> StoryStrategicSnapshot:
	return _copy(source) if source != null and source.estate != null else null


## True native defeat is durable before a player can choose. No reserve is
## settled, and an untouched retry remains distinct from ordinary cancellation.
static func record_defeat(
	before: StoryStrategicSnapshot, result: StoryOperationResult
) -> StoryStrategicSnapshot:
	var next := _funded_copy(before)
	if next == null or next.pending_defeat != null or result == null:
		return null
	next.pending_defeat = StoryOperationResult.read(result.write())
	return next if not next.write().is_empty() else null


static func retry(before: StoryStrategicSnapshot, binding: Dictionary) -> StoryStrategicSnapshot:
	if (
		before == null
		or before.pending_defeat == null
		or not Storage.retry_continues(
			before.run_id, before.slot_id, before.active_request, before.active_binding(), binding
		)
	):
		return null
	var raw := before.write()
	if raw.is_empty():
		return null
	var active := binding.duplicate(true)
	active["request"] = before.active_request.write()
	raw["active"] = active
	raw["pending_defeat"] = {}
	return StoryStrategicSnapshot.read(before.turn.road_map(), raw)


static func retreat(before: StoryStrategicSnapshot, token: String) -> StoryStrategicSnapshot:
	var next := _funded_copy(before)
	if next == null or next.pending_defeat == null:
		return null
	var result := next.pending_defeat
	var quote := StoryOperationRetreat.quote(result)
	if quote.is_empty() or quote["token"] != token:
		return null
	var window := next.turn.operation_window()
	var end := mini(
		DataConvert.to_int(window.get("end_minute")),
		(
			DataConvert.to_int(window.get("start_minute"))
			+ result.strategic.completed_days() * StrategicTurn.DAY_MINUTES
		)
	)
	var elapsed := end - next.turn.minute()
	if elapsed < 0 or elapsed > MAX_ADVANCE:
		return null
	if elapsed > 0:
		if (
			next.turn.advance_operation(elapsed) != elapsed
			or not next.estate.advance_calendar(next.turn.day(), result.request.army_id)
		):
			return null
	if (
		not next.estate.accept(result, next.turn.day(), true)
		or not next.turn.retreat_operation(result, next.run_id, next.slot_id)
	):
		return null
	_clear_active(next)
	next.receipt = StoryOperationResult.read(result.write())
	next.cancellation = null
	next.retreat_token = token
	return next if not next.write().is_empty() else null


static func _defeat_row(result: StoryOperationResult) -> Dictionary:
	return result.write() if result != null else {}


## Success and its last authorized day are committed as one map generation;
## a crash cannot leave a full clock pointing at an earlier partial native tick.
static func finish_success(
	before: StoryStrategicSnapshot, result: StoryOperationResult
) -> StoryStrategicSnapshot:
	if before == null or result == null or not result.succeeded() or before.pending_defeat != null:
		return null
	var next := before
	while not next.turn.operation_ready():
		var until := DataConvert.to_int(next.turn.operation_window().get("end_minute"))
		next = advance(next, mini(MAX_ADVANCE, until - next.turn.minute()))
		if next == null:
			return null
	return settle(next, result)


static func configure_retinue(
	before: StoryStrategicSnapshot, selected_plan: Dictionary
) -> StoryStrategicSnapshot:
	var next := _funded_copy(before)
	if next == null or next.active_request != null or next.pending_defeat != null:
		return null
	return (
		next
		if (
			next.estate.configure_plan(next.pending_request(), selected_plan)
			and not next.write().is_empty()
		)
		else null
	)


static func base_action(
	before: StoryStrategicSnapshot, squad_id: int, recruit: bool
) -> StoryStrategicSnapshot:
	var next := _funded_copy(before)
	if (
		next == null
		or next.pending_defeat != null
		or not next.estate.base_action(next, squad_id, recruit)
	):
		return null
	return next if not next.write().is_empty() else null


static func _replay_base(
	before: StoryStrategicSnapshot, after: StrategicBaseState
) -> StoryStrategicSnapshot:
	if after.serial() != before.estate.base_state.serial() + 1:
		return null
	var row := after.active()
	if not row.is_empty():
		return base_action(before, DataConvert.to_int(row["squad"]), false)
	var history := after.history()
	if history.is_empty() or history[-1]["action"] != "recruit":
		return null
	return base_action(before, 0, true)


static func rename_retinue(
	before: StoryStrategicSnapshot, squad_id: int, name_text: String
) -> StoryStrategicSnapshot:
	var next := _funded_copy(before)
	if (
		next == null
		or not next.estate.retinue_enabled()
		or next.active_request != null
		or next.pending_defeat != null
		or next.estate.training_active()
	):
		return null
	var army := str(next.estate.retinue_rules["army"])
	var renamed := next.estate.rosters[army].named_squad(squad_id, name_text)
	if renamed == null:
		return null
	next.estate.rosters[army] = renamed
	next.estate.retinue_plan = {}
	return next if not next.write().is_empty() else null


static func _replay_rename(
	before: StoryStrategicSnapshot, after: StoryStrategicSnapshot
) -> StoryStrategicSnapshot:
	var army := str(before.estate.retinue_rules["army"])
	if not after.estate.rosters.has(army):
		return null
	var old := before.estate.rosters[army].squads()
	var next := after.estate.rosters[army].squads()
	if old.size() != next.size():
		return null
	var changed := -1
	for i: int in old.size():
		if old[i] != next[i]:
			if changed != -1 or old[i]["id"] != next[i]["id"]:
				return null
			changed = i
	if changed < 0:
		return null
	var label := str((next[changed]["options"] as Dictionary).get("name", ""))
	return rename_retinue(before, DataConvert.to_int(next[changed]["id"]), label)
