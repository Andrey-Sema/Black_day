extends TestCase
## Actual Raven Keep normal day I and its due raid were held on ABI91, without
## trial gold or XP. The warehouse and smithy were lost, and advance() earned
## the signed second dawn. Built smithy, paid gear and workers are real actions.
## The obsolete three-site wire omitted the full smithy's armor and hero gear.
const FIXTURE := "res://tests/sim/fixtures/raven_keep_d2_earned_storeless.json"
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Town = preload("res://src/sim/siege/siege_session_town.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const OLD_ACTIVE := "res://tests/sim/fixtures/raven_keep_d2_legacy_active.json"
const OLD_REPLAY := "res://tests/sim/fixtures/raven_keep_d2_legacy_replay.json"
const Play = preload("res://tools/act1_play.gd")
const GEN := 28611
const HERO := 10


func _prepared_morning(db: GameDB, workers: int, gear: int) -> CampaignState:
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(FIXTURE), db, false, true)
	assert_true(state != null and state.verified, CampaignCodec.trouble)
	if state == null:
		return null
	assert_eq(state.story_id, "raven_keep")
	assert_eq(state.day, 2)
	assert_eq(state.phase, CampaignState.Phase.MORNING)
	assert_eq(state.building_count("warehouse"), 0)
	assert_eq(state.building_count("smithy"), 0)
	assert_eq(state.gold, 12193)
	assert_eq(state.reserve, 9)
	assert_empty(state.audit())
	var cost := state.building_price("smithy")
	assert_eq(state.build(db, "smithy"), "")
	assert_eq(state.gold, 12193 - cost)
	var reserve := state.reserve
	for n in workers:
		assert_eq(CampaignSmithy.crew(state, 1), "")
	assert_eq(state.smithy_crew, workers)
	assert_eq(state.reserve, reserve - workers)
	assert_eq(CampaignSmithy.staffed(state), workers > 0)
	assert_eq(CampaignSmithy.full(state), workers == 2)
	if gear:
		var before := state.gold
		assert_eq(HeroProgress.equip(state, HERO, gear, db), "")
		assert_eq(state.gold, before - HeroProgress.gear_cost(db, gear))
		assert_eq(state.ledger.entries[-1]["reason"], "gear")
	assert_empty(state.audit())
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	assert_true(state != null and state.verified, CampaignCodec.trouble)
	return state


func _morning(db: GameDB, workers: int, gear: int) -> CampaignState:
	var state := _prepared_morning(db, workers, gear)
	if state != null:
		assert_true(CampaignBattle.begin(state, false))
	return state


## Recorded on official ABI91 before the authoring fact existed. Both the
## original replay and the active signed campaign omit it. Even the old native
## terminal proof must survive, not just the old packet's decoder.
func test_archived_three_sites_keep_the_legacy_packet_and_proof() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var active := FileAccess.get_file_as_string(OLD_ACTIVE)
	var state := CampaignCodec.decode(active, db, true, true)
	assert_true(state != null and state.verified, CampaignCodec.trouble)
	if state == null:
		return
	assert_false(state.battle_typed_town)
	assert_eq(CampaignCodec.encode(state), active)
	var recording: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(OLD_REPLAY))
	assert_true(recording is Dictionary)
	if not recording is Dictionary:
		return
	var replay := Replay.from_dict(recording as Dictionary, true)
	assert_true(replay != null)
	if replay == null:
		return
	var stocks: Dictionary = replay.setup["campaign"]
	assert_false(stocks.has(BattleSupplies.TYPED_STORELESS_DAY_TWO))
	var w := BattleSetup.from_replay(db, replay)
	assert_eq(w.supplies.typed_storeless_town, 0)
	assert_true(Town.no_store(w))
	assert_true(Town._legacy_courtyard(w))
	assert_eq(w.supplies.armor, 0)
	assert_false(Town.first(w))
	var runner := SimRunner.new(w, false)
	var ready := runner.begin_defense(state, GEN)
	assert_true(ready, SiegeRefusal.text())
	if not ready:
		return
	var expected: Array[String] = [
		"defense-v22:d691d0bd7896f0258fc734e36ff3a89929802c860f0eeb791879ba2917423ede",
		"defense-v22:b1e591b7d2b3cdf9bca6f6ee7b20c72e287f4d27f0417fda4d1a119904a7932a",
		"defense-v22:89b15f91365eb7f3bbe20624cdf3c23cb85cfd7157231f4629e13f3188021acd"
	]
	var intervals: Array[int] = [1, 39, 80]
	for i in intervals.size():
		runner.start(intervals[i])
		runner.collect()
		assert_eq(w.cpp_ticks, w.tick)
		assert_eq(Proof.claim(w), expected[i])
		assert_false(runner.live._feed.state().has("yard_hp"))
	assert_eq(
		Play.new(db)._run(runner, w.siege.assault_end + Play.SLACK_TICKS, null, null, null), ""
	)
	assert_eq(w.tick, 1646)
	assert_eq(w.get_winner(), 1)
	assert_eq(
		Proof.claim(w),
		"defense-v22:3393e865a4cc0981f00368e696ee09b24ed251406a3f42212c2d9b94ca716e4d"
	)
	assert_eq(Verify.verify(state, replay, w, GEN + 1), "")
	assert_true(runner.live.settle(state, w))
	assert_true(state.verified)
	assert_empty(state.audit())


func test_a_new_unenhanced_three_site_defense_can_rally_its_hero() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _prepared_morning(db, 1, HeroProgress.Gear.NONE)
	if state == null:
		return
	assert_false(state.battle_typed_town)
	var retry := CampaignCodec.encode(state)
	assert_true(CampaignBattle.begin(state, false))
	assert_true(state.battle_typed_town)
	var active := CampaignCodec.encode(state)
	state = CampaignCodec.decode(active, db, true, true)
	assert_true(state != null and state.verified, CampaignCodec.trouble)
	if state == null:
		return
	assert_true(state.battle_typed_town)
	assert_eq(CampaignCodec.encode(state), active)
	var replay := CampaignBattle.scenario(state, db)
	var stocks: Dictionary = replay.setup["campaign"]
	assert_eq(stocks.get(BattleSupplies.TYPED_STORELESS_DAY_TWO), true)
	var w := BattleSetup.from_replay(db, replay)
	assert_eq(w.supplies.typed_storeless_town, 1)
	assert_true(Town.no_store(w))
	assert_true(Town._legacy_courtyard(w))
	assert_eq(w.supplies.armor, 0)
	assert_true(Town.first(w))
	var hero := w.get_squad(w.supplies.deployment[HERO])
	assert_eq(hero.hero_gear, HeroProgress.Gear.NONE)
	var runner := SimRunner.new(w, false)
	var ready := runner.begin_defense(state, GEN)
	assert_true(ready, SiegeRefusal.text())
	if not ready:
		return
	var order := HeroCommand.create(1, hero.id)
	assert_true(runner.queue_command(order), runner.refusal)
	replay.record(order)
	runner.start(1)
	runner.collect()
	assert_eq(w.cpp_ticks, 1)
	assert_eq(hero.support_ready, 361)
	var yard: PackedInt64Array = runner.live._feed.state().get("yard_hp", PackedInt64Array())
	assert_eq(yard.size(), 3)
	assert_eq(Verify.verify(state, replay, w, GEN + 1), "")
	var continuation := _saved_rally(runner, replay, state, retry)
	if continuation.is_empty():
		return
	var resumed: SimRunner = continuation[0]
	var restored: CampaignState = continuation[1]
	var copy := resumed.world
	for played: SimRunner in [runner, resumed]:
		assert_eq(
			Play.new(db)._run(
				played, played.world.siege.assault_end + Play.SLACK_TICKS, null, null, null
			),
			""
		)
		assert_eq(played.world.cpp_ticks, played.world.tick)
		assert_eq(played.live.dropped, 0)
	assert_eq(Proof.claim(copy), Proof.claim(w))
	assert_eq(Verify.verify(state, replay, w, GEN + 2), "")
	assert_true(runner.live.settle(state, w))
	assert_true(resumed.live.settle(restored, copy))
	assert_true(state.verified)
	assert_empty(state.audit())
	assert_eq(CampaignCodec.encode(state), CampaignCodec.encode(restored))
	var settled: Dictionary = DataConvert.parse_json(CampaignCodec.encode(state))
	assert_false((settled["state"] as Dictionary).has(BattleSupplies.TYPED_STORELESS_DAY_TWO))
	print(
		"New storeless town: ordinary Rally ready 361, terminal t",
		w.tick,
		", winner ",
		w.get_winner()
	)


func _saved_rally(runner: SimRunner, replay: Replay, state: CampaignState, retry: String) -> Array:
	# Exercise the actual signed mid-battle save, not just the scenario constructor.
	var w := runner.world
	var path := "user://native-storeless-typed-rally.json"
	assert_eq(BattleSave.write(w, replay, 0, CampaignCodec.encode(state), retry, path), OK)
	var saved := BattleSave.read(path)
	BattleSave.remove(path)
	assert_true(saved != null)
	if saved == null:
		return []
	var restored := CampaignCodec.decode(saved.campaign, w.db, true)
	assert_true(restored != null and restored.verified, CampaignCodec.trouble)
	if restored == null:
		return []
	assert_true(restored.battle_typed_town)
	var copy := BattleSetup.from_replay(w.db, saved.replay)
	var resumed := SimRunner.new(copy, false)
	assert_true(resumed.begin_defense(restored, GEN + 3), SiegeRefusal.text())
	if resumed.live == null:
		return []
	var ready := resumed.live.restore(
		copy, saved.tick, BattleWitness.taken_orders(saved.replay), saved.checksum
	)
	assert_true(ready, "signed current typed town resumes after Rally")
	if not ready:
		return []
	assert_eq(Proof.claim(copy), Proof.claim(w))
	var hero := copy.get_squad(copy.supplies.deployment[HERO])
	assert_eq(hero.support_ready, 361)
	return [resumed, restored]


func test_the_proposal_cannot_erase_or_fake_the_authored_format() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _morning(db, 1, HeroProgress.Gear.NONE)
	if state == null:
		return
	assert_true(state.battle_typed_town)
	for marker: Variant in [null, false, 1, "true"]:
		var replay := CampaignBattle.scenario(state, db)
		var stocks: Dictionary = replay.setup["campaign"]
		if marker == null:
			stocks.erase(BattleSupplies.TYPED_STORELESS_DAY_TWO)
		else:
			stocks[BattleSupplies.TYPED_STORELESS_DAY_TWO] = marker
		var source := BattleSetup.from_replay(db, replay)
		assert_eq(source.supplies.typed_storeless_town, 0 if marker == null else -1)
		assert_false(SimRunner.new(source, false).begin_defense(state, GEN))


func test_unrelated_day_and_night_scenarios_do_not_gain_the_marker() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryCodec.decode(
		FileAccess.get_file_as_string("res://tests/sim/fixtures/raven_keep_day2_abi76.json"), db
	)
	assert_true(profile != null and profile.verified)
	if profile == null:
		return
	var cases: Array[CampaignState] = [profile.battle]
	for name: String in ["raven_keep_d3_morning", "salt_road_d2_night"]:
		var state := CampaignCodec.decode(
			FileAccess.get_file_as_string("res://tests/sim/fixtures/" + name + ".json"),
			db,
			false,
			true
		)
		assert_true(state != null and state.verified, CampaignCodec.trouble)
		if state != null:
			cases.append(state)
	for state in cases:
		assert_true(CampaignBattle.begin(state, state.phase == CampaignState.Phase.NIGHT))
		assert_false(state.battle_typed_town)
		var replay := CampaignBattle.scenario(state, db)
		assert_false(
			(replay.setup["campaign"] as Dictionary).has(BattleSupplies.TYPED_STORELESS_DAY_TWO)
		)
		var active: Dictionary = DataConvert.parse_json(CampaignCodec.encode(state))
		assert_false((active["state"] as Dictionary).has(BattleSupplies.TYPED_STORELESS_DAY_TWO))


func test_full_paid_smithy_after_losing_the_store_uses_typed_town() -> void:
	_typed_case(2, HeroProgress.Gear.NONE)


func test_paid_seal_after_losing_the_store_uses_typed_town() -> void:
	_typed_case(1, HeroProgress.Gear.SEAL)


func test_paid_vest_after_losing_the_store_uses_typed_town() -> void:
	_typed_case(1, HeroProgress.Gear.VEST)


func _typed_case(workers: int, gear: int) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _morning(db, workers, gear)
	if state == null:
		return
	var replay := CampaignBattle.scenario(state, db)
	assert_eq(replay.rng_seed, 1163)
	var w := BattleSetup.from_replay(db, replay)
	assert_true(Town.no_store(w))
	assert_true(Town._legacy_courtyard(w), "exactly the old three-site shape")
	assert_eq(w.siege.powder_hp, 0)
	assert_eq(w.siege.works.buildings.size(), 3)
	assert_eq(w.supplies.armor, 2 if workers == 2 else 0)
	assert_true(Town.first(w), "modern paid effect needs the full town wire")
	assert_true(Town.fits(w))
	var hero := w.get_squad(w.supplies.deployment[HERO])
	assert_eq(hero.hero_gear, gear)
	var runner := SimRunner.new(w, false)
	var ready := runner.begin_defense(state, GEN)
	assert_true(ready, SiegeRefusal.text())
	if not ready:
		return
	if gear == HeroProgress.Gear.SEAL:
		var rally := HeroCommand.create(1, hero.id)
		assert_true(runner.queue_command(rally), runner.refusal)
		replay.record(rally)
	elif gear == HeroProgress.Gear.VEST:
		var marker := PackedInt64Array([0x56455354, hero.id, db.rules.heroes.vest_armor])
		assert_eq(runner.live.owner.snapshot().slice(-3), marker)
	runner.start(1)
	runner.collect()
	assert_eq(w.cpp_ticks, 1)
	assert_eq(w.siege.powder_hp, 0)
	var yard: PackedInt64Array = runner.live._feed.state().get("yard_hp", PackedInt64Array())
	assert_eq(yard.size(), 3, "every real building stands in the typed yard")
	if gear == HeroProgress.Gear.SEAL:
		var cooldown := HeroProgress.cooldown(
			db.rules.progress, hero.hero_level, db.rules.heroes.seal_cooldown_ticks
		)
		assert_eq(hero.support_ready, 1 + DoctrineDrill.cooldown(w, hero, cooldown))
	assert_eq(Verify.verify(state, replay, w, GEN + 1), "")
	assert_eq(
		Play.new(db)._run(runner, w.siege.assault_end + Play.SLACK_TICKS, null, null, null), ""
	)
	assert_eq(w.cpp_ticks, w.tick)
	assert_eq(runner.live.dropped, 0)
	assert_empty(w.validate())
	assert_eq(Verify.verify(state, replay, w, GEN + 2), "")
	assert_true(runner.live.settle(state, w))
	assert_true(state.verified)
	assert_empty(state.audit())
	assert_eq(state.building_count("warehouse"), 0)
	if gear:
		var row := PlayerCaptainRoster.squad_row(state, HERO)
		assert_eq(DataConvert.to_int(row.get("gear")), gear)
	print(
		"Typed lost-store day II: armor ",
		w.supplies.armor,
		", gear ",
		gear,
		", terminal t",
		w.tick,
		", winner ",
		w.get_winner()
	)


func test_typed_upgrade_does_not_admit_a_fabricated_armor_or_warehouse() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _morning(db, 2, HeroProgress.Gear.VEST)
	if state == null:
		return
	var replay := CampaignBattle.scenario(state, db)
	var impossible := BattleSetup.from_replay(db, replay)
	# Ephemeral failed input, not a signed altered campaign.
	impossible.supplies.armor = 12
	assert_true(Town.first(impossible), "positive armor selects the typed validator")
	assert_false(Town.fits(impossible), "reject impossible armor")
	assert_false(
		SimRunner.new(impossible, false).begin_defense(state, GEN),
		"reject impossible armor at owner boundary"
	)
	var claimed := BattleSetup.from_replay(db, replay)
	claimed.supplies.buildings.append("warehouse")
	assert_false(Town.no_store(claimed), "a claimed warehouse is not a burned warehouse")
	assert_true(
		Town.first(claimed), "validate the required typed format even for inconsistent facts"
	)
	assert_false(Town.fits(claimed), "no standing magazine")
	assert_false(
		SimRunner.new(claimed, false).begin_defense(state, GEN),
		"untrusted source claims a warehouse"
	)
