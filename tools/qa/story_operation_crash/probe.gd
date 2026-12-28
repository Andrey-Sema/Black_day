extends Node
## Process-kill fault injection for the real opt-in story map and native battle.

const Orders = preload("res://tools/qa/story_expansion/fixture_orders.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const AssaultFixture = preload("res://tools/qa/story_operation_assault/fixture.gd")
const FIXTURE := "res://tools/qa/story_expansion/scenario.json"
const RUN := "qa_immutable_recovery"
const SLOT := "operation"
const FIRST_TICK := 24
const SECOND_TICK := 40
const END_TICK := 60 * SimWorld.TICK_RATE
const ORACLE := "user://qa-operation-assault-oracle.json"

var db: GameDB
var map: StrategicRoadMap
var fixture: Dictionary
var _assault := false
var _oracle: Dictionary = {}
var _uncommitted_battle: StoryOperationBattle
var _uncommitted_map: StoryStrategicSnapshot


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--assault" in args:
		_assault = true
		args.remove_at(args.find("--assault"))
	if args.is_empty() or not _start_inputs(args[0]):
		_done(false)
		return
	var mode := args[0]
	if mode == "prepare":
		_done(_prepare())
		return
	var snapshot := StoryCampaignCheckpoint.load_strategic_slot(RUN, SLOT, map)
	if snapshot == null:
		_done(false)
		return
	_dispatch(mode, args, snapshot)


func _dispatch(mode: String, args: PackedStringArray, snapshot: StoryStrategicSnapshot) -> void:
	match mode:
		"audit":
			_done(_audit(snapshot))
		"kill_after_resume", "kill_after_stage":
			if not _before_interrupt(mode, snapshot):
				_done(false)
		"inspect":
			_done(_inspect(snapshot, args[1] if args.size() == 2 else ""))
		"reject_candidate":
			_done(_reject_candidate(snapshot, args[1] if args.size() == 2 else ""))
		"advance":
			_done(_advance(snapshot, args[1] if args.size() == 2 else ""))
		"kill_before_result_commit":
			if not _settle(snapshot, true):
				_done(false)
		"finish":
			_done(_settle(snapshot, false))
		_:
			_done(false)


func _start_inputs(mode: String) -> bool:
	var raw: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(FIXTURE))
	if not raw is Dictionary:
		return false
	fixture = raw
	map = StrategicRoadMap.read(fixture.get("road_map"))
	if _assault:
		return _assault_inputs(mode)
	db = GameDB.load_default(SimWorld.TICK_RATE)
	db.story = StoryCatalog.parse(
		FileAccess.get_file_as_string(StoryCatalog.PATH),
		db,
		JSON.stringify(fixture.get("operation_catalog"))
	)
	return map != null and db.story.errors.is_empty() and NativeBridge.available()


func _assault_inputs(mode: String) -> bool:
	if map == null or not NativeBridge.available():
		return false
	db = AssaultFixture.load_db()
	if not db.story.errors.is_empty():
		return false
	for march: Dictionary in fixture["marches"]:
		if march.has("mission") and not str(march["mission"]).is_empty():
			march["mission"] = AssaultFixture.ID
	if mode == "prepare":
		_oracle = AssaultFixture.native_oracle(db, true)
		if _oracle.is_empty() or _oracle.get("winner") != 1:
			return false
		return CampaignFile.write_checkpoint(JSON.stringify(_oracle), ORACLE) == OK
	var raw: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(ORACLE))
	_oracle = raw as Dictionary if raw is Dictionary else {}
	return not _oracle.is_empty() and DataConvert.to_int(_oracle.get("winner", -1)) == 1


func _terminal_tick() -> int:
	return DataConvert.to_int(_oracle["ticks"]) if _assault else END_TICK


func _journal() -> Array[SimCommand]:
	var empty: Array[SimCommand] = []
	return AssaultFixture.orders(_oracle) if _assault else empty


func _advance_to(battle: StoryOperationBattle, tick: int) -> bool:
	return AssaultFixture.play_until(battle, _journal(), tick)


func _prepare() -> bool:
	var armies: Dictionary = fixture["armies"]
	var turn := StrategicTurn.start(map, armies)
	if turn == null or not Orders.plan_week(turn, fixture) or turn.finish_week() <= 0:
		return false
	var narrative := StoryCampaignState.new()
	var raw := turn.pending_operation()
	raw["version"] = StoryOperationRequest.VERSION
	var request := StoryOperationRequest.read(raw)
	if request == null or not _commit(StoryStrategicSnapshot.capture(RUN, narrative, turn, SLOT)):
		return false
	var battle := _launch(request)
	if battle == null:
		return false
	var pinned := battle.suspend()
	var saved := StoryStrategicSnapshot.capture(RUN, narrative, turn, SLOT, null, pinned)
	if pinned.is_empty() or not _commit(saved):
		return false
	_print_pointer("PREPARED", saved)
	return true


func _launch(request: StoryOperationRequest) -> StoryOperationBattle:
	var battle := StoryOperationBattle.new()
	var state := (
		AssaultFixture.prepare(db)
		if _assault
		else StoryProfile.new().prepare(db, request.mission_id)
	)
	if not battle.begin(request, state, db, 1, RUN, SLOT):
		push_error(battle.problem)
		return null
	if not _assault:
		var world := battle.world()
		var goal := world.siege.fortress.yard.get_center()
		if not battle.queue(MoveCommand.create(1, PackedInt32Array([world.squads[0].id]), goal)):
			return null
	return battle if _advance_to(battle, FIRST_TICK) else null


func _before_interrupt(mode: String, snapshot: StoryStrategicSnapshot) -> bool:
	var battle := _open(snapshot, FIRST_TICK)
	if battle == null:
		return false
	if not _advance_to(battle, FIRST_TICK + 9):
		return false
	if mode == "kill_after_resume":
		_uncommitted_battle = battle
		print(
			"CRASH_READY after_resume pid=", OS.get_process_id(), " advanced=", battle.world().tick
		)
		return true
	var candidate := battle.suspend()
	if candidate.is_empty():
		push_error(battle.problem)
		return false
	print(
		"CRASH_READY after_stage pid=",
		OS.get_process_id(),
		" generation=",
		candidate["generation"],
		" tick=",
		candidate["tick"]
	)
	# The shell kills this process while the old map on disk still points at t24.
	return true


func _inspect(snapshot: StoryStrategicSnapshot, candidate: String) -> bool:
	var battle := _open(snapshot, FIRST_TICK)
	if battle == null:
		return false
	if not candidate.is_empty() and _binding(snapshot, candidate).get("tick") != FIRST_TICK + 9:
		return false
	_print_pointer("RECOVERED", snapshot)
	return true


func _reject_candidate(snapshot: StoryStrategicSnapshot, abandoned: String) -> bool:
	var pinned := _binding(snapshot, abandoned)
	var request := snapshot.active_request
	if pinned.is_empty() or request == null or snapshot.active_generation == abandoned:
		return false
	var battle := StoryOperationBattle.new()
	if not battle.resume(request, db, 3, RUN, SLOT, pinned):
		return false
	var result := _play_out(battle)
	if (
		result == null
		or result.origin_generation != abandoned
		or not result.matches(RUN, SLOT, request)
		or not snapshot.turn.resolve_operation(result, RUN, SLOT)
	):
		return false
	var proposal := StoryStrategicSnapshot.capture(RUN, snapshot.story, snapshot.turn, SLOT, result)
	if (
		proposal == null
		or StoryCampaignCheckpoint.save_strategic_slot(RUN, SLOT, proposal) != ERR_INVALID_DATA
	):
		return false
	var old := StoryCampaignCheckpoint.load_strategic_slot(RUN, SLOT, map)
	if old == null or old.active_binding() != snapshot.active_binding():
		return false
	print("REJECTED authentic receipt from uncommitted generation; durable pointer unchanged")
	return true


func _advance(snapshot: StoryStrategicSnapshot, abandoned: String) -> bool:
	if (
		abandoned.is_empty()
		or snapshot.active_request == null
		or _binding(snapshot, abandoned).is_empty()
		or StoryCampaignCheckpoint.recover_strategic_slot(RUN, SLOT, map) != OK
		or not _binding(snapshot, abandoned).is_empty()
	):
		return false
	var battle := _open(snapshot, FIRST_TICK)
	if battle == null:
		return false
	if not _advance_to(battle, SECOND_TICK):
		return false
	var pinned := battle.suspend()
	var next := StoryStrategicSnapshot.capture(
		RUN, snapshot.story, snapshot.turn, SLOT, null, pinned
	)
	if pinned.is_empty() or not _commit(next):
		return false
	if not _binding(snapshot, snapshot.active_generation).is_empty():
		return false
	_print_pointer("ADVANCED", next)
	return true


func _settle(snapshot: StoryStrategicSnapshot, do_not_commit: bool) -> bool:
	var battle := _open(snapshot, SECOND_TICK)
	if battle == null:
		return false
	var result := _play_out(battle)
	if (
		result == null
		or not result.matches(RUN, SLOT, snapshot.active_request)
		or not result.succeeded()
		or result.ticks != _terminal_tick()
		or result.ending != ("won" if _assault else "held")
		or (_assault and result.proof != _oracle["proof"])
		or not snapshot.turn.resolve_operation(result, RUN, SLOT)
		or snapshot.turn.resolve_operation(result, RUN, SLOT)
		or not snapshot.story.set_fact("recovered_result", true)
	):
		return false
	print("TERMINAL_RECEIPT ", JSON.stringify(result.write()))
	var done := StoryStrategicSnapshot.capture(RUN, snapshot.story, snapshot.turn, SLOT, result)
	if do_not_commit:
		_uncommitted_map = done
		if done == null:
			return false
		print("CRASH_READY before_result_commit pid=", OS.get_process_id(), " tick=", result.ticks)
		return true
	if (
		not _commit(done)
		or not _binding(snapshot, snapshot.active_generation).is_empty()
		or snapshot.turn.continue_week() <= 0
	):
		return false
	var continued := StoryStrategicSnapshot.capture(
		RUN, snapshot.story, snapshot.turn, SLOT, result
	)
	return _commit(continued)


func _play_out(battle: StoryOperationBattle) -> StoryOperationResult:
	if not _advance_to(battle, _terminal_tick()):
		return null
	return battle.take_result()


func _audit(snapshot: StoryStrategicSnapshot) -> bool:
	var result := snapshot.receipt
	if (
		result == null
		or snapshot.active_request != null
		or not snapshot.turn.pending_operation().is_empty()
		or snapshot.turn.last_disposition() != "result"
		or not result.matches(RUN, SLOT, result.request)
		or snapshot.turn.resolve_operation(result, RUN, SLOT)
		or snapshot.turn.minute() != StrategicTurn.WEEK_MINUTES
		or not snapshot.story.fact("recovered_result")
	):
		return false
	print("AUDITED once_only minute=", snapshot.turn.minute(), " terminal_tick=", result.ticks)
	return true


func _open(snapshot: StoryStrategicSnapshot, expected_tick: int) -> StoryOperationBattle:
	if snapshot.active_request == null or snapshot.active_tick != expected_tick:
		return null
	var pinned := snapshot.active_binding()
	var battle := StoryOperationBattle.new()
	if not battle.resume(snapshot.active_request, db, 2, RUN, SLOT, pinned):
		push_error(battle.problem)
		return null
	if (
		battle.world().cpp_ticks != expected_tick
		or Proof.claim(battle.world()) != snapshot.active_proof
	):
		return null
	return battle


static func _binding(snapshot: StoryStrategicSnapshot, generation: String) -> Dictionary:
	return StoryOperationBattle.generation_binding(RUN, SLOT, snapshot.active_request, generation)


static func _commit(snapshot: StoryStrategicSnapshot) -> bool:
	return (
		snapshot != null and StoryCampaignCheckpoint.save_strategic_slot(RUN, SLOT, snapshot) == OK
	)


static func _print_pointer(label: String, snapshot: StoryStrategicSnapshot) -> void:
	print(
		label,
		" tick=",
		snapshot.active_tick,
		" generation=",
		snapshot.active_generation,
		" fingerprint=",
		snapshot.active_digest,
		" proof=",
		snapshot.active_proof
	)


func _done(ok: bool) -> void:
	if not ok:
		push_error("story-operation crash probe failed: " + str(OS.get_cmdline_user_args()))
	get_tree().quit(0 if ok else 1)
