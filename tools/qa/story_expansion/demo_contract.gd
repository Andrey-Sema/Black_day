extends Node
## Shared authored story test contract. Pure report and proof checks; funded subclass owns map.
## The shell driver runs this with scratch saves and compares continuous to fresh-process resume.

const Orders = preload("res://tools/qa/story_expansion/fixture_orders.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const FIXTURE := "res://tools/qa/story_expansion/scenario.json"
const PROFILE := "qa_story_expansion"
const SLOT := "demo_manual"
const ACTOR := "dispatch_officer"
const OTHER := "other_officer"
const GUARDS := "qa_guards"
const SCOUTS := "qa_scouts"
const MISSION := "story_demo_hold"
const START_BATTLE_AT := 5040
const END_WEEK_AT := 10080
const SAVED_TICK := 24
const END_TICK := 60 * SimWorld.TICK_RATE

var db: GameDB
var roads: StrategicRoadMap
var events: StoryEventCatalog
var fixture: Dictionary = {}


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not _require(
		args.size() == 1 and args[0] in ["continuous", "prepare", "resume", "audit"],
		"select continuous, prepare, resume, or audit"
	):
		get_tree().quit(2)
		return
	var mode := args[0]
	get_tree().quit(0 if _start_inputs() and _execute(mode) else 1)


func _execute(mode: String) -> bool:
	match mode:
		"audit":
			return _audit_final_slot()
		"resume":
			return _resume_operation()
		_:
			return _launch_operation(mode == "prepare")


func _issue_movement(operation: StoryOperationBattle) -> bool:
	var world := operation.world()
	if not _require(not world.squads.is_empty(), "the campaign prepared a real squad"):
		return false
	var goal := world.siege.fortress.yard.get_center()
	var move := MoveCommand.create(1, PackedInt32Array([world.squads[0].id]), goal)
	return _require(operation.queue(move), "the real C++ owner accepts a movement command")


func _play_to_result(
	operation: StoryOperationBattle,
	request: StoryOperationRequest,
	origin: String,
	fingerprint: String
) -> StoryOperationResult:
	var world := operation.world()
	if not _require(world != null, "native operation exposes its battle"):
		return null
	while world.tick < END_TICK and world.get_winner() == SimWorld.NO_WINNER:
		var old_tick := world.cpp_ticks
		operation.step(mini(100, END_TICK - world.tick))
		if not _require(
			world.cpp_ticks > old_tick and world.cpp_ticks == world.tick,
			"native operation tick advances without fallback: %s" % operation.problem
		):
			return null
	var terminal_proof := Proof.claim(world)
	var result := operation.take_result()
	if not _require(result != null, "the real operation returns a terminal proof"):
		return null
	if not _require(
		(
			result.matches(PROFILE, SLOT, request)
			and result.origin_generation == origin
			and result.origin_fingerprint == fingerprint
			and result.ticks == END_TICK
			and result.winner == 0
			and result.ending == "held"
			and result.proof == terminal_proof
			and operation.take_result() == null
		),
		"the signed receipt binds its request, source generation and actual native result only once"
	):
		return null
	return result


func _comparison_receipt(receipt: StoryOperationResult) -> Dictionary:
	return {
		"request": receipt.request.write(),
		"winner": receipt.winner,
		"ending": receipt.ending,
		"ticks": receipt.ticks,
		"proof": receipt.proof,
		"evidence": receipt.evidence.write() if receipt.evidence != null else {},
	}


func _start_inputs() -> bool:
	if not _require(NativeBridge.enabled and NativeBridge.available(), "the C++ owner is required"):
		return false
	var raw: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(FIXTURE))
	if not _require(raw is Dictionary, "the synthetic fixture parses"):
		return false
	fixture = raw
	roads = StrategicRoadMap.read(fixture.get("road_map"))
	events = StoryEventCatalog.parse(JSON.stringify(fixture.get("event_catalog")))
	if not _require(roads != null and events.errors.is_empty(), "the map and events are valid"):
		return false
	db = GameDB.load_default(SimWorld.TICK_RATE)
	# Load one synthetic defense as stand-alone opening content without adding an act or route.
	db.story = StoryCatalog.parse(
		FileAccess.get_file_as_string(StoryCatalog.PATH),
		db,
		JSON.stringify(fixture["operation_catalog"])
	)
	return _require(
		db.story.errors.is_empty() and db.story.prologue == [MISSION],
		"the real story loader accepts the mission"
	)


func _preview_matches(routes: Array[Dictionary]) -> bool:
	if routes.size() != 2:
		return false
	var first: Dictionary = routes[0]["preview"]
	var other: Dictionary = routes[1]["preview"]
	return (
		first.get("route") == PackedStringArray(["qa_camp", "qa_ford"])
		and first.get("minutes") == START_BATTLE_AT
		and DataConvert.to_bool(first.get("within_budget"))
		and other.get("route") == PackedStringArray(["qa_hamlet", "qa_refuge"])
		and other.get("minutes") == 6000
		and DataConvert.to_bool(other.get("within_budget"))
	)


func _read_report(day: int) -> StoryCampaignState:
	var state := StoryCampaignState.new()
	var context := StoryEventRules.Context.new("dawn", ACTOR, day)
	var result := StoryEventRules.resolve(
		events, state, context, "read_route_report", "accept_report"
	)
	if not _accepted(result, "the author's report is offered at the arrival day"):
		return null
	var candidate := result.candidate
	if (
		not _verified_report(candidate)
		or not _require(
			not state.knows(ACTOR, "route_report"),
			"resolving a choice leaves the old state untouched"
		)
	):
		return null
	return candidate


func _verified_report(state: StoryCampaignState) -> bool:
	var memory := state.memory(ACTOR, "dispatch_received") if state != null else {}
	return _require(
		(
			state != null
			and state.choice_for("read_route_report") == "accept_report"
			and state.knows(ACTOR, "route_report")
			and not state.knows(OTHER, "route_report")
			and not state.has_fact("route_report")
			and str(memory.get("event")) == "read_route_report"
			and str(memory.get("context")) == "qa_ford"
			and DataConvert.to_int(memory.get("day"), -1) == 4
			and state.memories_of(OTHER).is_empty()
		),
		"knowledge remains personal, and is not a fact about the world"
	)


func _follow_up(state: StoryCampaignState, day: int) -> StoryCampaignState:
	if (
		not _verified_report(state)
		or not _require(
			state.set_fact("held_fixture", true), "record the verified tactical outcome"
		)
	):
		return null
	var own_context := StoryEventRules.Context.new("operation_report", ACTOR, day)
	var other_context := StoryEventRules.Context.new("operation_report", OTHER, day)
	if not _require(
		(
			(
				StoryEventRules.available(events, state, own_context)
				== PackedStringArray(["follow_up"])
			)
			and StoryEventRules.available(events, state, other_context).is_empty()
		),
		"the same victory does not reveal the report to the other officer"
	):
		return null
	var denied := StoryEventRules.resolve(
		events, state, other_context, "other_follow_up", "claim_report"
	)
	if not _require(
		denied.status == StoryEventRules.Status.EVENT_UNAVAILABLE and denied.candidate == null,
		"an uninformed officer cannot force a hidden choice"
	):
		return null
	var result := StoryEventRules.resolve(events, state, own_context, "follow_up", "open_followup")
	if not _accepted(result, "the informed officer makes a consequential choice"):
		return null
	var repeated := StoryEventRules.resolve(
		events, result.candidate, own_context, "follow_up", "open_followup"
	)
	if not _require(
		(
			result.candidate.fact("followup_open")
			and repeated.status == StoryEventRules.Status.EVENT_UNAVAILABLE
		),
		"the same decision cannot be applied twice"
	):
		return null
	return result.candidate


func _accepted(result: StoryEventRules.Resolution, description: String) -> bool:
	return _require(
		result.status == StoryEventRules.Status.ACCEPTED and result.candidate != null, description
	)


func _require(ok: bool, description: String) -> bool:
	if not ok:
		printerr("STORY_EXPANSION_FAILED: " + description)
	return ok


func _save_checkpoint(snapshot: StoryStrategicSnapshot) -> bool:
	return _require(
		(
			snapshot != null
			and snapshot.estate != null
			and StoryCampaignCheckpoint.save_strategic_slot(PROFILE, SLOT, snapshot) == OK
		),
		"save the integrated story/turn/operation checkpoint"
	)


func _npc_order_once(turn: StrategicTurn) -> bool:
	return turn.order_receipts() == [{"id": "scouts_report", "minute": 7000, "status": "accepted"}]


func _audit_final_slot() -> bool:
	var snapshot := StoryCampaignCheckpoint.load_strategic_slot(PROFILE, SLOT, roads)
	if not _require(
		(
			snapshot != null
			and snapshot.estate != null
			and snapshot.receipt != null
			and snapshot.active_request == null
		),
		"the completed turn, narrative state and receipt all reopen"
	):
		return false
	var request := snapshot.receipt.request
	var context := StoryEventRules.Context.new("operation_report", ACTOR, request.day)
	if (
		not _verified_report(snapshot.story)
		or not _require(
			(
				snapshot.turn.minute() == END_WEEK_AT
				and _npc_order_once(snapshot.turn)
				and not snapshot.turn.resolve_operation(snapshot.receipt, PROFILE, SLOT)
				and snapshot.story.choice_for("follow_up") == "open_followup"
				and StoryEventRules.available(events, snapshot.story, context).is_empty()
			),
			"neither the operation nor the choice can be repeated after a fresh restart"
		)
	):
		return false
	if not _require(
		StoryCampaignCheckpoint.recover_strategic_slot(PROFILE, SLOT, roads) == OK,
		"cold recovery is also safe after a completed receipt"
	):
		return false
	print("STORY_EXPANSION_AUDIT: receipt and narrative choice survived a fresh restart")
	return true


func _open_operation(request: StoryOperationRequest, pinned: Dictionary) -> StoryOperationBattle:
	var operation := StoryOperationBattle.new()
	if not _require(
		not pinned.is_empty() and operation.resume(request, db, 2, PROFILE, SLOT, pinned),
		"resume exact funded native generation: %s" % operation.problem
	):
		return null
	return operation


## Implemented by the authored funded probe; the contract itself is not a scene.
func _launch_operation(_suspend: bool) -> bool:
	return false


func _resume_operation() -> bool:
	return false
