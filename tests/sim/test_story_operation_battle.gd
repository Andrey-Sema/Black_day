extends TestCase
## Authored synthetic defense via the production native owner, with an isolated operation.

const Proof = preload("res://src/core/siege_proof.gd")
const MISSION := "operation_fixture"
const RUN := "op_battle_fixture"
const SLOT := "manual"
const OPERATION := "encounter_stage_1"
const GENERATION := 99262
const END := 60 * SimWorld.TICK_RATE
const CHECKPOINT := 32


func test_operation_request_and_result_are_strict_and_value_owned() -> void:
	var request := _request()
	var raw := request.write()
	assert_true(
		request.same_as(StoryOperationRequest.read(DataConvert.parse_json(JSON.stringify(raw))))
	)
	for value: Variant in ["7", 7.1, 0, true]:
		var invalid := raw.duplicate()
		invalid["day"] = value
		assert_true(StoryOperationRequest.read(invalid) == null)
	var extra := raw.duplicate()
	extra["balance"] = 1000
	assert_true(StoryOperationRequest.read(extra) == null)
	request.day += 1
	var original := StoryOperationRequest.read(raw)
	assert_eq(original.day, 7, "an encoded request owns its values")
	var proof := "defense-v22:" + "a".repeat(64)
	assert_true(StoryOperationResult.valid_proof(proof))
	assert_true(
		(
			(
				StoryOperationResult
				. read(
					{
						"version": StoryOperationResult.VERSION,
						"run": RUN,
						"slot": SLOT,
						"request": raw,
						"winner": 0,
						"ending": "held",
						"ticks": END,
						"proof": proof,
						"signature": "a".repeat(64),
					}
				)
			)
			== null
		),
		"a proof-shaped string is not an authenticated result"
	)


func test_wallet_evidence_separates_debits_from_credits_and_rejects_a_changed_prefix() -> void:
	var state := _prepare(_catalog("stand"))
	if state == null:
		return
	state.open_balance("carry", 2000)
	var before := state.ledger.to_array()
	var evidence := StoryOperationEvidence.new()
	evidence.gold_before = 2000
	evidence.gold_after = 2000
	state.pay("stock", 37)
	state.earn("assault", 100)
	var reconciled := evidence.with_wallet(before, state)
	assert_true(reconciled != null)
	if reconciled != null:
		assert_eq(reconciled.gold_credits, 100)
		assert_eq(reconciled.gold_spent, 37)
		assert_eq(reconciled.gold_after, 2063)
	var opener: Array = before[0]
	opener[2] = 1999
	assert_true(evidence.with_wallet(before, state) == null)


func test_map_operation_can_suspend_restore_and_deliver_its_native_receipt_once() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _catalog("stand")
	var first := _prepare(db)
	if first == null:
		return
	first.open_balance("carry", 2000)
	first.powder = 50
	var request := _request()
	var original := CampaignCodec.encode(first)
	var unbroken := StoryOperationBattle.new()
	var current := StoryOperationBattle.new()
	if not (
		_begin(unbroken, request, first, db, GENERATION, "unbroken")
		and _begin(current, request, first, db, GENERATION + 1, RUN)
	):
		return
	assert_eq(
		CampaignCodec.encode(first), original, "launch does not mutate strategic preparations"
	)
	assert_true(current.take_result() == null, "before verdict")
	var location := current.world().siege.fortress.yard.get_center()
	for operation: StoryOperationBattle in [unbroken, current]:
		var w := operation.world()
		var squad := w.squads[0]
		assert_true(
			operation.queue(MoveCommand.create(1, PackedInt32Array([squad.id]), location)),
			"an actual accepted native order"
		)
		operation.step(CHECKPOINT)
		assert_eq(w.cpp_ticks, CHECKPOINT)
	assert_true(current.cancel() == null, "the operation has already committed to battle")
	var proof := Proof.claim(current.world())
	assert_eq(proof, Proof.claim(unbroken.world()))
	var legacy := BattleSave.story_path(RUN)
	assert_eq(CampaignFile.write_checkpoint("untouched legacy slot", legacy), OK)
	var binding := current.suspend()
	assert_true(
		not binding.is_empty() and current.world() == null, "suspend stages and drops the owner"
	)
	if binding.is_empty():
		return
	var artifact: String = binding["generation"]
	assert_eq(binding["tick"], CHECKPOINT)
	assert_eq(binding["proof"], proof)
	assert_eq(binding["origin_generation"], "")
	assert_eq(binding["origin_fingerprint"], "")
	assert_eq(str(binding["fingerprint"]).length(), 64)
	var reopened := StoryOperationBattle.new()
	var wrong := _request("unrelated_army")
	assert_false(reopened.resume(wrong, db, GENERATION + 2, RUN, SLOT, binding))
	assert_false(reopened.resume(request, db, GENERATION + 2, "wrong_run", SLOT, binding))
	assert_false(reopened.resume(request, db, GENERATION + 2, RUN, "other_slot", binding))
	assert_false(reopened.begin(request, first, db, GENERATION + 2, RUN, SLOT), "not a t0 restart")
	var forged := binding.duplicate()
	forged["fingerprint"] = "a".repeat(64)
	assert_false(reopened.resume(request, db, GENERATION + 2, RUN, SLOT, forged))
	assert_eq(StoryOperationBattle.generation_binding(RUN, SLOT, request, artifact), binding)
	var calendar: Array = db.story.nodes[MISSION]["calendar"]
	var day: Dictionary = calendar[0]
	day["clock"] = 61
	assert_false(reopened.resume(request, db, GENERATION + 2, RUN, SLOT, binding), "signed clock")
	assert_eq(StoryOperationBattle.generation_binding(RUN, SLOT, request, artifact), binding)
	day["clock"] = 60
	var path := StoryOperationBattle.generation_path(RUN, SLOT, request, artifact)
	var archive := FileAccess.get_file_as_string(path)
	var elsewhere := StoryOperationBattle.generation_path(RUN, "other_slot", request, artifact)
	assert_eq(
		DirAccess.make_dir_recursive_absolute(
			ProjectSettings.globalize_path(elsewhere.get_base_dir())
		),
		OK
	)
	assert_eq(
		SaveJournal.write(elsewhere, archive), OK, "test an authentic file copied to the wrong slot"
	)
	assert_false(reopened.resume(request, db, GENERATION + 2, RUN, "other_slot", binding))
	assert_true(
		StoryOperationBattle.generation_binding(RUN, "other_slot", request, artifact).is_empty()
	)
	BattleSave.remove(elsewhere)

	if not reopened.resume(request, db, GENERATION + 2, RUN, SLOT, binding):
		fail("exact operation continuation failed: %s" % reopened.problem)
		return
	assert_eq(reopened.world().cpp_ticks, CHECKPOINT)
	assert_eq(Proof.claim(reopened.world()), proof)
	assert_eq(StoryOperationBattle.generation_binding(RUN, SLOT, request, artifact), binding)
	assert_eq(
		FileAccess.get_file_as_string(path), archive, "resume does not consume the durable file"
	)
	var duplicate := StoryOperationBattle.new()
	assert_false(duplicate.resume(request, db, GENERATION + 3, RUN, SLOT, binding))
	assert_eq(StoryOperationBattle.prune_generations(RUN, SLOT, request, ""), ERR_BUSY)
	assert_eq(FileAccess.get_file_as_string(legacy), "untouched legacy slot")
	BattleSave.remove(legacy)
	var uninterrupted_result := _finish(unbroken)
	var resumed_result := _finish(reopened)
	if uninterrupted_result == null or resumed_result == null:
		return
	assert_eq(_without_scope(resumed_result), _without_scope(uninterrupted_result))
	assert_true(resumed_result.matches(RUN, SLOT, request))
	assert_eq(resumed_result.origin_generation, artifact)
	assert_eq(resumed_result.origin_fingerprint, binding["fingerprint"])
	assert_eq(uninterrupted_result.origin_generation, "")
	assert_false(resumed_result.matches("unbroken", SLOT, request))
	assert_false(resumed_result.matches(RUN, "elsewhere", request))
	assert_false(resumed_result.matches(RUN, SLOT, wrong))
	var decoded := StoryOperationResult.read(
		DataConvert.parse_json(JSON.stringify(resumed_result.write()))
	)
	assert_true(decoded != null and decoded.write() == resumed_result.write())
	var modified := resumed_result.write()
	modified["proof"] = "defense-v22:" + "a".repeat(64)
	assert_true(StoryOperationResult.read(modified) == null, "well-shaped edited proof")
	modified = resumed_result.write()
	modified["origin_generation"] = "a".repeat(32)
	assert_true(StoryOperationResult.read(modified) == null, "well-shaped edited parent")
	resumed_result.slot_id = "elsewhere"
	assert_false(
		resumed_result.matches(RUN, "elsewhere", request),
		"mutating a verified object invalidates it"
	)
	resumed_result.slot_id = SLOT
	assert_eq(StoryOperationBattle.prune_generations(RUN, SLOT, request, ""), OK)
	assert_false(
		BattleSave.exists(path), "only retirement of a committed disposition permits cleanup"
	)
	assert_eq(CampaignFile.write_checkpoint(archive, path), OK)
	assert_true(StoryOperationBattle.generation_binding(RUN, SLOT, request, artifact).is_empty())
	assert_false(StoryOperationBattle.new().resume(request, db, GENERATION + 3, RUN, SLOT, binding))
	BattleSave.remove(path)
	assert_eq(resumed_result.winner, 0)
	assert_eq(resumed_result.ending, "held")
	assert_eq(resumed_result.ticks, END)
	var evidence := resumed_result.evidence
	assert_true(evidence != null, "a validated receipt provides a tactical evidence summary")
	if evidence != null:
		assert_eq(evidence.gold_before, 2000)
		assert_true(evidence.gold_credits > 0, "the win really paid the local wallet")
		assert_eq(evidence.gold_spent, 0, "this defense does not sell battle hires")
		assert_eq(evidence.gold_after, evidence.gold_before + evidence.gold_credits)
		assert_eq(evidence.powder_before, 50)
		assert_eq(evidence.alive + evidence.escaped + evidence.lost, evidence.entered)
	assert_true(reopened.take_result() == null, "no double receipt")
	assert_eq(CampaignCodec.encode(first), original)


func test_checkpoint_generations_are_bounded_and_prune_only_after_choosing_authority() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _catalog("stand")
	var state := _prepare(db)
	var request := _request()
	const RUN_GENERATIONS := "bounded_generations"
	var battle := StoryOperationBattle.new()
	if state == null or not _begin(battle, request, state, db, GENERATION, RUN_GENERATIONS):
		return
	battle.step(16)
	var old := battle.suspend()
	assert_true(not old.is_empty())
	if old.is_empty():
		return
	assert_true(battle.resume(request, db, GENERATION + 1, RUN_GENERATIONS, SLOT, old))
	battle.step(1)
	var next := battle.suspend()
	assert_true(not next.is_empty())
	if next.is_empty():
		return
	var older: String = old["generation"]
	var newer: String = next["generation"]
	assert_true(older != newer)
	assert_eq(next["origin_generation"], older)
	assert_eq(next["origin_fingerprint"], old["fingerprint"])
	assert_eq(StoryOperationBattle.generation_binding(RUN_GENERATIONS, SLOT, request, older), old)
	var bogus := "0".repeat(32)
	assert_eq(
		StoryOperationBattle.prune_generations(RUN_GENERATIONS, SLOT, request, bogus),
		ERR_INVALID_DATA
	)
	assert_true(battle.resume(request, db, GENERATION + 2, RUN_GENERATIONS, SLOT, old))
	assert_eq(battle.world().tick, 16, "a newer artifact is not the map's pointer")
	battle.step(2)
	assert_true(battle.suspend().is_empty(), "must not create a third generation")
	assert_eq(battle.world().tick, 18, "failed write never drops the live owner")
	battle = null  # an explicitly discarded, unsaved tactical attempt
	assert_eq(StoryOperationBattle.prune_generations(RUN_GENERATIONS, SLOT, request, newer), OK)
	assert_true(
		StoryOperationBattle.generation_binding(RUN_GENERATIONS, SLOT, request, older).is_empty()
	)
	assert_eq(StoryOperationBattle.generation_binding(RUN_GENERATIONS, SLOT, request, newer), next)
	assert_eq(StoryOperationBattle.prune_generations(RUN_GENERATIONS, SLOT, request, ""), OK)


func test_operation_can_cancel_unissued_launch_and_never_writes_a_battle_save() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _catalog("stand")
	var state := _prepare(db)
	if state == null:
		return
	var request := _request()
	var bridge := StoryOperationBattle.new()
	var before := CampaignCodec.encode(state)
	if not _begin(bridge, request, state, db, GENERATION, RUN):
		return
	var second := StoryOperationBattle.new()
	assert_false(second.begin(request, state, db, GENERATION + 1, RUN, SLOT), "one owner")
	var cancellation := bridge.cancel()
	assert_true(cancellation != null and cancellation.matches(RUN, SLOT, request))
	if cancellation == null:
		return
	var raw := cancellation.write()
	assert_eq(raw["ticks"], 0)
	assert_false(raw.has("winner"))
	assert_false(raw.has("evidence"))
	assert_true(StoryOperationResult.read(raw) == null)
	var reopened := StoryOperationCancellation.read(DataConvert.parse_json(JSON.stringify(raw)))
	assert_true(reopened != null and reopened.matches(RUN, SLOT, request))
	raw["slot"] = "other_slot"
	assert_true(StoryOperationCancellation.read(raw) == null)
	assert_true(bridge.cancel() == null)
	assert_true(bridge.world() == null)
	assert_true(bridge.take_result() == null)
	assert_true(second.begin(request, state, db, GENERATION + 1, RUN, SLOT))
	var w := second.world()
	assert_true(
		second.queue(
			MoveCommand.create(
				1, PackedInt32Array([w.squads[0].id]), w.siege.fortress.yard.get_center()
			)
		)
	)
	assert_true(second.cancel() == null, "accepted order locks the operation even at tick 0")
	assert_eq(CampaignCodec.encode(state), before)


func test_timed_operation_returns_a_native_defeat_not_a_loader_failure() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _catalog("rout")
	var state := _prepare(db)
	if state == null:
		return
	var bridge := StoryOperationBattle.new()
	if not _begin(bridge, _request(), state, db, GENERATION, RUN):
		return
	var result := _finish(bridge)
	if result == null:
		return
	assert_eq(result.winner, 1)
	assert_eq(result.ending, "lost")
	assert_eq(result.ticks, END)
	assert_true(result.evidence != null, "a genuine defeat has a native casualty receipt")
	if result.evidence != null:
		assert_eq(result.evidence.gold_before, result.evidence.gold_after)
		assert_eq(result.evidence.gold_credits, 0)
	assert_true(bridge.take_result() == null)


func test_terminal_native_evidence_counts_actual_losses_and_powder_use() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _catalog("stand")
	var mission := db.story.nodes[MISSION]
	var calendar: Array = mission["calendar"]
	var day: Dictionary = calendar[0]
	day["marches"] = [{"at": 1, "from": "east", "kind": "militia", "men": 96}]
	mission["party"] = ["swordsman", "arquebusier"]
	db.rules.economy.powder_per_shot = 7
	var enemy := db.get_unit(&"militia")
	enemy.squad_size = 8
	enemy.max_hp = 100
	enemy.armor = 0
	enemy.speed = 130.0
	enemy.march_speed = 130.0
	enemy.damage = 100
	enemy.attack_interval_ticks = 10
	var gun := db.get_unit(&"arquebusier")
	gun.squad_size = 4
	gun.attack_range = 800.0
	gun.sight_range = 850.0
	gun.projectile_speed = 400.0
	gun.projectile = UnitDef.Projectile.BULLET
	gun.spread = 0.0
	gun.damage = 12
	gun.max_hp = 12
	gun.attack_interval_ticks = 18
	var infantry := db.get_unit(&"swordsman")
	infantry.squad_size = 4
	infantry.max_hp = 12
	infantry.armor = 0
	infantry.damage = 5
	var state := _prepare(db)
	if state == null:
		return
	state.powder = 160
	var closure := SiegeFortress.new(db.siege, CampaignFort.field_for(db, state.fort))
	var gate := closure.segments[closure.gate_index]
	for i in state.roster.size():
		var id := DataConvert.to_int(state.roster[i]["id"])
		var point := closure.face(gate, 1, 550.0 - 200.0 * i)
		assert_eq(CampaignDeployment.post(state, db, PackedInt32Array([id]), point), "")
	var bridge := StoryOperationBattle.new()
	if not _begin(bridge, _request(), state, db, GENERATION, RUN):
		return
	var report := _finish(bridge)
	if report == null or report.evidence == null:
		fail("the real combat must yield validated evidence")
		return
	var evidence := report.evidence
	assert_eq(evidence.entered, 8, "the fixture sent two four-person squads")
	assert_true(evidence.lost > 0, str(evidence.write()))
	assert_true(evidence.powder_used > 0, str(evidence.write()))
	assert_eq(evidence.powder_before, 160)
	assert_eq(evidence.powder_before - evidence.powder_used, evidence.powder_left)
	var decoded := StoryOperationResult.read(DataConvert.parse_json(JSON.stringify(report.write())))
	assert_true(decoded != null and decoded.write() == report.write())
	var invalid := evidence.write()
	invalid["lost"] = evidence.lost + 1
	assert_true(StoryOperationEvidence.read(invalid) == null)
	var forged := report.write()
	forged["evidence"] = invalid
	assert_true(StoryOperationResult.read(forged) == null)
	invalid = evidence.write()
	invalid["gold_spent"] = evidence.gold_spent + 1
	assert_true(StoryOperationEvidence.read(invalid) == null)


func test_operation_ending_is_not_taken_from_the_display_projection() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _catalog("stand")
	var state := _prepare(db)
	if state == null:
		return
	var bridge := StoryOperationBattle.new()
	if not _begin(bridge, _request(), state, db, GENERATION, RUN):
		return
	var w := bridge.world()
	while w.tick < END and w.get_winner() == SimWorld.NO_WINNER:
		var mark := w.tick
		bridge.step(mini(100, END - w.tick))
		if w.tick == mark:
			fail("the native owner stopped")
			return
	assert_eq(w.cpp_ticks, END)
	assert_eq(w.get_winner(), 0)
	# The projected task is presentation; changing it must not change the verdict.
	w.siege.scripted.goal = ScriptedBattle.Goal.ROUT
	var result := bridge.take_result()
	assert_true(result != null)
	if result != null:
		assert_eq(result.ending, "held")


func test_operation_rejects_wrong_mission_or_non_authored_battle() -> void:
	var db := _catalog("stand")
	var state := _prepare(db)
	if state == null:
		return
	var bridge := StoryOperationBattle.new()
	var before := CampaignCodec.encode(state)
	var other := StoryOperationRequest.make(OPERATION, "first_army", db.story.start, "test_fort", 7)
	assert_false(bridge.begin(other, state, db, GENERATION, RUN, SLOT))
	assert_eq(CampaignCodec.encode(state), before)
	var ordinary := StoryProfile.new().prepare(db, db.story.start)
	if ordinary == null:
		fail("the ordinary legacy route is legal")
		return
	assert_false(bridge.begin(other, ordinary, db, GENERATION, RUN, SLOT))
	assert_eq(ordinary.phase, CampaignState.Phase.MORNING)


static func _without_scope(result: StoryOperationResult) -> Dictionary:
	var row := result.write()
	for key: String in ["run", "slot", "signature", "origin_generation", "origin_fingerprint"]:
		row.erase(key)
	return row


func _begin(
	bridge: StoryOperationBattle,
	request: StoryOperationRequest,
	state: CampaignState,
	db: GameDB,
	generation: int,
	run: String
) -> bool:
	if bridge.begin(request, state, db, generation, run, SLOT):
		return true
	fail("an authored defense must be admitted: %s; %s" % [bridge.problem, SiegeRefusal.text()])
	return false


func _finish(bridge: StoryOperationBattle) -> StoryOperationResult:
	var w := bridge.world()
	while w.tick < END and w.get_winner() == SimWorld.NO_WINNER:
		var before := w.tick
		bridge.step(mini(100, END - w.tick))
		if w.tick == before or w.cpp_failed:
			fail("owner stopped: %s" % bridge.problem)
			return null
	assert_eq(w.cpp_ticks, w.tick)
	var result := bridge.take_result()
	if result == null:
		fail("the native verdict must settle: %s" % bridge.problem)
	return result


func _prepare(db: GameDB) -> CampaignState:
	var state := StoryProfile.new().prepare(db, MISSION)
	assert_true(state != null, "authored route is legal")
	return state


static func _request(army: String = "first_army") -> StoryOperationRequest:
	return StoryOperationRequest.make(OPERATION, army, MISSION, "test_fort", 7)


func _catalog(goal: String) -> GameDB:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var mission := {
		"id": MISSION,
		"name": "Operation adapter test fixture",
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
				"goal": goal,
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
