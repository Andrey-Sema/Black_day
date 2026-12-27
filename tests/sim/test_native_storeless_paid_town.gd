extends TestCase
## Actual Raven Keep normal day I and its due raid were held on ABI91, without
## trial gold or XP. The warehouse and smithy were lost, and advance() earned
## the signed second dawn. Built smithy, paid gear and workers are real actions.
## The obsolete three-site wire omitted the full smithy's armor and hero gear.
const FIXTURE := "res://tests/sim/fixtures/raven_keep_d2_earned_storeless.json"
const Town = preload("res://src/sim/siege/siege_session_town.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const Play = preload("res://tools/act1_play.gd")
const GEN := 28611
const HERO := 10


func _morning(db: GameDB, workers: int, gear: int) -> CampaignState:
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
	if state == null:
		return null
	assert_true(CampaignBattle.begin(state, false))
	return state


func test_unenhanced_three_sites_keep_the_legacy_packet() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _morning(db, 1, HeroProgress.Gear.NONE)
	if state == null:
		return
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_true(Town.no_store(w))
	assert_true(Town._legacy_courtyard(w))
	assert_eq(w.supplies.armor, 0)
	assert_false(Town.first(w))
	var runner := SimRunner.new(w, false)
	var ready := runner.begin_defense(state, GEN)
	assert_true(ready, SiegeRefusal.text())
	if not ready:
		return
	runner.start(1)
	runner.collect()
	assert_eq(w.cpp_ticks, 1)
	assert_false(runner.live._feed.state().has("yard_hp"))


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
