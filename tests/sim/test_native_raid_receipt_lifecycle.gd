extends TestCase
## Checked-in signed Salt Road night. Buy ordinary hero seal/captain/drill
## with actual campaign gold so the raid is a real victory, not an edited world.
## Resume at actual t400 proof; XP and night completion must match uninterrupted.
const Play = preload("res://tools/act1_play.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const FILE := "res://tests/sim/fixtures/salt_road_d2_night.json"
const GEN := 128500


# gdlint: disable=max-returns
func test_native_raid_resume_and_won_night_keep_the_completion_flag() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _paid_night(db)
	if state == null:
		return
	assert_true(CampaignBattle.begin(state, true))
	assert_true(state.raided)
	var replay := CampaignBattle.scenario(state, db)
	assert_eq(replay.rng_seed, 1545)
	var world := BattleSetup.from_replay(db, replay)
	var r := SimRunner.new(world, false)
	if not r.begin_defense(state, GEN):
		fail(SiegeRefusal.text())
		return
	r.start(400)
	r.collect()
	assert_eq(world.cpp_ticks, 400)
	assert_empty(world.validate())
	var proof := Proof.claim(world)
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db, true)
	assert_true(loaded != null and loaded.verified)
	if loaded == null:
		return
	assert_eq(loaded.phase, CampaignState.Phase.RAID)
	assert_true(loaded.raided, "active raid loses completion flag on resume")
	# Same route as BattleSession: import, restore actual native proof and accepted orders.
	var copy_replay := Replay.from_dict(replay.to_dict().duplicate(true))
	var copied := BattleSetup.from_replay(db, copy_replay)
	var copy := SimRunner.new(copied, false)
	if not copy.begin_defense(loaded, GEN + 1):
		fail(SiegeRefusal.text())
		return
	if not copy.live.restore(copied, 400, BattleWitness.taken_orders(copy_replay), proof):
		fail("native checkpoint did not restore: " + copy.live.stopped)
		return
	assert_eq(Proof.claim(copied), proof)
	var uninterrupted := _finish(state, replay, r, GEN + 2)
	var resumed := _finish(loaded, copy_replay, copy, GEN + 3)
	if uninterrupted.is_empty() or resumed.is_empty():
		return
	assert_eq(uninterrupted, resumed, "same proved raid must yield same tick, gold, XP")
	_check_won_night(state, db)
	_check_won_night(loaded, db)


func _paid_night(db: GameDB) -> CampaignState:
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(FILE), db, false, true)
	assert_true(state != null and state.verified)
	if state == null:
		return null
	var before := state.gold
	assert_eq(HeroProgress.equip(state, 10, HeroProgress.Gear.SEAL, db), "")
	if not state.working("war_school"):
		assert_eq(state.build(db, "war_school"), "")
	assert_eq(state.captains.train(state, db, 15), "")
	assert_eq(state.captains.hire(state, db, 15), "")
	assert_eq(state.captains.study(state, db, 1, &"drill"), "")
	assert_eq(before - state.gold, 550)
	assert_empty(state.audit())
	var restored := CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	assert_true(restored != null and restored.verified)
	return restored


# gdlint: disable=max-returns
func _finish(state: CampaignState, replay: Replay, r: SimRunner, generation: int) -> Array:
	var w := r.world
	var problem := Play.new(w.db)._run(r, w.siege.assault_end + Play.SLACK_TICKS, null, null, null)
	assert_eq(problem, "")
	assert_eq(w.get_winner(), 0, "fixture must actually repel the raid")
	assert_eq(w.cpp_ticks, w.tick)
	assert_empty(w.validate())
	if not problem.is_empty() or w.get_winner() != 0 or w.cpp_failed:
		return []
	assert_eq(Verify.verify(state, replay, w, generation), "")
	if not r.live.settle(state, w):
		fail("native raid receipt refused")
		return []
	assert_true(state.verified)
	assert_empty(state.audit())
	var xp := DataConvert.to_int(PlayerCaptainRoster.squad_row(state, 10).get("xp"))
	return [w.tick, state.gold, xp]


func _check_won_night(state: CampaignState, db: GameDB) -> void:
	assert_eq(state.phase, CampaignState.Phase.NIGHT)
	assert_true(state.raided, "won live night must remain completed")
	assert_false(CampaignBattle.raid_due(state), "current day raid already completed")
	var signed := CampaignCodec.encode(state)
	var restored := CampaignCodec.decode(signed, db, false, true)
	assert_true(restored != null and restored.verified)
	if restored == null:
		return
	assert_true(restored.raided, "won night loses completion flag in signed save")
	assert_false(CampaignBattle.raid_due(restored), "reopening must not schedule a second raid")
	# Use a separate clone: on a defective build a repeated begin mutates it to RAID.
	var repeated := CampaignCodec.decode(signed, db, false, true)
	if repeated != null:
		assert_false(
			CampaignBattle.begin(repeated, true), "same completed night cannot begin again"
		)

	# An older signed post-raid night has no field; its real current-day receipt
	# must still identify a completed raid. An explicitly false field contradicts it.
	var encoded: Dictionary = DataConvert.parse_json(signed)
	var data: Dictionary = encoded["state"]
	data.erase("raided")
	var legacy := CampaignCodec.decode(_resign(encoded, data), db, false, true)
	assert_true(legacy != null and legacy.verified, "actual legacy won night must remain readable")
	if legacy != null:
		assert_true(legacy.raided, "legacy won-night receipt must infer raid completed")
		assert_false(CampaignBattle.raid_due(legacy))
	data["raided"] = false
	assert_true(
		CampaignCodec.decode(_resign(encoded, data), db, false, true) == null,
		"explicit unfinished flag contradicts actual won-raid receipt"
	)

	var day := restored.day
	assert_eq(_raid_entries(restored, day), 1)
	assert_true(restored.advance(), "won night advances normally")
	assert_eq(restored.day, day + 1)
	assert_eq(restored.phase, CampaignState.Phase.MORNING)
	assert_false(restored.raided, "next dawn clears completed-raid flag")
	LimitsReset.dawn(restored, db)
	Doctrine.grant(restored, db)
	CampaignEvents.arrive(restored, db)
	var morning := CampaignCodec.decode(CampaignCodec.encode(restored), db, false, true)
	assert_true(morning != null and morning.verified, "next morning remains signed")
	if morning != null:
		assert_eq(morning.day, day + 1)
		assert_false(morning.raided)
		assert_eq(_raid_entries(morning, day), 1, "no second receipt for prior night")
		assert_empty(morning.audit())


static func _resign(payload: Dictionary, data: Dictionary) -> String:
	var canonical: Dictionary = DataConvert.parse_json(JSON.stringify(data))
	var copy := payload.duplicate(true)
	copy["state"] = canonical
	copy["signature"] = Seal.signature_of(JSON.stringify(canonical))
	return JSON.stringify(copy)


static func _raid_entries(state: CampaignState, day: int) -> int:
	var count := 0
	for entry: Dictionary in state.ledger.entries:
		if entry["reason"] == "raid" and DataConvert.to_int(entry["day"]) == day:
			count += 1
	return count
