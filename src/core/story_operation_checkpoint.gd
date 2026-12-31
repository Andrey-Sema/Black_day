class_name StoryOperationCheckpoint
extends RefCounted
## Immutable candidate storage only. The committed strategic slot, not this directory,
## chooses an authoritative generation. Never resume the newest file by enumeration.

const DIRECTORY := "user://story-operations"
const REQUEST_KEY := "story_operation_v1"
const SCOPE_KEY := "story_operation_checkpoint"
const RETRY_KEY := "story_operation_retry_v1"
const VERSION := 1
const SCENARIO := 0  # existing written defense type, separate storage namespace
const MAX_GENERATIONS := 2


static func slot_scope(run_id: String, slot_id: String) -> String:
	if not StoryCatalog.valid_id(run_id) or not StoryCatalog.valid_id(slot_id):
		return ""
	return DIRECTORY.path_join(run_id).path_join(slot_id)


static func path_of(
	run_id: String, slot_id: String, request: StoryOperationRequest, generation: String
) -> String:
	var scope := _operation_scope(run_id, slot_id, request)
	if scope.is_empty() or not _generation_valid(generation):
		return ""
	return scope.path_join(generation + ".json")


static func has_generations(
	run_id: String, slot_id: String, request: StoryOperationRequest
) -> bool:
	return not _generation_files(_operation_scope(run_id, slot_id, request)).is_empty()


static func stage(
	run_id: String,
	slot_id: String,
	request: StoryOperationRequest,
	world: SimWorld,
	replay: Replay,
	state_text: String,
	origin: Dictionary
) -> Dictionary:
	var out := _allocation(run_id, slot_id, request)
	if out.is_empty():
		return {}
	var source := Replay.from_dict(replay.to_dict().duplicate(true), true)
	if source == null or not source.journal_valid(world.tick):
		return {}
	var generation: String = out["generation"]
	var path: String = out["path"]
	source.setup[SCOPE_KEY] = _scope_row(run_id, slot_id, generation, origin)
	if BattleSave.write(world, source, SCENARIO, state_text, "", path, run_id) != OK:
		return {}
	return binding(run_id, slot_id, request, generation)


static func binding(
	run_id: String, slot_id: String, request: StoryOperationRequest, generation: String
) -> Dictionary:
	var path := path_of(run_id, slot_id, request, generation)
	var fingerprint := _fingerprint(path)
	var save := _bound_save(path, run_id, slot_id, request, generation)
	if save == null or fingerprint.is_empty() or fingerprint != _fingerprint(path):
		return {}
	return _describe(generation, fingerprint, save)


static func restore_source(
	run_id: String, slot_id: String, request: StoryOperationRequest, pinned: Dictionary
) -> BattleSave:
	if not _valid_binding(pinned):
		return null
	var generation: String = pinned["generation"]
	var path := path_of(run_id, slot_id, request, generation)
	var fingerprint := _fingerprint(path)
	var save := _bound_save(path, run_id, slot_id, request, generation)
	if save == null or not _matches(pinned, generation, fingerprint, save):
		return null
	return save if fingerprint == _fingerprint(path) else null


## Single writer per strategic slot. Called only with the last committed strategic
## map, after authenticating its referenced generation. It never picks a newer pointer.
static func prune(
	run_id: String, slot_id: String, request: StoryOperationRequest, keep_generation: String
) -> Error:
	var scope := _operation_scope(run_id, slot_id, request)
	if scope.is_empty():
		return ERR_INVALID_PARAMETER
	if (
		not keep_generation.is_empty()
		and binding(run_id, slot_id, request, keep_generation).is_empty()
	):
		return ERR_INVALID_DATA
	if not _exists(scope):
		return OK
	for filename: String in DirAccess.get_files_at(scope):
		var candidate := _generation_file(filename)
		if not candidate.is_empty() and candidate != keep_generation:
			var path := scope.path_join(filename)
			BattleSave.remove(path)
			if BattleSave.exists(path):
				return ERR_FILE_CANT_WRITE
		elif _stage_temporary(filename):
			var error := DirAccess.remove_absolute(
				ProjectSettings.globalize_path(scope.path_join(filename))
			)
			if error != OK:
				return error
	return OK


static func _allocation(
	run_id: String, slot_id: String, request: StoryOperationRequest
) -> Dictionary:
	var scope := _operation_scope(run_id, slot_id, request)
	if scope.is_empty():
		return {}
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(scope)) != OK:
		return {}
	if _generation_files(scope).size() >= MAX_GENERATIONS:
		return {}
	var generation := Crypto.new().generate_random_bytes(16).hex_encode()
	var path := path_of(run_id, slot_id, request, generation)
	if path.is_empty() or BattleSave.exists(path):
		return {}
	return {"generation": generation, "path": path}


static func _operation_scope(
	run_id: String, slot_id: String, request: StoryOperationRequest
) -> String:
	var scope := slot_scope(run_id, slot_id)
	if scope.is_empty() or request == null or not StoryCatalog.valid_id(request.operation_id):
		return ""
	return scope.path_join(request.operation_id)


static func _generation_valid(generation: String) -> bool:
	if generation.length() != 32:
		return false
	for character: String in generation:
		if not character in "0123456789abcdef":
			return false
	return true


static func _generation_file(filename: String) -> String:
	var generation := filename.get_basename()
	return generation if filename.ends_with(".json") and _generation_valid(generation) else ""


static func _generation_files(scope: String) -> PackedStringArray:
	var found := PackedStringArray()
	if not _exists(scope):
		return found
	for filename: String in DirAccess.get_files_at(scope):
		if not _generation_file(filename).is_empty():
			found.append(filename)
	return found


static func _exists(scope: String) -> bool:
	return (
		not scope.is_empty()
		and DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(scope))
	)


static func _stage_temporary(filename: String) -> bool:
	var parts := filename.split(".")
	if parts.size() != 4 or parts[1] != "json" or parts[3] != "tmp":
		return false
	return _generation_valid(parts[0]) and parts[2].is_valid_int() and int(parts[2]) > 0


static func _bound_save(
	path: String,
	run_id: String,
	slot_id: String,
	request: StoryOperationRequest,
	generation: String
) -> BattleSave:
	if path.is_empty() or request == null:
		return null
	var save := BattleSave.read(path)
	if (
		save == null
		or not save.latest
		or save.scenario != SCENARIO
		or save.profile_name != run_id
		or not StoryOperationResult.valid_proof(save.checksum)
	):
		return null
	var actual: Variant = save.replay.setup.get(SCOPE_KEY)
	if (
		not actual is Dictionary
		or not _matches_scope(actual as Dictionary, run_id, slot_id, generation)
	):
		return null
	var attempts := SquadCommand.read_int(save.replay.setup.get(RETRY_KEY, 0))
	if attempts < 0 or (save.replay.setup.has(RETRY_KEY) and attempts == 0):
		return null
	var bound := StoryOperationRequest.read(save.replay.setup.get(REQUEST_KEY))
	if not request.same_as(bound):
		return null
	if save.replay.setup.has(StoryOperationDayChain.KEY):
		var chain := _chain(save)
		if (
			chain == null
			or chain.local_day() > chain.duration
			or chain.active_digest() != save.campaign.sha256_text()
		):
			return null
		if (
			chain.opening
			!= StoryOperationReturnCapture.manifest(
				save.replay.setup.get("story_operation_funding_v1")
			)
		):
			return null
	return save


static func _scope_row(
	run_id: String, slot_id: String, generation: String, origin: Dictionary
) -> Dictionary:
	return {
		"version": VERSION,
		"run": run_id,
		"slot": slot_id,
		"generation": generation,
		"origin_generation": origin.get("generation", ""),
		"origin_fingerprint": origin.get("fingerprint", "")
	}


static func _matches_scope(
	row: Dictionary, run_id: String, slot_id: String, generation: String
) -> bool:
	return (
		row.size() == 6
		and SquadCommand.read_int(row.get("version")) == VERSION
		and row.get("run") == run_id
		and row.get("slot") == slot_id
		and row.get("generation") == generation
		and row.get("origin_generation") != generation
		and StoryOperationResult.valid_origin(
			row.get("origin_generation"), row.get("origin_fingerprint")
		)
	)


static func _valid_binding(pin: Dictionary) -> bool:
	return (
		pin.size() == 6
		and pin.get("generation") is String
		and _generation_valid(str(pin["generation"]))
		and pin.get("fingerprint") is String
		and str(pin["fingerprint"]).length() == 64
		and pin.get("proof") is String
		and StoryOperationResult.valid_proof(str(pin["proof"]))
		and SquadCommand.read_int(pin.get("tick")) >= 0
		and StoryOperationResult.valid_origin(
			pin.get("origin_generation"), pin.get("origin_fingerprint")
		)
	)


static func _matches(
	pin: Dictionary, generation: String, fingerprint: String, save: BattleSave
) -> bool:
	var scope: Dictionary = save.replay.setup[SCOPE_KEY]
	return (
		not fingerprint.is_empty()
		and pin["generation"] == generation
		and pin["fingerprint"] == fingerprint
		and pin["proof"] == save.checksum
		and SquadCommand.read_int(pin["tick"]) == _elapsed(save)
		and pin["origin_generation"] == scope["origin_generation"]
		and pin["origin_fingerprint"] == scope["origin_fingerprint"]
	)


static func _describe(generation: String, fingerprint: String, save: BattleSave) -> Dictionary:
	var scope: Dictionary = save.replay.setup[SCOPE_KEY]
	return {
		"generation": generation,
		"fingerprint": fingerprint,
		"tick": _elapsed(save),
		"proof": save.checksum,
		"origin_generation": scope["origin_generation"],
		"origin_fingerprint": scope["origin_fingerprint"],
	}


static func _fingerprint(path: String) -> String:
	if path.is_empty():
		return ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > BattleSave.MAX_BYTES:
		return ""
	var sha := HashingContext.new()
	if (
		sha.start(HashingContext.HASH_SHA256) != OK
		or sha.update(file.get_buffer(file.get_length())) != OK
	):
		return ""
	return sha.finish().hex_encode()


static func _chain(save: BattleSave) -> StoryOperationDayChain:
	return StoryOperationDayChain.read(save.replay.setup.get(StoryOperationDayChain.KEY))


static func _elapsed(save: BattleSave) -> int:
	var chain := _chain(save)
	return save.tick + (chain.ticks() if chain != null else 0)


static func binding_day(
	run_id: String, slot_id: String, request: StoryOperationRequest, pin: Dictionary
) -> int:
	var save := restore_source(run_id, slot_id, request, pin)
	if save == null:
		return 0
	var chain := _chain(save)
	return chain.local_day() if chain != null else 1


static func continues(
	run_id: String,
	slot_id: String,
	request: StoryOperationRequest,
	before: Dictionary,
	after: Dictionary
) -> bool:
	var previous := restore_source(run_id, slot_id, request, before)
	var following := restore_source(run_id, slot_id, request, after)
	if previous == null or following == null:
		return false
	if (
		SquadCommand.read_int(previous.replay.setup.get(RETRY_KEY, 0))
		!= SquadCommand.read_int(following.replay.setup.get(RETRY_KEY, 0))
	):
		return false
	var old := _chain(previous)
	var next := _chain(following)
	if old == null and next == null:
		return following.tick >= previous.tick
	if next == null or not next.continues(old):
		return false
	if next.local_day() == old.local_day():
		return following.tick >= previous.tick
	return next.days[old.days.size()]["ticks"] >= previous.tick


static func terminal_continues(
	run_id: String,
	slot_id: String,
	request: StoryOperationRequest,
	pin: Dictionary,
	result: StoryOperationResult
) -> bool:
	var previous := restore_source(run_id, slot_id, request, pin)
	if previous == null or result == null:
		return false
	var manifest := StoryOperationReturnCapture.manifest(
		previous.replay.setup.get("story_operation_funding_v1")
	)
	var plan := str(manifest.get("plan_digest", ""))
	if result.strategic == null:
		if not plan.is_empty():
			return false
	elif result.strategic.plan_digest() != plan:
		return false
	var chain := _chain(previous)
	if chain == null:
		return result.strategic == null or not result.strategic.multiday()
	return chain.receipt_prefix(result.strategic, previous.tick)


static func retry_continues(
	run_id: String,
	slot_id: String,
	request: StoryOperationRequest,
	before: Dictionary,
	after: Dictionary
) -> bool:
	var previous := restore_source(run_id, slot_id, request, before)
	var following := restore_source(run_id, slot_id, request, after)
	if (
		previous == null
		or following == null
		or following.tick != 0
		or not following.replay.commands.is_empty()
	):
		return false
	if (
		after.get("origin_generation") != before.get("generation")
		or after.get("origin_fingerprint") != before.get("fingerprint")
	):
		return false
	if following.campaign != previous.campaign:
		return false
	var old := previous.replay.to_dict()
	var fresh := following.replay.to_dict()
	old["commands"] = []
	var old_setup: Dictionary = old["setup"]
	var fresh_setup: Dictionary = fresh["setup"]
	old_setup.erase(SCOPE_KEY)
	fresh_setup.erase(SCOPE_KEY)
	var attempts := SquadCommand.read_int(old_setup.get(RETRY_KEY, 0))
	if SquadCommand.read_int(fresh_setup.get(RETRY_KEY, 0)) != attempts + 1:
		return false
	old_setup.erase(RETRY_KEY)
	fresh_setup.erase(RETRY_KEY)
	return old == fresh


static func can_cancel(
	run_id: String, slot_id: String, request: StoryOperationRequest, pin: Dictionary
) -> bool:
	var save := restore_source(run_id, slot_id, request, pin)
	return save != null and not save.replay.setup.has(RETRY_KEY)
