extends TestCase
## Genuine mornings from the long-ledger regressions. This exercises paid tactical
## preparation and native admission, not a forced victory or the optional dawn grant.

const Assist = preload("res://tools/act1_bot_assist.gd")
const Play = preload("res://tools/act1_play.gd")
const FIXTURES := "res://tests/sim/fixtures/"


func test_late_tactical_linden_plan_is_real_and_native() -> void:
	_start("linden_gate_d5_ledger_earned", 4337)


func test_late_tactical_bell_plan_is_real_and_native() -> void:
	_start("bellfoundry_d5_ledger_earned", 8633)


func test_tactical_grant_cannot_exceed_the_ordinary_retry() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var path := FIXTURES + "linden_gate_d5_ledger_earned.json"
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(path), db)
	if state == null:
		fail("the earned defense morning must decode")
		return
	var gold := state.gold
	var size := state.ledger.entries.size()
	var report := {"grant_limit": 3, "granted": 0}
	Assist._grant(state, gold + 7, report)
	Assist._grant(state, gold + 20, report)
	assert_eq(state.gold, gold + 3)
	assert_eq(state.ledger.entries.size(), size + 1)
	assert_eq(report["granted"], 3)
	assert_empty(state.audit())


## Grant limit is the previously observed ordinary assisted attempt, not a new dawn grant.
func _start(name: String, grant_limit: int) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var saved := FileAccess.get_file_as_string(FIXTURES + name + ".json")
	var state := CampaignCodec.decode(saved, db)
	if state == null:
		fail("the earned defense morning must decode")
		return
	assert_eq(state.day, 5)
	Play.DefenseBot.CampaignDay.prepare(db, state)
	var opening_gold := state.gold
	var opening_metal := state.metal
	var opening_id := state.next_id
	var prior := Play.DefenseBot.CampaignDay._morning(db, state).fortress
	var ledger := state.ledger.entries.size()
	var report := Assist.reinforce_tactical(db, state, grant_limit)
	if report.is_empty():
		fail("a tactical plan must actually pass C++ admission")
		return
	assert_empty(state.audit())
	assert_false(state.verified)
	assert_true(DataConvert.to_int(report["breaches"]) > 0)
	_paid(db, state, report, opening_gold, opening_metal, opening_id, ledger)
	if not CampaignBattle.begin(state, false):
		fail("the prepared battle must begin")
		return
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, 9515):
		fail("only the C++ owner may prove the tactical plan")
		return
	runner.start(1)
	runner.collect()
	assert_eq(world.cpp_ticks, 1)
	assert_eq(runner.live.stopped, "")
	assert_empty(world.validate())
	_deployed(world, report)
	var repaired: PackedInt32Array = report["repaired_sections"]
	assert_true(DataConvert.to_int(report["repair_spent"]) > 0)
	assert_eq(repaired.size(), DataConvert.to_int(report["breaches"]))
	assert_true(repaired.size() <= db.rules.act1_bot.repair_limit)
	for index: int in repaired:
		assert_eq(prior.segment(index).hp, 0)
		assert_true(world.siege.fortress.segment(index).hp > 0)


func _paid(
	db: GameDB,
	state: CampaignState,
	report: Dictionary,
	gold: int,
	metal: int,
	opening_id: int,
	ledger: int
) -> void:
	var grant := 0
	var spent := 0
	for index: int in range(ledger, state.ledger.entries.size()):
		var row := state.ledger.entries[index]
		var amount: int = row["amount"]
		if row["reason"] == Assist.ASSIST:
			grant += amount
		elif amount < 0:
			spent -= amount
	assert_eq(grant, DataConvert.to_int(report["granted"]))
	assert_true(grant <= DataConvert.to_int(report["grant_limit"]))
	assert_eq(gold + grant - spent, state.gold)
	assert_true(DataConvert.to_int(report.get("artillery")) > 0)
	assert_true(DataConvert.to_int(report.get("range_upgrades")) > 0)
	assert_true(
		(
			DataConvert.to_int(report.get("upgrades"))
			>= DataConvert.to_int(report.get("range_upgrades"))
		)
	)
	assert_true(DataConvert.to_bool(report.get("protected_general")))
	assert_true(state.powder <= state.powder_cap())
	assert_true(state.metal <= metal or DataConvert.to_int(report["metal"]) > 0)
	var elite := 0
	for row: Dictionary in state.roster:
		if DataConvert.to_int(row.get("id")) < opening_id:
			continue
		var def := db.get_unit(StringName(str(row.get("kind"))))
		if def != null and def.tier == 5:
			assert_eq(CampaignEvents.rank_requirement(state, def), "")
			elite += 1
	assert_eq(elite, DataConvert.to_int(report["elite"]))
	assert_true(state.next_id > opening_id)


func _deployed(world: SimWorld, report: Dictionary) -> void:
	var weapons: Array[StringName] = []
	var ranged := 0
	var general := false
	for u: SimUnit in world.units:
		if u.team != 0 or u.hp <= 0:
			continue
		if u.z > 0 and u.def.is_ranged():
			ranged += 1
		if u.def.id == &"captain":
			general = u.z == 0 and world.siege.fortress.courtyard_bounds().has_point(u.pos)
	for tower: SiegeTower in world.siege.towers.values():
		if tower.profile.id not in Assist.HEAVY_TOWERS:
			continue
		if tower.branch == SiegeTower.Branch.RANGE and tower.level > 1:
			assert_true(tower.reach(world.db.siege) > tower.profile.reach)
			assert_true(tower.damage_value(world.db.siege) > tower.profile.damage)
			weapons.append(tower.profile.id)
	assert_true(ranged > 0, "native wall shooters must actually be mounted")
	assert_true(general, "the General remains deployed inside the courtyard, not on a rampart")
	assert_true(not weapons.is_empty())
	assert_true(DataConvert.to_int(report.get("artillery")) <= weapons.size())
