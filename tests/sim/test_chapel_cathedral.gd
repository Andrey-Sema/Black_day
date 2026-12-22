extends TestCase
## Both sanctuary prices are paid in the campaign and the chapel's original drill enters C++.
const RAVEN := "res://tests/sim/fixtures/raven_keep_d1_cathedral.json"
const GEN := 62817
const Proof = preload("res://src/core/siege_proof.gd")
var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func test_sanctuaries_keep_their_price_health_and_canonical_save_identity() -> void:
	var state := CampaignState.start(_db, 77, 1, 0)
	state.earn("assault", 1000)
	var before := state.gold
	assert_eq(state.build(_db, "chapel"), "")
	assert_eq(before - state.gold, 150)
	before = state.gold
	assert_eq(state.build(_db, "cathedral"), "")
	assert_eq(before - state.gold, 375)
	assert_false(state.can_build("chapel"))
	assert_false(state.can_build("cathedral"))
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), _db)
	assert_true(loaded != null)
	if loaded == null:
		return
	assert_eq(loaded.building_count("chapel"), 1)
	assert_eq(loaded.building_count("cathedral"), 1)
	for row: Dictionary in loaded.fort["buildings"]:
		if row["kind"] in ["chapel", "cathedral"]:
			assert_eq(DataConvert.to_int(row["hp"]), 160)
		if row["kind"] == "cathedral":
			assert_eq(DataConvert.to_int(row["refund_basis"]), 375)
	assert_empty(loaded.audit())


func test_tax_and_betrayal_use_the_strongest_working_sanctuary_only() -> void:
	var state := CampaignState.start(_db, 77, 1, 0)
	state.earn("assault", 1000)
	state.reserve = 24
	assert_eq(state.build(_db, "chapel"), "")
	assert_eq(TownLife.tax(state), _tax(state, 40))
	assert_eq(TownLife.betrayal_ward(state), 40)
	assert_eq(state.build(_db, "cathedral"), "")
	assert_eq(TownLife.tax(state), _tax(state, 80))
	assert_eq(TownLife.betrayal_ward(state), 80)
	state.idle_buildings["cathedral"] = state.day
	assert_eq(TownLife.tax(state), _tax(state, 40))
	assert_eq(TownLife.betrayal_ward(state), 40)
	state.idle_buildings["chapel"] = state.day
	assert_eq(TownLife.tax(state), _tax(state, 0))
	assert_eq(TownLife.betrayal_ward(state), 0)
	assert_eq(_ward(BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))), 0)


func test_pre_split_cathedral_retains_id_refund_and_replay_blessing() -> void:
	var state := _raven()
	if state == null:
		return
	assert_eq(state.building_count("cathedral"), 1)
	assert_eq(
		CampaignDemolition.quote_work(state, _db, _church_site(state, "cathedral")),
		(
			CampaignDemolition.building_price(state, state.economy, "chapel")
			* state.economy.demolish_refund_percent
			/ 100
		)
	)
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, _db)
	assert_eq(_ward(BattleSetup.from_replay(_db, replay)), 30)
	var opening: Dictionary = replay.setup["campaign"]
	opening.erase(BattleSupplies.SANCTUARY_LEVEL)
	assert_eq(_ward(BattleSetup.from_replay(_db, replay)), 15, "legacy replay kept the old drill")


func test_signed_legacy_cathedral_battle_continues_with_original_ward() -> void:
	_continue_native("legacy", 15)


func test_signed_new_cathedral_battle_continues_with_double_ward() -> void:
	_continue_native("cathedral", 30)


func test_signed_chapel_battle_continues_with_original_ward() -> void:
	_continue_native("chapel", 15)


func _continue_native(kind: String, ward: int) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var state := _raven()
	if state == null:
		return
	if kind == "chapel":
		var old_site := _church_site(state, "cathedral")
		assert_eq(CampaignDemolition.work(state, _db, old_site), "")
		assert_eq(state.build(_db, "chapel", old_site), "")
	assert_true(CampaignBattle.begin(state, false))
	if kind == "legacy":
		# Build and sign the exact old campaign and replay shape, before the level existed.
		state.battle_sanctuary = -1
	var replay := CampaignBattle.scenario(state, _db)
	var w := BattleSetup.from_replay(_db, replay)
	assert_eq(_ward(w), ward)
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, GEN):
		fail("%s refused: %s" % [kind, SimRoute.refusal(w, true)])
		return
	runner.start(50)
	runner.collect()
	assert_eq(w.cpp_ticks, 50)
	assert_empty(w.validate())
	var path := BattleSave.story_path("sanctuary_" + kind)
	var text := CampaignCodec.encode(state)
	var written := BattleSave.write(w, replay, 0, text, "", path)
	assert_eq(written, OK)
	if written != OK:
		return
	_check_native_continuation(w, state, path, kind, ward)


func _check_native_continuation(
	w: SimWorld, state: CampaignState, path: String, kind: String, ward: int
) -> void:
	var saved := BattleSave.read(path)
	BattleSave.remove(path)
	if saved == null:
		fail("The signed native battle must reopen")
		return
	var loaded := CampaignCodec.decode(saved.campaign, _db, true)
	assert_true(loaded != null)
	if loaded == null:
		return
	assert_eq(loaded.battle_sanctuary, state.battle_sanctuary)
	var rebuilt := BattleSetup.from_replay(_db, saved.replay)
	assert_eq(_ward(rebuilt), ward)
	var resumed := SimRunner.new(rebuilt, false)
	if (
		not resumed.begin_defense(loaded, GEN + 1)
		or not resumed.live.restore(
			rebuilt, saved.tick, BattleWitness.taken_orders(saved.replay), saved.checksum
		)
	):
		fail("Continue must reconstruct the signed %s battle on C++" % kind)
		return
	assert_eq(rebuilt.cpp_ticks, 50)
	assert_eq(Proof.claim(rebuilt), Proof.claim(w))
	resumed.start(10)
	resumed.collect()
	assert_eq(rebuilt.cpp_ticks, 60)
	assert_empty(rebuilt.validate())


func _raven() -> CampaignState:
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(RAVEN), _db, false, true)
	assert_true(state != null, "the earlier signed cathedral morning still loads")
	return state


func _church_site(state: CampaignState, kind: String) -> Vector2:
	for row: Dictionary in state.fort["buildings"]:
		if row["kind"] == kind:
			return CampaignBuildings.point_of(row)
	return Vector2.INF


func _ward(w: SimWorld) -> int:
	for squad in w.squads:
		if squad.team == 0 and not squad.def.has_tag(&"hero"):
			return squad.drill.undead_ward if squad.drill != null else 0
	return -1


func _tax(state: CampaignState, chance: int) -> int:
	var total := 0
	for i in TownLife.population(state):
		if TownLife.roll(state, "tithe", i, 100) < chance:
			total += state.town_rules.tax_top
		else:
			var high := TownLife.roll(state, "tax", i, 2) == 1
			total += state.town_rules.tax_high if high else state.town_rules.tax_low
	return total
