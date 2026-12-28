extends TestCase

const MISSION := "strategic_save_fixture"
const GENERATION := 99400
const END := 60 * SimWorld.TICK_RATE
const SLOT := "manual"

var _run: String


func before_each() -> void:
	_run = "strategy_%d" % OS.get_process_id()


func after_each() -> void:
	var slot := ProjectSettings.globalize_path(StoryCampaignCheckpoint.slot_path(_run, "manual"))
	if FileAccess.file_exists(slot):
		DirAccess.remove_absolute(slot)
	var branch := ProjectSettings.globalize_path(StoryCampaignCheckpoint.slot_path(_run, "branch"))
	if FileAccess.file_exists(branch):
		DirAccess.remove_absolute(branch)
	var directory := slot.get_base_dir()
	if DirAccess.dir_exists_absolute(directory):
		DirAccess.remove_absolute(directory)
	var request := StoryOperationRequest.make("op_1", "lead_army", MISSION, "fort", 4)
	StoryOperationBattle.prune_generations(_run, SLOT, request, "")


func _roads(distance: int = 4320) -> StrategicRoadMap:
	return (
		StrategicRoadMap
		. read(
			{
				"nodes": ["home", "fort", "orchard", "ridge"],
				"roads":
				[
					{"a": "home", "b": "fort", "minutes": distance},
					{"a": "orchard", "b": "ridge", "minutes": 9000},
				],
			}
		)
	)


func _pending() -> StrategicTurn:
	var turn := StrategicTurn.start(_roads(), {"lead_army": "home", "other_army": "orchard"})
	assert_true(turn.plan("other_army", PackedStringArray(["orchard", "ridge"])))
	assert_true(turn.plan("lead_army", PackedStringArray(["home", "fort"]), MISSION))
	assert_eq(turn.finish_week(), 4320)
	return turn


func _request(turn: StrategicTurn) -> StoryOperationRequest:
	var data := turn.pending_operation()
	data["version"] = StoryOperationRequest.VERSION
	return StoryOperationRequest.read(data)


func _story() -> StoryCampaignState:
	var state := StoryCampaignState.new()
	assert_true(state.set_fact("road_open", true))
	assert_true(state.observe("reader", "road_open", "episode", "confirmed", 3))
	assert_true(state.record_choice("meeting_one", "wait"))
	return state


func test_explicit_checkpoint_modes_and_map_identity_cannot_be_mixed() -> void:
	var cursor := _pending()
	var snapshot := StoryStrategicSnapshot.capture(_run, _story(), cursor, SLOT)
	assert_true(snapshot != null)
	if snapshot == null:
		return
	var raw := snapshot.write()
	raw["unrecognized"] = true
	assert_true(StoryStrategicSnapshot.read(_roads(), raw) == null)
	assert_eq(StoryCampaignCheckpoint.encode_strategic("other_run", "manual", snapshot), "")
	var text := StoryCampaignCheckpoint.encode_strategic(_run, "manual", snapshot)
	assert_false(text.is_empty())
	assert_true(StoryCampaignCheckpoint.decode(text, _run, "manual") == null)
	assert_true(
		StoryCampaignCheckpoint.decode_strategic(text, _run, "manual", _roads(4321)) == null
	)
	assert_true(
		StoryCampaignCheckpoint.decode_strategic(text, "other_run", "manual", _roads()) == null
	)
	assert_true(StoryCampaignCheckpoint.decode_strategic(text, _run, "other", _roads()) == null)

	var plain := _story()
	assert_eq(StoryCampaignCheckpoint.save_slot(_run, "manual", plain), OK)
	assert_true(
		StoryCampaignCheckpoint.save_strategic_slot(_run, "manual", snapshot) != OK,
		"do not overwrite a narrative-only slot with integrated state"
	)
	assert_true(StoryCampaignCheckpoint.load_slot(_run, "manual") != null)
	var path := StoryCampaignCheckpoint.slot_path(_run, "manual")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	assert_eq(StoryCampaignCheckpoint.save_strategic_slot(_run, "manual", snapshot), OK)
	var bytes := FileAccess.get_file_as_string(path)
	assert_true(StoryCampaignCheckpoint.save_slot(_run, "manual", plain) != OK)
	assert_eq(FileAccess.get_file_as_string(path), bytes)
	var restored := StoryCampaignCheckpoint.load_strategic_slot(_run, "manual", _roads())
	assert_true(restored != null)
	if restored != null:
		assert_eq(restored.turn.write(), cursor.write())
		assert_eq(restored.story.choice_for("meeting_one"), "wait")
		assert_false(restored.story.knows("lead", "road_open"))
		assert_eq(restored.turn.continue_week(), 0)
	var future := _story()
	assert_true(future.observe("lead", "road_open", "tomorrow", "confirmed", 5))
	assert_true(StoryStrategicSnapshot.capture(_run, future, cursor, SLOT) == null)


func test_same_slot_keeps_committed_choices_and_memories_even_with_later_map_time() -> void:
	var map := _roads()
	var cursor := StrategicTurn.start(map, {"lead_army": "home"})
	var state := StoryCampaignState.new()
	var stale := StoryStrategicSnapshot.capture(_run, state, cursor, SLOT)
	assert_eq(StoryCampaignCheckpoint.save_strategic_slot(_run, SLOT, stale), OK)
	assert_true(state.record_choice("meeting", "accept"))
	assert_true(state.remember("lead", "promise", "meeting", "direct", 1, "oath", "ally"))
	assert_true(state.set_fact("road_open", true))
	assert_true(state.set_relation("lead", "ally", "wary"))
	assert_true(state.observe("lead", "road_open", "letter", "confirmed", 1))
	var committed := StoryStrategicSnapshot.capture(_run, state, cursor, SLOT)
	assert_eq(StoryCampaignCheckpoint.save_strategic_slot(_run, SLOT, committed), OK)
	var path := StoryCampaignCheckpoint.slot_path(_run, SLOT)
	var before := FileAccess.get_file_as_string(path)
	assert_true(StoryCampaignCheckpoint.save_strategic_slot(_run, SLOT, stale) != OK)
	assert_eq(FileAccess.get_file_as_string(path), before)

	assert_eq(stale.turn.advance(1), 1)
	assert_true(StoryCampaignCheckpoint.save_strategic_slot(_run, SLOT, stale) != OK)
	assert_eq(FileAccess.get_file_as_string(path), before)
	# A distinct manual branch intentionally keeps its own earlier timeline.
	var branch := StoryStrategicSnapshot.capture(_run, stale.story, stale.turn, "branch")
	assert_eq(StoryCampaignCheckpoint.save_strategic_slot(_run, "branch", branch), OK)
	var independent := StoryCampaignCheckpoint.load_strategic_slot(_run, "branch", map)
	assert_true(independent != null and independent.story.choices().is_empty())

	_reject_changed_history(state, cursor, before, path)
	var reopened := StoryCampaignCheckpoint.load_strategic_slot(_run, SLOT, map)
	assert_true(reopened != null)
	if reopened == null:
		return
	assert_false(reopened.story.record_choice("meeting", "other"))
	assert_eq(reopened.story.choice_for("meeting"), "accept")
	assert_true(reopened.story.remembers("lead", "promise"))
	# Mutable current facts, relationship and reports may legitimately change.
	assert_true(state.set_fact("road_open", false))
	assert_true(state.set_relation("lead", "ally", "forgiven"))
	assert_true(state.observe("lead", "road_open", "correction", "confirmed", 1, false))
	assert_true(state.record_choice("second_meeting", "wait"))
	assert_true(
		state.remember("lead", "new_oath", "second_meeting", "direct", 1, "resolved", "ally")
	)
	var progressed := StoryStrategicSnapshot.capture(_run, state, cursor, SLOT)
	assert_eq(StoryCampaignCheckpoint.save_strategic_slot(_run, SLOT, progressed), OK)
	var final := StoryCampaignCheckpoint.load_strategic_slot(_run, SLOT, map)
	assert_true(final != null)
	if final == null:
		return
	assert_true(final.story.remembers("lead", "promise"))
	assert_true(final.story.remembers("lead", "new_oath"))
	assert_eq(final.story.relation("lead", "ally"), "forgiven")
	assert_false(final.story.fact("road_open"))
	assert_false(final.story.knows("lead", "road_open"))


func _reject_changed_history(
	state: StoryCampaignState, cursor: StrategicTurn, before: String, path: String
) -> void:
	var changed := state.to_dict()
	var choices: Dictionary = changed["choices"]
	choices["meeting"] = "other"
	var altered := StoryStrategicSnapshot.capture(
		_run, StoryCampaignState.read(changed), cursor, SLOT
	)
	assert_true(StoryCampaignCheckpoint.save_strategic_slot(_run, SLOT, altered) != OK)
	assert_eq(FileAccess.get_file_as_string(path), before)
	changed = state.to_dict()
	var memories: Dictionary = changed["memories"]
	var actor: Dictionary = memories["lead"]
	var entry: Dictionary = actor["promise"]
	entry["tag"] = "modified"
	altered = StoryStrategicSnapshot.capture(_run, StoryCampaignState.read(changed), cursor, SLOT)
	assert_true(StoryCampaignCheckpoint.save_strategic_slot(_run, SLOT, altered) != OK)
	assert_eq(FileAccess.get_file_as_string(path), before)


func test_largest_narrative_and_dense_routes_fit_signed_integrated_checkpoint() -> void:
	# Regression: independent army/path bounds used to admit a world exceeding the
	# signed three-MiB limit. Use the maximum identifier width and actual public APIs.
	var route := PackedStringArray()
	var roads: Array[Dictionary] = []
	for i in StrategicRoadMap.MAX_NODES:
		var node := "n%027d" % i
		if not route.is_empty():
			roads.append({"a": route[-1], "b": node, "minutes": 1})
		route.append(node)
	var map := StrategicRoadMap.read({"nodes": Array(route), "roads": roads})
	var origins := {}
	for i in 112:
		origins["a%027d" % i] = route[0]
	var turn := StrategicTurn.start(map, origins)
	assert_true(turn != null)
	if turn == null:
		return
	var accepted := 0
	for army: String in origins:
		if not turn.plan(army, route):
			break
		accepted += 1
	assert_true(accepted > 0 and accepted < origins.size(), "aggregate cap must limit routes")
	var graph_bytes := JSON.stringify(DataConvert.parse_json(JSON.stringify(turn.write())))
	assert_true(graph_bytes.to_utf8_buffer().size() <= turn.wire_bytes_bound())
	assert_true(turn.wire_bytes_bound() <= StrategicTurn.MAX_WIRE_BYTES)
	assert_eq(
		StoryCampaignCheckpoint.MAX_BYTES + StrategicTurn.MAX_WIRE_BYTES + (16 << 10),
		StoryCampaignCheckpoint.STRATEGIC_MAX_BYTES
	)
	print(
		(
			"STORY_QUOTA accepted: %d; graph bound: %d; graph bytes: %d"
			% [accepted, turn.wire_bytes_bound(), graph_bytes.to_utf8_buffer().size()]
		)
	)

	var state := _full_narrative()
	var checkpoint := StoryStrategicSnapshot.capture(_run, state, turn, SLOT)
	assert_true(checkpoint != null)
	if checkpoint == null:
		return
	var encoded := StoryCampaignCheckpoint.encode_strategic(_run, SLOT, checkpoint)
	assert_false(encoded.is_empty())
	assert_true(encoded.to_utf8_buffer().size() <= StoryCampaignCheckpoint.STRATEGIC_MAX_BYTES)
	print("STORY_QUOTA signed bytes: %d" % encoded.to_utf8_buffer().size())
	assert_eq(StoryCampaignCheckpoint.save_strategic_slot(_run, SLOT, checkpoint), OK)
	var loaded := StoryCampaignCheckpoint.load_strategic_slot(_run, SLOT, map)
	assert_true(loaded != null)
	if loaded == null:
		return
	assert_eq(
		JSON.stringify(loaded.turn.write()).sha256_text(),
		JSON.stringify(turn.write()).sha256_text()
	)
	assert_eq(
		JSON.stringify(loaded.story.to_dict()).sha256_text(),
		JSON.stringify(state.to_dict()).sha256_text()
	)
	assert_eq(FileAccess.get_file_as_string(StoryCampaignCheckpoint.slot_path(_run, SLOT)), encoded)


func _full_narrative() -> StoryCampaignState:
	var state := StoryCampaignState.new()
	var target := "t".repeat(28)
	var source := "s".repeat(28)
	var option := "o".repeat(28)
	var event := "e".repeat(28)
	for i in StoryCampaignState.MAX_FACTS:
		assert_true(state.set_fact("f%027d" % i, false))
	for i in StoryCampaignState.MAX_CHOICES:
		assert_true(state.record_choice("c%027d" % i, option))
	for i in StoryCampaignState.MAX_RELATIONS:
		assert_true(state.set_relation("r%027d" % i, target, option))
	for i in StoryCampaignState.MAX_OBSERVATIONS:
		assert_true(state.observe("k%027d" % i, target, source, "disinformation", 1, false))
	for i in StoryCampaignState.MAX_MEMORIES:
		assert_true(state.remember("m%027d" % i, target, event, source, 1, option, target))
	return state


func test_completed_receipt_requires_exact_released_operation_and_remains_once_only() -> void:
	var cursor := _pending()
	var request := _request(cursor)
	var old := _commit_prelaunch(cursor)
	if old == null:
		return
	# Signed fixture for format and state contract tests only; below genuine native
	# settlement also exercises the operation's actual terminal proof.
	var proof := "defense-v22:" + "a".repeat(64)
	var receipt := StoryOperationResult._issue(_run, SLOT, request, 0, "held", END, proof)
	assert_true(StoryStrategicSnapshot.capture(_run, _story(), cursor, SLOT, receipt) == null)
	var wrong_scope := StoryOperationResult._issue(
		"other_run", SLOT, request, 0, "held", END, proof
	)
	assert_false(cursor.resolve_operation(wrong_scope, _run, SLOT))
	assert_true(cursor.resolve_operation(receipt, _run, SLOT))
	assert_true(StoryStrategicSnapshot.capture(_run, _story(), cursor, SLOT) == null)
	var other := StoryOperationRequest.make(
		request.operation_id, "other_army", request.mission_id, request.node_id, request.day
	)
	var wrong := StoryOperationResult._issue(_run, SLOT, other, 0, "held", END, proof)
	assert_true(StoryStrategicSnapshot.capture(_run, _story(), cursor, SLOT, wrong) == null)
	var snapshot := StoryStrategicSnapshot.capture(_run, _story(), cursor, SLOT, receipt)
	assert_true(snapshot != null)
	if snapshot == null:
		return
	assert_eq(StoryCampaignCheckpoint.save_strategic_slot(_run, SLOT, snapshot), OK)
	assert_true(StoryCampaignCheckpoint.save_strategic_slot(_run, SLOT, old) != OK)
	var restored := StoryCampaignCheckpoint.load_strategic_slot(_run, SLOT, _roads())
	assert_true(restored != null)
	if restored == null:
		return
	assert_false(restored.turn.resolve_operation(receipt, _run, SLOT))
	assert_eq(restored.receipt.write(), receipt.write())
	assert_eq(restored.turn.continue_week(), StrategicTurn.WEEK_MINUTES - 4320)
	assert_eq(restored.turn.minute(), StrategicTurn.WEEK_MINUTES)


func test_uncommitted_orphan_is_not_authority_and_cold_recovery_prunes_it() -> void:
	var cursor := _pending()
	var old := _commit_prelaunch(cursor)
	if old == null:
		return
	var bogus := StoryOperationBattle.generation_path(_run, SLOT, _request(cursor), "1".repeat(32))
	assert_false(bogus.is_empty())
	assert_eq(
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(bogus.get_base_dir())),
		OK
	)
	assert_eq(CampaignFile.write_checkpoint("invalid uncommitted artifact", bogus), OK)
	# A crash before pointer commit leaves the previous prelaunch slot valid.
	var recovered := StoryCampaignCheckpoint.load_strategic_slot(_run, SLOT, _roads())
	assert_true(recovered != null and recovered.active_request == null)
	assert_eq(FileAccess.get_file_as_string(bogus), "invalid uncommitted artifact")
	assert_eq(StoryCampaignCheckpoint.recover_strategic_slot(_run, SLOT, _roads()), OK)
	assert_false(FileAccess.file_exists(bogus))


func test_uncommitted_generation_cannot_settle_and_previous_checkpoint_survives() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var cursor := _pending()
	var prior := _commit_prelaunch(cursor)
	if prior == null:
		return
	var request := _request(cursor)
	var db := _catalog()
	var prepared := StoryProfile.new().prepare(db, MISSION)
	var bridge := StoryOperationBattle.new()
	if prepared == null or not bridge.begin(request, prepared, db, GENERATION, _run, SLOT):
		fail("could not open fixture native battle: " + bridge.problem)
		return
	bridge.step(24)
	assert_eq(bridge.world().cpp_ticks, 24)
	var binding := bridge.suspend()
	assert_false(binding.is_empty())
	var snapshot := StoryStrategicSnapshot.capture(_run, _story(), cursor, SLOT, null, binding)
	assert_true(snapshot != null)
	if snapshot == null:
		return
	assert_eq(snapshot.active_tick, 24)
	var digest := snapshot.active_digest
	snapshot.active_digest = "0".repeat(64)
	assert_true(StoryCampaignCheckpoint.save_strategic_slot(_run, SLOT, snapshot) != OK)
	snapshot.active_digest = digest
	assert_eq(StoryCampaignCheckpoint.save_strategic_slot(_run, SLOT, snapshot), OK)
	assert_false(snapshot.active_generation.is_empty())
	_stale_candidate(bridge, request, db, snapshot, binding)
	_finish_from_committed(bridge, request, db, snapshot, binding)


func _stale_candidate(
	bridge: StoryOperationBattle,
	request: StoryOperationRequest,
	db: GameDB,
	snapshot: StoryStrategicSnapshot,
	binding: Dictionary
) -> void:
	if not bridge.resume(request, db, GENERATION + 1, _run, SLOT, binding):
		fail(bridge.problem)
		return
	bridge.step(1)
	var candidate := bridge.suspend()
	assert_false(candidate.is_empty())
	var old := StoryCampaignCheckpoint.load_strategic_slot(_run, SLOT, _roads())
	assert_true(old != null and old.active_binding() == binding)
	var path := StoryCampaignCheckpoint.slot_path(_run, SLOT)
	var prior_bytes := FileAccess.get_file_as_string(path)
	# Even a valid signed result produced from a different, uncommitted generation
	# of the same operation cannot settle the previously committed generation.
	if not bridge.resume(request, db, GENERATION + 2, _run, SLOT, candidate):
		fail(bridge.problem)
		return
	var result := _finish(bridge)
	if result == null:
		return
	var cursor := StrategicTurn.read(snapshot.turn.road_map(), snapshot.turn.write())
	assert_true(cursor.resolve_operation(result, _run, SLOT))
	var bogus := StoryStrategicSnapshot.capture(_run, _story(), cursor, SLOT, result)
	assert_true(bogus != null)
	assert_true(StoryCampaignCheckpoint.save_strategic_slot(_run, SLOT, bogus) != OK)
	assert_eq(FileAccess.get_file_as_string(path), prior_bytes)
	assert_eq(StoryCampaignCheckpoint.recover_strategic_slot(_run, SLOT, _roads()), OK)
	assert_true(
		(
			StoryOperationBattle
			. generation_binding(_run, SLOT, request, str(candidate["generation"]))
			. is_empty()
		)
	)
	assert_eq(
		StoryOperationBattle.generation_binding(_run, SLOT, request, str(binding["generation"])),
		binding
	)


func _finish_from_committed(
	old_bridge: StoryOperationBattle,
	request: StoryOperationRequest,
	db: GameDB,
	snapshot: StoryStrategicSnapshot,
	binding: Dictionary
) -> void:
	assert_true(old_bridge.take_result() == null)
	var bridge := StoryOperationBattle.new()
	var reopened := StoryCampaignCheckpoint.load_strategic_slot(_run, SLOT, _roads())
	assert_true(reopened != null and reopened.active_tick == 24)
	if reopened == null or not bridge.resume(request, db, GENERATION + 3, _run, SLOT, binding):
		fail(bridge.problem)
		return
	assert_eq(bridge.world().cpp_ticks, 24)
	bridge.step(1)
	var candidate := bridge.suspend()
	var cursor := reopened.turn
	var newer := StoryStrategicSnapshot.capture(_run, _story(), cursor, SLOT, null, candidate)
	assert_true(newer != null)
	if newer == null:
		return
	assert_eq(StoryCampaignCheckpoint.save_strategic_slot(_run, SLOT, newer), OK)
	assert_true(StoryCampaignCheckpoint.save_strategic_slot(_run, SLOT, snapshot) != OK)
	assert_true(
		(
			StoryOperationBattle
			. generation_binding(_run, SLOT, request, str(binding["generation"]))
			. is_empty()
		)
	)
	if not bridge.resume(request, db, GENERATION + 4, _run, SLOT, candidate):
		fail(bridge.problem)
		return
	var receipt := _finish(bridge)
	if receipt == null:
		return
	assert_true(cursor.resolve_operation(receipt, _run, SLOT))
	var final := StoryStrategicSnapshot.capture(_run, _story(), cursor, SLOT, receipt)
	assert_true(final != null)
	assert_eq(StoryCampaignCheckpoint.save_strategic_slot(_run, SLOT, final), OK)
	var settled := StoryCampaignCheckpoint.load_strategic_slot(_run, SLOT, _roads())
	assert_true(settled != null)
	if settled != null:
		assert_eq(settled.receipt.write(), receipt.write())
		assert_true(settled.active_request == null)
		assert_true(settled.cancellation == null)
		assert_false(settled.turn.resolve_operation(receipt, _run, SLOT))
		assert_eq(settled.turn.continue_week(), StrategicTurn.WEEK_MINUTES - 4320)
	assert_true(
		(
			StoryOperationBattle
			. generation_binding(_run, SLOT, request, str(candidate["generation"]))
			. is_empty()
		)
	)


func test_cancelled_native_tick_zero_is_a_distinct_persisted_disposition() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var cursor := _pending()
	if _commit_prelaunch(cursor) == null:
		return
	var request := _request(cursor)
	var db := _catalog()
	var prepared := StoryProfile.new().prepare(db, MISSION)
	var bridge := StoryOperationBattle.new()
	if prepared == null or not bridge.begin(request, prepared, db, GENERATION, _run, SLOT):
		fail(bridge.problem)
		return
	var binding := bridge.suspend()
	assert_false(binding.is_empty())
	var snapshot := StoryStrategicSnapshot.capture(_run, _story(), cursor, SLOT, null, binding)
	assert_true(snapshot != null and snapshot.active_tick == 0)
	assert_eq(StoryCampaignCheckpoint.save_strategic_slot(_run, SLOT, snapshot), OK)
	if not bridge.resume(request, db, GENERATION + 1, _run, SLOT, binding):
		fail(bridge.problem)
		return
	var cancelled := bridge.cancel()
	assert_true(cancelled != null)
	if cancelled == null:
		return
	assert_false(cancelled.write().has("winner"))
	assert_false(cancelled.write().has("ending"))
	assert_true(cursor.cancel_operation(cancelled, _run, SLOT))
	var saved := StoryStrategicSnapshot.capture(_run, _story(), cursor, SLOT, null, {}, cancelled)
	assert_true(saved != null)
	assert_eq(StoryCampaignCheckpoint.save_strategic_slot(_run, SLOT, saved), OK)
	var reopened := StoryCampaignCheckpoint.load_strategic_slot(_run, SLOT, _roads())
	assert_true(reopened != null)
	if reopened != null:
		assert_true(reopened.receipt == null)
		assert_eq(reopened.cancellation.write(), cancelled.write())
		assert_eq(reopened.turn.last_disposition(), "cancelled")
		assert_false(reopened.turn.cancel_operation(cancelled, _run, SLOT))
		assert_eq(reopened.turn.continue_week(), StrategicTurn.WEEK_MINUTES - 4320)


func _commit_prelaunch(cursor: StrategicTurn) -> StoryStrategicSnapshot:
	var old := StoryStrategicSnapshot.capture(_run, _story(), cursor, SLOT)
	assert_true(old != null)
	if old == null:
		return null
	assert_eq(StoryCampaignCheckpoint.save_strategic_slot(_run, SLOT, old), OK)
	return old


func _finish(bridge: StoryOperationBattle) -> StoryOperationResult:
	while bridge.world().tick < END and bridge.world().get_winner() == SimWorld.NO_WINNER:
		var before := bridge.world().tick
		bridge.step(mini(100, END - before))
		if bridge.world().tick == before or bridge.world().cpp_failed:
			fail("native owner stopped: " + bridge.problem)
			return null
	assert_eq(bridge.world().cpp_ticks, END)
	var receipt := bridge.take_result()
	assert_true(receipt != null and bridge.take_result() == null)
	return receipt


func _catalog() -> GameDB:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	# Synthetic authorized one-day defense fixture, not a new real mission.
	var mission := {
		"id": MISSION,
		"name": "Strategic checkpoint fixture",
		"act": 1,
		"castle": 6,
		"at": [0, 1],
		"next": [],
		"party": ["swordsman", "archer"],
		"seed": 76191,
		"difficulty": 0,
		"oaths": 0,
		"budget": 1000,
		"seconds": 120,
		"days": 1,
		"palette": 1,
		"reward": "powder",
		"relic": "",
		"scene": [{"speaker": "captain", "line": "Test fixture."}],
		"calendar":
		[
			{
				"day": 1,
				"clock": 60,
				"goal": "stand",
				"vanguard": 0,
				"crowd": 100,
				"marches": [{"at": 55, "from": "east", "kind": "militia", "men": 4}],
			},
		],
	}
	db.story = StoryCatalog.parse(
		FileAccess.get_file_as_string(StoryCatalog.PATH), db, JSON.stringify({"entries": [mission]})
	)
	assert_empty(db.story.errors)
	return db
