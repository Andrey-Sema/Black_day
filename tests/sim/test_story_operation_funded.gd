extends TestCase

const Fixture = preload("res://tools/qa/story_operation_funded/fixture.gd")
const ASSAULT = Fixture.Assault
const Proof = preload("res://src/core/siege_proof.gd")
const RUN := "qa_escrow_army"
const SLOT := "funded"
const ARMY := "same_army"


func test_paid_native_capture_then_paid_defeat_preserves_exact_army() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var db := ASSAULT.load_db()
	var original := ASSAULT.prepare(db)
	var before := CampaignCodec.encode(original)
	var roster := StrategicArmyRoster.capture(ARMY, original, 1)
	var first := StoryOperationRequest.make("capture", ARMY, ASSAULT.ID, "target", 1)
	var bridge := StoryOperationBattle.new()
	if not _fund(bridge, first, original, db, roster, Fixture.FIRST_RESERVE):
		return
	assert_eq(CampaignCodec.encode(original), before, "projection may not change preparations")
	var result := _paid_with_resume(bridge, first, original, db, roster)
	assert_true(result != null and result.succeeded() and result.strategic != null)
	if result == null or result.strategic == null:
		return
	assert_eq(result.ticks, 4120)
	assert_eq(result.funding_evidence()["gold_open"], Fixture.FIRST_RESERVE)
	assert_eq(result.funding_evidence()["gold_spent"], 2450)
	assert_eq(result.funding_evidence()["gold_return"], 5550)
	assert_eq(result.funding_evidence()["gold_local_credits"], 592)
	assert_eq(result.strategic.originals().size(), 12)
	assert_eq(result.strategic.paid_recruits().size(), 11)
	assert_eq(_count(result.strategic.originals().values()), [72, 16, 7, 0, 49])
	assert_eq(_count(result.strategic.paid_recruits()), [75, 43, 11, 0, 21])
	var restored := _check_signed_result(result, roster)
	if restored == null:
		return
	var kept := roster.after_operation(restored, 2)
	assert_true(kept != null)
	if kept == null:
		return
	assert_eq(_count_roster(kept), [59, 18])
	assert_eq(StoryOperationBattle.prune_generations(RUN, SLOT, first, ""), OK)
	_loss(db, kept)


func _paid_with_resume(
	bridge: StoryOperationBattle,
	first: StoryOperationRequest,
	original: CampaignState,
	db: GameDB,
	roster: StrategicArmyRoster
) -> StoryOperationResult:
	var bot := Fixture.Bot.new(CampaignBattle.scenario(original, db))
	var accepted := 0
	while bridge.world().tick < 100:
		var before := bridge.world().tick
		accepted += int(Fixture.paid_tick(bridge, bot))
		if bridge.world().tick <= before or bridge.world().cpp_failed:
			return null
	var at := bridge.world().tick
	var proof := Proof.claim(bridge.world())
	var pointer := bridge.suspend()
	assert_false(pointer.is_empty(), "real funded checkpoint")
	if pointer.is_empty():
		return null
	var generation: String = pointer["generation"]
	var bound := StoryOperationBattle.funding_binding(RUN, SLOT, first, generation)
	assert_eq(
		bound, {"gold": Fixture.FIRST_RESERVE, "powder": 0, "roster_digest": roster.digest_at(1)}
	)
	assert_true(
		StoryOperationBattle.funding_binding("wrong_run", SLOT, first, generation).is_empty()
	)
	var restored := StoryOperationBattle.new()
	if not restored.resume(first, db, 1002, RUN, SLOT, pointer):
		fail("funded restore: " + restored.problem)
		return null
	assert_eq(restored.world().tick, at)
	assert_eq(Proof.claim(restored.world()), proof)
	var world := restored.world()
	while world.tick < ASSAULT.MAX_TICKS and world.get_winner() == SimWorld.NO_WINNER:
		var before := world.tick
		accepted += int(Fixture.paid_tick(restored, bot))
		if world.tick <= before or world.cpp_failed:
			return null
	assert_eq(world.cpp_ticks, world.tick)
	assert_eq(accepted, 35)
	var result := restored.take_result()
	if result != null:
		assert_eq(result.origin_generation, generation)
		assert_eq(result.origin_fingerprint, pointer["fingerprint"])
		assert_true(restored.take_result() == null, "one native result")
	return result


func _check_signed_result(
	result: StoryOperationResult, roster: StrategicArmyRoster
) -> StoryOperationResult:
	var encoded := JSON.stringify(result.write())
	var read := StoryOperationResult.read(DataConvert.parse_json(encoded))
	assert_true(read != null and read.write() == result.write())
	var forged := result.write()
	var facts: Dictionary = forged["strategic"]
	var finance: Dictionary = facts["finance"]
	finance["gold_local_credits"] = 0
	assert_true(StoryOperationResult.read(forged) == null, "cannot discard a ledger row")
	var unsigned := result.write()
	var rows: Array = (unsigned["strategic"] as Dictionary)["squads"]
	var different: Array = rows[0]
	different[3] = 1
	different[6] = 6
	assert_true(StoryOperationResult.read(unsigned) == null, "cannot change a squad return")
	var other := roster.advance_to(2)
	assert_true(other != null and other.after_operation(result, 2) == null)
	return read


func _loss(db: GameDB, kept: StrategicArmyRoster) -> void:
	var second := StoryOperationRequest.make("loss", ARMY, ASSAULT.ID, "target", 2)
	var bridge := StoryOperationBattle.new()
	if not _fund(bridge, second, ASSAULT.prepare(db), db, kept, Fixture.SECOND_RESERVE):
		return
	var mapping := bridge.world().supplies.deployment
	assert_eq(mapping.size(), 14)
	assert_false(mapping.has(1), "a dead squad is not resurrected by preparation")
	assert_false(mapping.has(3), "a wholly wounded squad stays out of day's army")
	assert_true(Fixture.lose_orders(bridge, 2))
	var loss := Fixture.finish(bridge, ASSAULT.MAX_TICKS)
	assert_true(loss != null and not loss.succeeded() and loss.strategic != null)
	if loss == null or loss.strategic == null:
		return
	assert_eq(loss.ticks, 23400)
	assert_eq(loss.funding_evidence()["gold_spent"], 100)
	assert_eq(loss.funding_evidence()["gold_return"], 400)
	assert_eq(loss.funding_evidence()["gold_local_credits"], 0)
	assert_eq(_count(loss.strategic.originals().values()), [59, 55, 0, 0, 4])
	assert_eq(_count(loss.strategic.paid_recruits()), [8, 0, 0, 0, 8])
	var returned := kept.after_operation(loss, 3)
	assert_true(returned != null)
	if returned != null:
		assert_eq(_count_roster(returned), [55, 18])
		assert_eq(returned.write()["next_id"], 25, "dead recruits don't recycle IDs")
		assert_eq(_count_roster(returned.advance_to(4)), [73, 0])
	print("FUNDED_NATIVE_CHAIN: capture t4120 and defeat t23400; paid losses preserved")


func test_native_defense_conserves_reserved_powder_and_ignores_local_reward() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var db := Fixture.defense_db()
	var state := StoryProfile.new().prepare(db, Fixture.DEFENSE)
	var roster := StrategicArmyRoster.capture(ARMY, state, 4)
	var request := StoryOperationRequest.make("hold", ARMY, Fixture.DEFENSE, "target", 4)
	var bridge := StoryOperationBattle.new()
	if not _fund(bridge, request, state, db, roster, Fixture.FIRST_RESERVE, Fixture.DEFENSE_POWDER):
		return
	var result := Fixture.finish(bridge, 3000)
	assert_true(result != null and result.succeeded() and result.strategic != null)
	if result == null or result.strategic == null:
		return
	var money := result.funding_evidence()
	assert_eq(result.ticks, 2145)
	assert_eq(money["powder_open"], Fixture.DEFENSE_POWDER)
	assert_eq(money["powder_spent"], 27)
	assert_eq(money["powder_return"], 10)
	assert_eq(money["powder_lost"], 0)
	assert_eq(money["gold_return"], Fixture.FIRST_RESERVE)
	assert_eq(money["gold_local_credits"], 1747)
	assert_eq(_count(result.strategic.originals().values()), [18, 18, 0, 0, 0])
	assert_eq(_count_roster(roster.after_operation(result, 4)), [18, 0])
	print("FUNDED_NATIVE_DEFENSE: 37 reserved powder, 27 used, 10 returned")


func test_wrong_reserve_and_cross_army_do_not_start() -> void:
	var db := ASSAULT.load_db()
	var state := ASSAULT.prepare(db)
	var roster := StrategicArmyRoster.capture(ARMY, state, 1)
	var alien := StoryOperationRequest.make("wrong_army", "another", ASSAULT.ID, "target", 1)
	var bridge := StoryOperationBattle.new()
	assert_false(
		bridge.begin_funded(
			alien, state, db, 1001, RUN, SLOT, {"gold": 500, "powder": 0, "roster": roster}
		)
	)
	var request := StoryOperationRequest.make("wrong_money", ARMY, ASSAULT.ID, "target", 1)
	for draft: Dictionary in [
		{"gold": 500, "powder": 1, "roster": roster},
		{"gold": "500", "powder": 0, "roster": roster},
		{"gold": 2147483647, "powder": 0, "roster": roster},
	]:
		assert_false(bridge.begin_funded(request, state, db, 1001, RUN, SLOT, draft))
	assert_true(bridge.world() == null)


func test_paid_hire_refused_before_exhausting_the_stable_id_space() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var db := ASSAULT.load_db()
	var state := ASSAULT.prepare(db)
	state.next_id = StrategicArmyRoster.MAX_ID + 1
	var roster := StrategicArmyRoster.capture(ARMY, state, 1)
	var request := StoryOperationRequest.make("id_cap", ARMY, ASSAULT.ID, "target", 1)
	var bridge := StoryOperationBattle.new()
	if not _fund(bridge, request, state, db, roster, Fixture.FIRST_RESERVE):
		return
	bridge.step(1)
	assert_false(bridge.queue(AssaultPlayerCommand.hire(2, &"militia")))
	assert_eq(bridge.world().assault_player.gold_left(), Fixture.FIRST_RESERVE)


func _fund(
	bridge: StoryOperationBattle,
	request: StoryOperationRequest,
	state: CampaignState,
	db: GameDB,
	roster: StrategicArmyRoster,
	gold: int,
	powder: int = 0
) -> bool:
	if bridge.begin_funded(
		request, state, db, 1001, RUN, SLOT, {"gold": gold, "powder": powder, "roster": roster}
	):
		return true
	fail("funded admission: %s / %s" % [bridge.problem, SiegeRefusal.text()])
	return false


static func _count(rows: Array) -> Array[int]:
	var totals: Array[int] = [0, 0, 0, 0, 0]
	for row: Array in rows:
		for i in totals.size():
			totals[i] += DataConvert.to_int(row[i + 2])
	return totals


static func _count_roster(roster: StrategicArmyRoster) -> Array[int]:
	if roster == null:
		return []
	var totals: Array[int] = [0, 0]
	for row: Dictionary in roster.squads():
		totals[0] += DataConvert.to_int(row["fit"])
		totals[1] += (row["wounded"] as Array).size()
	return totals
