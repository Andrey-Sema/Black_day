extends TestCase
## Genuine earned mornings: the unfunded long-ledger defenses must still admit under a
## tight purse; a separate funded Bell retry really afforded repairs and artillery upgrades.
## No battle outcome is assumed by these preparation tests.

const Assist = preload("res://tools/act1_bot_assist.gd")
const Play = preload("res://tools/act1_play.gd")
const FIXTURES := "res://tests/sim/fixtures/"


func test_late_tactical_linden_plan_is_real_and_native() -> void:
	_start("linden_gate_d5_ledger_earned", 10800, false, true)


func test_late_tactical_bell_plan_is_real_and_native() -> void:
	_start("bellfoundry_d5_ledger_earned", 21500, false, true)


func test_funded_bell_retry_pays_for_breaches_and_native_range() -> void:
	# This dawn was earned after the native funded Bell d5 hold. The ordinary d6
	# reinforcement used no assist grant before its loss; the tactical retry did not either.
	_start("bellfoundry_d6_funded_tactical_earned", 0, true, true)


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
func _start(name: String, grant_limit: int, funded: bool, expect_range: bool) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	# These purses were earned with the smaller stores: filling those of 0.37.5 would take
	# the gold of the range branch.
	db.rules.economy.keep_powder_rank_one = 500
	db.rules.economy.keep_powder_rank_two = 1000
	var saved := FileAccess.get_file_as_string(FIXTURES + name + ".json")
	var state := CampaignCodec.decode(saved, db)
	if state == null:
		fail("the earned defense morning must decode")
		return
	assert_eq(state.day, 6 if funded else 5)
	assert_eq(state.ledger.test_daily_amount(state.day), -1, "authentic morning before funding")
	var dawn_gold := state.gold
	var play := Play.new(db)
	play.test_daily_gold = funded
	play.fund_test_dawn(state)
	var grant := CampaignLedger.TEST_DAILY_GOLD if funded else 0
	assert_eq(state.gold, dawn_gold + grant, "only the opted-in morning adds gold")
	assert_eq(state.ledger.test_daily_amount(state.day), grant if funded else -1)
	# The stock morning these plans were written for: the campaign day now mends breaches
	# first on Linden Gate and Bellfoundry (tools/act1_breach_repair.gd).
	if state.gate_broken:
		CampaignEvents.repair_gate(state)
	StoryBot.prepare(db, state)
	var opening_gold := state.gold
	var opening_metal := state.metal
	var opening_id := state.next_id
	if funded:
		assert_eq(state.roster.size(), 50, "stock prep fills the authentic Bell d6 garrison")
		# The bot fills the keep to the old limits (StoryBot.room); the big garrison has more.
		assert_eq(state.roster.size(), StoryBot.room(state), "no hire slot left for the bot")
	var opening_cap := state.squad_cap()
	var prior := Play.DefenseBot.CampaignDay._morning(db, state)
	var ledger := state.ledger.entries.size()
	var report := Assist.reinforce_tactical(db, state, grant_limit)
	if report.is_empty():
		fail("a tactical plan must actually pass C++ admission")
		return
	assert_empty(state.audit())
	assert_false(state.verified)
	var hires := _paid(db, state, report, opening_gold, opening_metal, opening_id, ledger)
	if not funded:
		assert_true(hires > 0, "the two original late hiring regressions still hire")
	else:
		assert_eq(hires, 0, "a full funded Bell retry must not add an extra purchase")
		assert_eq(state.squad_cap(), opening_cap, "tactical prep did not increase the hire cap")
		assert_eq(state.roster.size(), StoryBot.room(state), "tactical retained the full garrison")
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
	_deployed(world, prior, report, expect_range)
	_repaired(db, world, prior, report, funded)


func _repaired(
	db: GameDB, world: SimWorld, prior: SiegeBattle, report: Dictionary, funded: bool
) -> void:
	var repaired: PackedInt32Array = report["repaired_sections"]
	var spent := DataConvert.to_int(report["repair_spent"])
	assert_eq(repaired.size(), DataConvert.to_int(report["breaches"]), "reported repairs")
	assert_true(repaired.size() <= db.rules.act1_bot.repair_limit, "ordinary repair limit")
	if funded:
		assert_true(not repaired.is_empty(), "this funded morning must close real breaches")
		assert_true(spent > 0, "this funded morning must actually pay for repairs")
	else:
		assert_true(repaired.is_empty(), "the low-purse fixtures must not spend the reserve")
		assert_eq(spent, 0, "no repair charge on the two low-purse mornings")
	for index: int in repaired:
		assert_eq(prior.fortress.segment(index).hp, 0, "repair started on a destroyed module")
		assert_true(world.siege.fortress.segment(index).hp > 0, "native module actually repaired")


func _paid(
	db: GameDB,
	state: CampaignState,
	report: Dictionary,
	gold: int,
	metal: int,
	opening_id: int,
	ledger: int
) -> int:
	var grant := 0
	var spent := 0
	var hire_debits := 0
	for index: int in range(ledger, state.ledger.entries.size()):
		var row := state.ledger.entries[index]
		var amount: int = row["amount"]
		if row["reason"] == Assist.ASSIST:
			grant += amount
		elif amount < 0:
			spent -= amount
			if row["reason"] == "hire":
				hire_debits += 1
	assert_eq(grant, DataConvert.to_int(report["granted"]), "actual tactical funding")
	assert_true(grant <= DataConvert.to_int(report["grant_limit"]), "prior assist cap")
	assert_eq(gold + grant - spent, state.gold, "actual tactical ledger debits")
	assert_true(
		(
			DataConvert.to_int(report.get("upgrades"))
			>= DataConvert.to_int(report.get("range_upgrades"))
		),
		"range levels are included in paid upgrade count"
	)
	assert_true(DataConvert.to_bool(report.get("protected_general")), "General was posted")
	assert_true(state.powder <= state.powder_cap(), "real powder cap")
	assert_true(
		state.metal <= metal or DataConvert.to_int(report["metal"]) > 0, "metal from paid stock"
	)
	var elite := 0
	for row: Dictionary in state.roster:
		if DataConvert.to_int(row.get("id")) < opening_id:
			continue
		var def := db.get_unit(StringName(str(row.get("kind"))))
		if def != null and def.tier == 5:
			assert_eq(CampaignEvents.rank_requirement(state, def), "")
			elite += 1
	assert_eq(elite, DataConvert.to_int(report["elite"]), "legally unlocked elite hires")
	var hires := elite + DataConvert.to_int(report["ranged"]) + DataConvert.to_int(report["melee"])
	assert_eq(state.next_id - opening_id, hires, "every reported hire has a new roster ID")
	assert_eq(hire_debits, hires, "every reported hire has an actual paid ledger entry")
	return hires


func _deployed(world: SimWorld, prior: SiegeBattle, report: Dictionary, expect_range: bool) -> void:
	var ranged := 0
	var general := false
	for u: SimUnit in world.units:
		if u.team != 0 or u.hp <= 0:
			continue
		if u.z > 0 and u.def.is_ranged():
			ranged += 1
		if u.def.id == &"captain":
			general = u.z == 0 and world.siege.fortress.courtyard_bounds().has_point(u.pos)
	assert_true(ranged > 0, "native wall shooters must actually be mounted")
	assert_true(general, "the General remains deployed inside the courtyard, not on a rampart")
	_artillery(world, prior, report, expect_range)


func _artillery(
	world: SimWorld, prior: SiegeBattle, report: Dictionary, expect_range: bool
) -> void:
	var actual: Array[SiegeTower] = []
	actual.append_array(world.siege.towers.values())
	actual.append_array(world.siege.works.towers)
	var new_heavy := 0
	var range_levels := 0
	var new_ranged_heavy := 0
	for tower: SiegeTower in actual:
		var old := _previous_tower(prior, tower)
		var new_heavy_here := (
			not tower.on_field() and old == null and tower.profile.id in Assist.HEAVY_TOWERS
		)
		if new_heavy_here:
			new_heavy += 1
			assert_true(tower.hp > 0, "reported new heavy is live at native tick 1")
		if tower.branch != SiegeTower.Branch.RANGE or tower.level <= 1:
			continue
		range_levels += tower.level - (old.level if old != null else 1)
		new_ranged_heavy += int(new_heavy_here)
		assert_true(tower.reach(world.db.siege) > tower.profile.reach, "native range bonus")
		assert_true(
			tower.damage_value(world.db.siege) > tower.profile.damage, "native damage bonus"
		)
	assert_true(new_heavy > 0, "these mornings can afford at least one real heavy emplacement")
	assert_eq(new_heavy, DataConvert.to_int(report.get("artillery")), "all new native heavies")
	assert_eq(range_levels, DataConvert.to_int(report.get("range_upgrades")), "native level delta")
	if expect_range:
		assert_true(range_levels > 0, "these mornings can afford a range upgrade")
		assert_true(new_ranged_heavy > 0, "at least one new native heavy gains range")
	else:
		assert_eq(range_levels, 0, "Bell can place a heavy but cannot afford its range branch")


func _previous_tower(prior: SiegeBattle, tower: SiegeTower) -> SiegeTower:
	if tower.on_field():
		for old: SiegeTower in prior.works.towers:
			if old.ground == tower.ground and old.profile.id == tower.profile.id:
				return old
		return null
	var old := prior.towers.get(tower.site) as SiegeTower
	return old if old != null and old.profile.id == tower.profile.id else null
