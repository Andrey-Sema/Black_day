extends "res://tools/qa/strategic_campaign/probe.gd"
## P7: the old bare-map three-cut fault injection, now using a real funded
## map and the exact existing tactical-owner and resource-transaction paths.
## Inherit the fixture's admission, native player policy and finance checks.

const Store = preload("res://src/core/story_campaign_checkpoint.gd")
const ORPHAN_TICK := 33
const COMMIT_TICK := 40

var _uncommitted_owner: StoryOperationBattle
var _uncommitted_map: StoryStrategicSnapshot


func _dispatch(mode: String, orphan: String) -> bool:
	match mode:
		"kill_after_resume", "kill_after_stage":
			return _before_interrupt(mode)
		"inspect":
			return _inspect_pointer(orphan)
		"reject_candidate":
			return _reject_orphan_result(orphan)
		"advance":
			return _advance_commit(orphan)
		"kill_before_result_commit", "finish":
			return _terminal(mode == "kill_before_result_commit")
	return super._dispatch(mode, orphan)


func _before_interrupt(mode: String) -> bool:
	var saved := _load()
	var battle := _resume(saved)
	if battle == null or not _step_to(battle, ORPHAN_TICK):
		return false
	_paused_for_fault = true
	if mode == "kill_after_resume":
		_uncommitted_owner = battle
		print("FUNDED_CRASH_READY after_resume pid=%d tick=%d" % [OS.get_process_id(), ORPHAN_TICK])
		return true
	var pin := battle.suspend()
	_uncommitted_map = Tx.checkpoint(saved, pin)
	if _uncommitted_map == null or _uncommitted_map.active_tick != ORPHAN_TICK:
		_paused_for_fault = false
		return _check(false, "staging a detached funded continuation must succeed")
	print(
		(
			"FUNDED_CRASH_READY after_stage pid=%d generation=%s tick=%d"
			% [OS.get_process_id(), _uncommitted_map.active_generation, ORPHAN_TICK]
		)
	)
	return true


func _inspect_pointer(orphan: String) -> bool:
	var saved := _load()
	var battle := _resume(saved)
	if battle == null:
		return false
	if not orphan.is_empty():
		if not _check(
			(
				DataConvert.to_int(_generation(saved, orphan).get("tick")) == ORPHAN_TICK
				and saved.active_generation != orphan
			),
			"candidate exists but old funded pointer remains the only authority"
		):
			return false
	_print_pointer("FUNDED_RECOVERED", saved)
	return true


func _reject_orphan_result(orphan: String) -> bool:
	var saved := _load()
	if saved == null or saved.active_request == null or orphan == saved.active_generation:
		return false
	var before := _bytes()
	var pin := _generation(saved, orphan)
	if pin.get("tick") != ORPHAN_TICK:
		return false
	# This candidate is a legitimate detached next snapshot, just not committed.
	var hypothetical := Tx.checkpoint(saved, pin)
	var battle := _resume(hypothetical, ORPHAN_TICK)
	if battle == null:
		return false
	var result := _play(battle, _assault)
	if not _genuine(hypothetical, result):
		return false
	var proposal := Tx.settle(hypothetical, result)
	var rejected := Store.save_strategic_slot(saved.run_id, saved.slot_id, proposal)
	var readback := _load()
	if not _check(
		(
			proposal != null
			and _finance_matches(hypothetical, proposal, result)
			and Tx.settle(saved, result) == null
			and rejected == ERR_INVALID_DATA
			and _bytes() == before
			and readback != null
			and readback.active_binding() == saved.active_binding()
			and readback.estate.treasury.write() == saved.estate.treasury.write()
		),
		"authentic orphan receipt cannot replace the durable map or pay escrow"
	):
		return false
	print("FUNDED_REJECTED exact authentic orphan origin, unchanged map and treasury")
	return true


func _advance_commit(orphan: String) -> bool:
	var saved := _load()
	if saved == null or saved.active_request == null or _generation(saved, orphan).is_empty():
		return false
	var before := _bytes()
	if not _check(
		(
			Store.recover_strategic_slot(saved.run_id, saved.slot_id, _map) == OK
			and _generation(saved, orphan).is_empty()
			and not _generation(saved, saved.active_generation).is_empty()
			and _bytes() == before
		),
		"prune only uncommitted generation, no strategic rewrite"
	):
		return false
	var battle := _resume(saved)
	if battle == null or not _step_to(battle, COMMIT_TICK):
		return false
	var next := Tx.checkpoint(saved, battle.suspend())
	if not _commit(next):
		return false
	var actual := _load()
	if not _check(
		(
			actual != null
			and actual.active_tick == COMMIT_TICK
			and actual.active_binding() == next.active_binding()
			and _generation(actual, saved.active_generation).is_empty()
			and actual.estate.treasury.write() == saved.estate.treasury.write()
			and actual.turn.write() == saved.turn.write()
		),
		"only the new signed generation changes, escrow and calendar intact"
	):
		return false
	_print_pointer("FUNDED_ADVANCED", actual)
	return true


func _terminal(interrupt: bool) -> bool:
	var saved := _load()
	var battle := _resume(saved, COMMIT_TICK)
	if battle == null:
		return false
	var before := _bytes()
	var result := _play(battle, _assault)
	if not _genuine(saved, result):
		return false
	var candidate := Tx.settle(saved, result)
	if not _check(
		candidate != null and _finance_matches(saved, candidate, result) and _bytes() == before,
		"funded result detached, credits not committed"
	):
		return false
	print("FUNDED_TERMINAL_RECEIPT ", JSON.stringify(result.write()))
	if interrupt:
		_uncommitted_map = candidate
		_paused_for_fault = true
		print(
			"FUNDED_CRASH_READY before_result pid=%d tick=%d" % [OS.get_process_id(), result.ticks]
		)
		return true
	return _terminal_commit(saved, candidate, result)


func _terminal_commit(
	saved: StoryStrategicSnapshot, candidate: StoryStrategicSnapshot, result: StoryOperationResult
) -> bool:
	if not _commit(candidate) or not _reject_duplicate(candidate, result):
		return false
	var actual := _load()
	if not _check(
		(
			actual != null
			and actual.receipt != null
			and actual.receipt.write() == result.write()
			and actual.estate.treasury.active_count() == 0
			and _generation_for_last(actual, saved.active_generation).is_empty()
		),
		"terminal receipt durable, escrow settled once, old generation pruned"
	):
		return false
	return _visible("FUNDED_SETTLED", actual)


func _generation_for_last(snapshot: StoryStrategicSnapshot, generation: String) -> Dictionary:
	return StoryOperationBattle.generation_binding(
		snapshot.run_id, snapshot.slot_id, snapshot.last_request(), generation
	)


func _genuine(snapshot: StoryStrategicSnapshot, result: StoryOperationResult) -> bool:
	return _check(
		(
			result != null
			and result.succeeded()
			and result.player_team() == (1 if _assault else 0)
			and result.matches(snapshot.run_id, snapshot.slot_id, snapshot.active_request)
			and result.origin_generation == snapshot.active_generation
			and result.origin_fingerprint == snapshot.active_digest
			and not result.funding_evidence().is_empty()
		),
		"exact funded signed result from the resumed native origin"
	)


func _step_to(battle: StoryOperationBattle, tick: int) -> bool:
	var world := battle.world()
	battle.step(tick - world.tick)
	return _check(
		(
			world.tick == tick
			and world.cpp_ticks == tick
			and not world.cpp_failed
			and world.get_winner() == SimWorld.NO_WINNER
		),
		"native advanced to requested tick without fallback"
	)


func _bytes() -> PackedByteArray:
	return FileAccess.get_file_as_bytes(Store.slot_path(Fixture.RUN, Fixture.SLOT))


func _print_pointer(prefix: String, snapshot: StoryStrategicSnapshot) -> void:
	print(
		prefix,
		" ",
		(
			JSON
			. stringify(
				{
					"binding": snapshot.active_binding(),
					"request": snapshot.active_request.write(),
					"minute": snapshot.turn.minute(),
					"escrow": snapshot.estate.treasury.write(),
					"slot_hash": _bytes().hex_encode().sha256_text(),
				}
			)
		)
	)
