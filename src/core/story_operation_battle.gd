# gdlint: disable=max-file-lines,max-returns
class_name StoryOperationBattle
extends RefCounted
## Opt-in bridge for one authored tactical day. It owns only the current tactical
## run, not the strategic army, calendar, world save, or application of the result.

enum Phase { EMPTY, ACTIVE, SUSPENDED, CANCELLED, COMPLETE }

const Storage = preload("res://src/core/story_operation_checkpoint.gd")
const MAX_STEP := 100
const Proof = preload("res://src/core/siege_proof.gd")
const FUNDING_KEY := "story_operation_funding_v1"
const Returns = preload("res://src/sim/story/story_operation_return_capture.gd")

## One in-process native owner per strategic slot. Multiple simultaneous writers
## to the same on-disk slot are not supported.
static var _owners: Dictionary[String, WeakRef] = {}

var problem: String = ""
var _phase: Phase = Phase.EMPTY
var _request: StoryOperationRequest
var _run_id: String
var _slot_id: String
var _state: CampaignState
var _runner: SimRunner
var _replay: Replay
var _origin: Dictionary = {}
var _funding: Dictionary = {}
var _funded_hire_room: int
var _chain: StoryOperationDayChain


## For presentation and diagnostics only. Orders still go through queue().
func world() -> SimWorld:
	return _runner.world if _runner != null else null


func begin(
	request: StoryOperationRequest,
	prepared: CampaignState,
	db: GameDB,
	generation: int,
	run_id: String,
	slot_id: String,
	funding: Dictionary = {}
) -> bool:
	var binding := _copy(request)
	var scope := Storage.slot_scope(run_id, slot_id)
	if (
		_phase != Phase.EMPTY
		or binding == null
		or not _slot_available(scope)
		or prepared == null
		or db == null
		or prepared.phase != CampaignState.Phase.MORNING
	):
		return _no("operation: not fresh preparations for a valid request")
	if Storage.has_generations(run_id, slot_id, binding):
		return _no("operation: recover the committed strategic slot before launching")
	var state := CampaignCodec.decode(CampaignCodec.encode(prepared), db)
	if not _supported(state, binding, db, not funding.is_empty()) or state.day != 1:
		return _no("operation: needs one supported authored tactical day")
	var manifest := {}
	if not funding.is_empty():
		manifest = _fund_preparations(state, binding, db, funding)
	if (not funding.is_empty() and manifest.is_empty()) or not CampaignBattle.begin(state, false):
		return _no("operation: invalid reserve, deployment or preparations")
	var replay := CampaignBattle.scenario(state, db)
	replay.setup[Storage.REQUEST_KEY] = binding.write()
	if not manifest.is_empty():
		replay.setup[FUNDING_KEY] = manifest
	if state.duration > 1:
		var chain := StoryOperationDayChain.start(state, manifest)
		if chain == null:
			return _no("operation: invalid multiday opening")
		replay.setup[StoryOperationDayChain.KEY] = chain.write()
	var runner := _open(state, replay, db, generation)
	if runner == null:
		return _no("operation: C++ did not admit the battle")
	_adopt(binding, run_id, slot_id, state, replay, runner)
	return true


## The map owns the reservation. Its private tactical projection is exact; legacy
## per-scene openings and unknown local credits are never strategic income.
func begin_funded(
	request: StoryOperationRequest,
	prepared: CampaignState,
	db: GameDB,
	generation: int,
	run_id: String,
	slot_id: String,
	funding: Dictionary
) -> bool:
	return (
		_no("operation: funded launch requires a reserve")
		if funding.is_empty()
		else begin(request, prepared, db, generation, run_id, slot_id, funding)
	)


func queue(order: SimCommand) -> bool:
	if _phase != Phase.ACTIVE or order == null:
		return false
	var accepted := SimCommand.from_dict(order.to_dict())
	var paid_hire := not _funding.is_empty() and _is_hire(accepted)
	if paid_hire and _funded_hire_room <= 0:
		return _no("operation: no space for another permanent squad")
	if accepted == null or not _runner.queue_command(accepted):
		return false
	if paid_hire:
		_funded_hire_room -= 1
	_replay.record(accepted)
	return true


static func _is_hire(command: SimCommand) -> bool:
	return (
		command is AssaultPlayerCommand
		and (command as AssaultPlayerCommand).action == AssaultPlayerCommand.Action.HIRE
	)


func step(ticks: int) -> Array[SimEvent]:
	if _phase != Phase.ACTIVE or ticks <= 0:
		return []
	_runner.start(mini(ticks, MAX_STEP))
	var events := _runner.collect()
	if not _runner.live.stopped.is_empty():
		problem = _runner.live.stopped
	return events


## Only a completely untouched tactical launch can be withdrawn without a result.
func can_withdraw() -> bool:
	return (
		_phase == Phase.ACTIVE
		and not _runner.is_running()
		and (_chain == null or _chain.ticks() == 0)
		and not _replay.setup.has(Storage.RETRY_KEY)
		and world().tick == 0
		and _replay.commands.is_empty()
		and _runner.live.stopped.is_empty()
		and _runner.live.winner == SimWorld.NO_WINNER
	)


func cancel() -> StoryOperationCancellation:
	if not can_withdraw():
		return null
	var disposition := StoryOperationCancellation._issue(
		_run_id, _slot_id, _request, Proof.claim(world()), _origin
	)
	if disposition != null:
		_phase = Phase.CANCELLED
		_release()
	return disposition


## Stage a new immutable artifact, leaving the previous committed one available.
## The caller may then atomically commit this returned pointer with the strategic map.
func suspend() -> Dictionary:
	if (
		_phase != Phase.ACTIVE
		or _runner.is_running()
		or _runner.live.winner != SimWorld.NO_WINNER
		or not _runner.live.stopped.is_empty()
	):
		_no("operation: cannot checkpoint without a live unfinished owner")
		return {}
	var binding := Storage.stage(
		_run_id, _slot_id, _request, world(), _replay, CampaignCodec.encode(_state), _origin
	)
	if binding.is_empty():
		_no("operation: checkpoint could not be staged; recover committed slot before retrying")
		return {}
	_phase = Phase.SUSPENDED
	_release()
	problem = ""
	return binding


## Only the pointer from the authoritative strategic slot is passed here. A
## successful reconstruction does not consume it; a process exit can still recover it.
func resume(
	request: StoryOperationRequest,
	db: GameDB,
	generation: int,
	run_id: String,
	slot_id: String,
	pinned: Dictionary
) -> bool:
	var binding := _copy(request)
	var scope := Storage.slot_scope(run_id, slot_id)
	if not _can_resume(binding, run_id, slot_id) or not _slot_available(scope) or db == null:
		return _no("operation: invalid request or strategic slot already has a live owner")
	var save := Storage.restore_source(run_id, slot_id, binding, pinned)
	if save == null:
		return _no("operation: missing, stale or different checkpoint generation")
	var state := CampaignCodec.decode(save.campaign, db, true)
	if (
		not _supported(state, binding, db, save.replay.setup.has(FUNDING_KEY))
		or state.phase != CampaignState.Phase.ASSAULT
	):
		return _no("operation: checkpoint is not an active authored operation")
	var runner := _restore(state, save, db, generation)
	if runner == null or Storage.restore_source(run_id, slot_id, binding, pinned) == null:
		return _no("operation: exact C++ continuation failed")
	_adopt(binding, run_id, slot_id, state, save.replay, runner)
	_origin = {"generation": pinned["generation"], "fingerprint": pinned["fingerprint"]}
	return true


static func generation_path(
	run_id: String, slot_id: String, request: StoryOperationRequest, generation: String
) -> String:
	return Storage.path_of(run_id, slot_id, request, generation)


static func generation_binding(
	run_id: String, slot_id: String, request: StoryOperationRequest, generation: String
) -> Dictionary:
	return Storage.binding(run_id, slot_id, request, generation)


## Exact escrow/army proof associated with an authenticated saved generation.
## A normal one-day battle has no funded binding, even with the same request IDs.
static func funding_binding(
	run_id: String, slot_id: String, request: StoryOperationRequest, generation: String
) -> Dictionary:
	var pointer := Storage.binding(run_id, slot_id, request, generation)
	var save := Storage.restore_source(run_id, slot_id, request, pointer)
	return Returns.manifest(save.replay.setup.get(FUNDING_KEY)) if save != null else {}


## Strategic commit/recovery only. The caller must supply the real map pointer,
## or an empty generation when that map contains no active battle for this request.
static func prune_generations(
	run_id: String, slot_id: String, request: StoryOperationRequest, keep_generation: String
) -> Error:
	if not _slot_available(Storage.slot_scope(run_id, slot_id)):
		return ERR_BUSY
	return Storage.prune(run_id, slot_id, request, keep_generation)


## Once, after a genuine native verdict and the campaign's normal receipt application.
## There is no copied casualty, gold or strategic-time calculation here.
func take_result() -> StoryOperationResult:
	if _phase != Phase.ACTIVE or _runner.is_running() or not _runner.live.stopped.is_empty():
		return null
	if _chain != null:
		return _take_multiday_result()
	var winner := _runner.live.winner
	if winner not in [0, 1]:
		return null
	var field := world()
	var proof := Proof.claim(field)
	if field.tick < 1 or not StoryOperationResult.valid_proof(proof):
		_no("operation: invalid native outcome")
		return null
	var flow := CampaignFlow.new()
	flow.db = field.db
	flow.state = _state
	var ledger_before := _state.ledger.to_array()
	var transaction := _runner.live.transaction
	if not _state.story_assault or not _funding.is_empty():
		transaction.report_operation(_funding)
	if not flow.process(field, null, _runner.live):
		var detail := SiegeRefusal.text()
		_no("operation: the campaign did not accept the native receipt. " + detail)
		return null
	var ending := _ending(winner)
	var evidence: StoryOperationEvidence
	# Defense receipt observations count team 0 and its own stores. Assault uses
	# team 1 and a different field-camp ledger; do not mislabel either.
	if not _state.story_assault:
		evidence = transaction.operation_evidence()
		if evidence != null:
			evidence = evidence.with_wallet(ledger_before, _state)
		if evidence == null:
			_no("operation: the receipt's stock and ledger summary could not be reconciled")
	var origin := _origin.duplicate()
	if not _funding.is_empty():
		var facts := transaction.operation_return(ledger_before, _state)
		if facts == null:
			_phase = Phase.COMPLETE
			_release()
			_no("operation: funded ledger could not reconcile; result withheld")
			return null
		origin["strategic"] = facts
	var result := StoryOperationResult._issue(
		_run_id, _slot_id, _request, winner, ending, field.tick, proof, evidence, origin
	)
	_phase = Phase.COMPLETE
	_release()
	if result == null:
		_no("operation: invalid terminal disposition")
	return result


func _ending(winner: int) -> String:
	if not _state.story_assault:
		return _state.scene_end if winner == 0 else "lost"
	if _state.phase == CampaignState.Phase.VICTORY and winner == 1:
		return "won"
	if _state.phase == CampaignState.Phase.DEFEAT and winner == 0:
		return "lost"
	return ""


func _can_resume(binding: StoryOperationRequest, run_id: String, slot_id: String) -> bool:
	return (
		binding != null
		and (
			_phase == Phase.EMPTY
			or (
				_phase == Phase.SUSPENDED
				and _request.same_as(binding)
				and run_id == _run_id
				and slot_id == _slot_id
			)
		)
	)


static func _slot_available(scope: String) -> bool:
	if scope.is_empty():
		return false
	var owner: WeakRef = _owners.get(scope)
	if owner != null and owner.get_ref() != null:
		return false
	_owners.erase(scope)
	return true


func _adopt(
	request: StoryOperationRequest,
	run_id: String,
	slot_id: String,
	state: CampaignState,
	replay: Replay,
	runner: SimRunner
) -> void:
	_request = request
	_run_id = run_id
	_slot_id = slot_id
	_state = state
	_replay = replay
	_funding = Returns.manifest(replay.setup.get(FUNDING_KEY))
	_chain = StoryOperationDayChain.read(replay.setup.get(StoryOperationDayChain.KEY))
	if not _funding.is_empty():
		# Reserve IDs and permanent roster room before accepting a paid order;
		# even a dead hire consumes an ID. Restore the same cap from the journal.
		_funded_hire_room = mini(
			StrategicArmyRoster.MAX_SQUADS - state.roster.size(),
			StrategicArmyRoster.MAX_ID + 1 - state.next_id
		)
		for command: SimCommand in replay.commands:
			_funded_hire_room -= int(_is_hire(command))
	_runner = runner
	_owners[Storage.slot_scope(run_id, slot_id)] = weakref(self)
	_phase = Phase.ACTIVE
	problem = ""


func _release() -> void:
	var scope := Storage.slot_scope(_run_id, _slot_id)
	var owner: WeakRef = _owners.get(scope)
	if owner != null and owner.get_ref() == self:
		_owners.erase(scope)
	_runner = null
	_replay = null
	_state = null


func _no(message: String) -> bool:
	problem = message
	return false


static func _supported(
	state: CampaignState, binding: StoryOperationRequest, db: GameDB, funded := false
) -> bool:
	if (
		state == null
		or state.story_id != binding.mission_id
		or state.drill
		or state.ledger.is_trial()
		or state.day < 1
		or state.day > state.duration
	):
		return false
	if not state.story_assault:
		if state.duration > 1:
			if (
				not funded
				or SceneCalendar.terms(state, 1).is_empty()
				or SceneCalendar.terms(state, state.duration).is_empty()
			):
				return false
			for day: int in range(1, state.duration):
				var terms := SceneCalendar.terms(state, day)
				if not terms.is_empty() and terms.get("goal", "stand") != "stand":
					return false
		return not SceneCalendar.terms(state, state.day).is_empty()
	if state.duration != 1:
		return false
	var row: Dictionary = db.story.nodes.get(state.story_id, {})
	# Only the existing authored realized constructor. Legacy and future
	# topologies, inherited fronts and multiday operations stay out of scope.
	return (
		row.get(StoryCatalog.BATTLE_ROLE) == "assault"
		and row.has(StoryCatalog.WorldGeometry.KEY)
		and StoryCatalog.WorldGeometry.authored(row, db.siege, true)
		and row.has(ExpeditionDirector.AUTHORED_KEY)
		and state.expedition_front.is_empty()
	)


static func _open(state: CampaignState, replay: Replay, db: GameDB, generation: int) -> SimRunner:
	# The enclosing signed artifact binds these two bridge keys. They are not
	# mechanics, and must never be included in the realized proposal's digest.
	# Don't recompute or weaken the existing author's identity.
	var proposal := Replay.from_dict(replay.to_dict().duplicate(true), true)
	if proposal == null:
		return null
	proposal.setup.erase(Storage.REQUEST_KEY)
	proposal.setup.erase(Storage.SCOPE_KEY)
	proposal.setup.erase(Storage.RETRY_KEY)
	var manifest := Returns.manifest(proposal.setup.get(FUNDING_KEY))
	if proposal.setup.has(FUNDING_KEY) and manifest.is_empty():
		return null
	proposal.setup.erase(FUNDING_KEY)
	if state.duration > 1:
		var chain := StoryOperationDayChain.read(proposal.setup.get(StoryOperationDayChain.KEY))
		if (
			chain == null
			or chain.opening != manifest
			or not chain.active_matches(state)
			or not chain.authored_matches(state)
		):
			return null
		manifest = chain.day_manifest(state)
	elif proposal.setup.has(StoryOperationDayChain.KEY):
		return null
	proposal.setup.erase(StoryOperationDayChain.KEY)
	var field := BattleSetup.from_replay(db, proposal)
	if field.siege == null:
		return null
	if not manifest.is_empty() and not _funded_field(state, field, manifest):
		return null
	var runner := SimRunner.new(field, false)
	if state.story_assault:
		if field.assault_player == null or field.assault_player.director == null:
			return null
		return runner if runner.begin_assault(state, generation) else null
	if field.siege.scripted == null:
		return null
	return runner if runner.begin_defense(state, generation) else null


## Mutate only the cloned preparations. No replacement funding calls the existing
## legacy expedition fund. Respect tactical admission/stock caps, never clamp silently.
static func _fund_preparations(
	state: CampaignState, request: StoryOperationRequest, db: GameDB, funding: Dictionary
) -> Dictionary:
	var roster: StrategicArmyRoster = funding.get("roster") as StrategicArmyRoster
	if (
		funding.size() != 3 + int(funding.has("plan_digest"))
		or roster == null
		or roster.army_id() != request.army_id
	):
		return {}
	var raw := {
		"gold": funding.get("gold"),
		"powder": funding.get("powder"),
		"roster_digest": roster.digest_at(request.day)
	}
	if funding.has("plan_digest"):
		raw["plan_digest"] = funding["plan_digest"]
	var binding := Returns.manifest(raw)
	if binding.is_empty():
		return {}
	var gold: int = binding["gold"]
	var powder: int = binding["powder"]
	if (
		gold > state.gold_limit()
		or powder > state.powder_cap()
		or (state.story_assault and powder != 0)
		or not roster.project(state, db, request.day)
	):
		return {}
	# Positive expedition allocations can exceed the defense limit. Zero is a
	# legal carry opening but cannot be recorded as a legacy expedition grant.
	state.open_balance("expedition" if state.story_assault and gold > 0 else "carry", gold)
	state.powder = powder
	return binding if state.audit().is_empty() else {}


static func _funded_field(state: CampaignState, field: SimWorld, manifest: Dictionary) -> bool:
	if (
		state.gold != manifest["gold"]
		or state.powder != manifest["powder"]
		or field.supplies == null
		or Returns.deployment(state, field, true).is_empty()
	):
		return false
	if state.story_assault:
		return (
			state.powder == 0
			and field.assault_player != null
			and field.assault_player.starting_gold == state.gold
		)
	return field.supplies.starting_gold == state.gold and field.supplies.powder == state.powder


static func _restore(
	state: CampaignState, save: BattleSave, db: GameDB, generation: int
) -> SimRunner:
	var runner := _open(state, save.replay, db, generation)
	if runner == null:
		return null
	var orders := BattleWitness.taken_orders(save.replay)
	if not runner.live.restore(runner.world, save.tick, orders, save.checksum):
		return null
	return runner if runner.live.winner == SimWorld.NO_WINNER else null


static func _copy(request: StoryOperationRequest) -> StoryOperationRequest:
	return StoryOperationRequest.read(request.write()) if request != null else null


## Borrow the actual admitted owner; the scene must not create another simulation.
func presentation_runner() -> SimRunner:
	return _runner


func presentation_state() -> CampaignState:
	return _state


func presentation_replay() -> Replay:
	return _replay


func enable_presentation() -> bool:
	if _phase != Phase.ACTIVE or _runner.is_running():
		return false
	_runner._threaded = true
	return _runner.live.display != null or _runner.live.enable_display(world())


func abandon_to_committed() -> bool:
	if _phase != Phase.ACTIVE or _origin.is_empty() or _runner.is_running():
		return false
	_phase = Phase.SUSPENDED
	_release()
	return true


func opening_preparations() -> String:
	if _phase != Phase.ACTIVE or _runner.is_running():
		return ""
	var text := CampaignCodec.encode(_state)
	var clone := CampaignCodec.decode(text, world().db, true)
	if clone == null:
		return ""
	clone.phase = CampaignState.Phase.MORNING
	var morning := CampaignCodec.encode(clone)
	if not CampaignBattle.begin(clone, false) or CampaignCodec.encode(clone) != text:
		return ""
	return morning


func local_day() -> int:
	return _state.day if _state != null else 0


func has_next_day() -> bool:
	return (
		_phase == Phase.ACTIVE
		and _chain != null
		and _state.day < _state.duration
		and not _runner.is_running()
		and _runner.live.stopped.is_empty()
		and _runner.live.winner == 0
	)


## The previous generation stays committed until the outer map commits the
## next active native checkpoint. A failed transition can only recover that pin.
func advance_day(generation: int) -> bool:
	if not has_next_day():
		return false
	var db := world().db
	var text := CampaignCodec.encode(_state)
	var tick := world().tick
	var proof := Proof.claim(world())
	var flow := CampaignFlow.new()
	flow.db = db
	flow.state = _state
	var facts := _receive_day(flow)
	if facts.is_empty() or _state.phase != CampaignState.Phase.NIGHT or _state.scene_end != "held":
		return _day_failed("operation: intermediate day receipt refused")
	if (
		not _chain.project_fit(
			_state, facts["squads"] as Array, facts.get("experience", []) as Array
		)
		or not _dawn(flow, facts["squads"] as Array, facts.get("experience", []) as Array)
	):
		return _day_failed("operation: cannot prepare next expedition day")
	var chain := _chain.completed_day(text, tick, proof, facts, _state)
	if chain == null:
		return _day_failed("operation: intermediate day journal refused")
	_chain = chain
	while SceneCalendar.quiet(_state):
		text = CampaignCodec.encode(_state)
		SceneCalendar.rest(_state)
		if not _dawn(flow, []):
			return _day_failed("operation: quiet dawn refused")
		chain = _chain.completed_day(text, 0, "", {}, _state)
		if chain == null:
			return _day_failed("operation: quiet day journal refused")
		_chain = chain
	var replay := CampaignBattle.scenario(_state, db)
	replay.setup[Storage.REQUEST_KEY] = _request.write()
	replay.setup[FUNDING_KEY] = _funding
	replay.setup[StoryOperationDayChain.KEY] = _chain.write()
	if _replay.setup.has(Storage.RETRY_KEY):
		replay.setup[Storage.RETRY_KEY] = _replay.setup[Storage.RETRY_KEY]
	var runner := _open(_state, replay, db, generation)
	if runner == null:
		return _day_failed("operation: next day's exact native admission refused")
	_adopt(_request, _run_id, _slot_id, _state, replay, runner)
	return true


func _dawn(flow: CampaignFlow, today: Array, xp: Array = []) -> bool:
	if not flow._advance(null) or _state.phase != CampaignState.Phase.MORNING:
		return false
	if not _chain.project_fit(_state, today, xp):
		return false
	return SceneCalendar.quiet(_state) or CampaignBattle.begin(_state, false)


func _receive_day(flow: CampaignFlow) -> Dictionary:
	var before := _state.ledger.to_array()
	var transaction := _runner.live.transaction
	transaction.report_operation(_chain.day_manifest(_state))
	if not flow.process(world(), null, _runner.live):
		return {}
	return transaction.operation_day_return(before, _state)


func _day_failed(message: String) -> bool:
	_phase = Phase.SUSPENDED
	_release()
	return _no(message)


func take_defeat() -> StoryOperationResult:
	if _phase != Phase.ACTIVE or _runner.is_running() or not _runner.live.stopped.is_empty():
		return null
	var player: int = 1 if _state.story_assault else 0
	if _runner.live.winner != 1 - player:
		return null
	return _take_multiday_result(true) if _chain != null else take_result()


func _take_multiday_result(allow_early := false) -> StoryOperationResult:
	var winner := _runner.live.winner
	if (
		winner not in [0, 1]
		or (_state.day != _state.duration and not (allow_early and winner == 1))
	):
		return null
	var text := CampaignCodec.encode(_state)
	var field := world()
	var proof := Proof.claim(field)
	var flow := CampaignFlow.new()
	flow.db = field.db
	flow.state = _state
	var facts := _receive_day(flow)
	var chain := (
		_chain.completed_day(text, field.tick, proof, facts, _state)
		if not facts.is_empty()
		else null
	)
	if chain == null:
		_day_failed("operation: final day journal refused")
		return null
	var result_facts := chain.finish(allow_early)
	var origin := _origin.duplicate()
	origin["strategic"] = result_facts
	var result: StoryOperationResult
	if result_facts != null:
		result = StoryOperationResult._issue(
			_run_id, _slot_id, _request, winner, _ending(winner), chain.ticks(), proof, null, origin
		)
	_phase = Phase.COMPLETE
	_release()
	return result


## Exact same admitted local opening, not chapter defaults. Only a validated
## pending defeat can authorize the pointer rollback at the map commit boundary.
static func stage_retry(
	run_id: String,
	slot_id: String,
	request: StoryOperationRequest,
	pinned: Dictionary,
	db: GameDB,
	generation: int
) -> Dictionary:
	if not _slot_available(Storage.slot_scope(run_id, slot_id)):
		return {}
	var save := Storage.restore_source(run_id, slot_id, request, pinned)
	if save == null:
		return {}
	var state := CampaignCodec.decode(save.campaign, db, true)
	var raw := save.replay.to_dict()
	raw["commands"] = []
	var setup: Dictionary = raw["setup"]
	setup[Storage.RETRY_KEY] = SquadCommand.read_int(setup.get(Storage.RETRY_KEY, 0)) + 1
	var replay := Replay.from_dict(raw, true)
	if state == null or replay == null:
		return {}
	var runner := _open(state, replay, db, generation)
	if runner == null:
		return {}
	return Storage.stage(
		run_id,
		slot_id,
		request,
		runner.world,
		replay,
		save.campaign,
		{"generation": pinned["generation"], "fingerprint": pinned["fingerprint"]}
	)
