extends TestCase
## Faster morning preparation (hire like yesterday, repair all) and challenge rules with
## their achievements.

const Progress = preload("res://src/core/platform_progress.gd")
const ACHIEVEMENTS: String = "user://trials-achievements.json"

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_hire_like_yesterday_repeats_the_previous_morning() -> void:
	var state := CampaignState.start(db, 21, 1, 0)
	assert_eq(state.repeat_hires(db), "Nothing was hired yesterday.")
	state.roster.resize(6)
	assert_eq(state.hire(db, &"archer"), "")
	assert_eq(state.hire(db, &"militia"), "")
	assert_eq(state.hires_today, PackedStringArray(["archer", "militia"]))
	state.phase = CampaignState.Phase.NIGHT
	assert_true(state.advance())
	assert_eq(state.hires_yesterday, PackedStringArray(["archer", "militia"]))
	assert_true(state.hires_today.is_empty(), "a new morning starts a new list")
	var squads := state.roster.size()
	assert_eq(state.repeat_hires(db), "Hired 2 squads, as yesterday.")
	assert_eq(state.roster.size(), squads + 2)
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_eq(loaded.hires_yesterday, state.hires_yesterday, "the lists survive a save")
	assert_true(CampaignCodec._read_hires(["archer", "dragon", "nothing", 5], db).size() == 1)


func test_repair_all_spends_gold_until_the_walls_are_whole() -> void:
	var state := CampaignState.start(db, 22, 1, 0)
	assert_eq(CampaignFort.repair_all(state, db), "Nothing needs repair.")
	var walls: Array = state.fort["walls"]
	for i in walls.size():
		walls[i] = maxi(1, DataConvert.to_int(walls[i]) - 300)
	var gold := state.gold
	assert_true(CampaignFort.repair_all(state, db).begins_with("Repairs done for"))
	assert_true(state.gold < gold)
	assert_empty(state.audit(), "repairs go through the gold ledger")


func test_challenge_rules_restrict_hiring_towers_gate_income_and_reloading() -> void:
	var state := CampaignState.start(db, 23, 1, 0)
	state.roster.resize(6)
	state.trials = CampaignState.ALL_TRIALS
	assert_eq(state.hire(db, &"swordsman"), "Challenge: only shooters may be hired.")
	assert_eq(state.hire(db, &"archer"), "")
	var tower := CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, 1, &"cannon")
	assert_eq(tower, "Challenge: no new towers or upgrades.")
	var trap := CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TRAP, 1, &"stakes")
	assert_true(trap.is_empty() or not trap.begins_with("Challenge"), "traps stay allowed")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_true(world.siege.gate_sealed)
	world.siege.set_gate(world, SiegeCommand.Action.OPEN_GATE)
	assert_false(world.siege.fortress.segments[world.siege.fortress.gate_index].leaves_open)
	var gold := state.gold
	state.phase = CampaignState.Phase.NIGHT
	state.advance()
	var full := db.rules.economy.income - db.rules.economy.upkeep * state.roster.size()
	assert_true(state.gold - gold < full, "lean years halve the income")
	var flow := CampaignFlow.new()
	flow.db = db
	flow.state = state
	flow.retry = CampaignCodec.encode(state)
	assert_false(flow._restore("retry"))
	assert_true(flow.notice.begins_with("Challenge"))
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_eq(loaded.trials, CampaignState.ALL_TRIALS, "the rules are saved and signed")


func test_a_won_campaign_under_challenges_earns_their_achievements() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ACHIEVEMENTS))
	var progress := Progress.new(ACHIEVEMENTS)
	progress._ready()
	var state := CampaignState.start(db, 24, 1, 0)
	state.trials = CampaignState.Trial.IRON_GATE | CampaignState.Trial.LEAN_YEARS
	progress.record_campaign(state)
	assert_eq(progress.unlocked.size(), 0, "only a victory counts")
	state.phase = CampaignState.Phase.VICTORY
	state.verified = false
	progress.record_campaign(state)
	assert_eq(progress.unlocked.size(), 0, "an unverified campaign earns nothing")
	state.verified = true
	progress.record_campaign(state)
	assert_true(progress.unlocked.has("TRIAL_GATE") and progress.unlocked.has("TRIAL_LEAN"))
	assert_false(progress.unlocked.has("TRIAL_THREE"))
	state.trials = CampaignState.ALL_TRIALS
	progress.record_campaign(state)
	assert_true(progress.unlocked.has("TRIAL_THREE"))
	for id: String in Progress.TRIALS:
		assert_true(progress.definitions.has(id), "%s is described" % id)
	progress.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ACHIEVEMENTS))


func test_bulk_repairs_tell_the_player_about_spend_and_the_unrepaired_gate() -> void:
	var state := CampaignState.start(db, 12, 0, 0)
	var siege := SiegeBattle.new(db.siege, CampaignFort.field_for(db, state.fort))
	CampaignFort.restore(siege, state.fort)
	var gate_index := siege.fortress.gate_index
	var neighbor := maxi(0, gate_index - 1)
	var walls: Array = state.fort["walls"]
	var gate_before := DataConvert.to_int(walls[gate_index]) - 40
	walls[gate_index] = gate_before
	walls[neighbor] = DataConvert.to_int(walls[neighbor]) - 40
	var gold := state.gold
	var paid := CampaignFort.wall_repair_price(state.economy)
	assert_eq(
		CampaignFort.repair_all(state, db),
		"Repairs done for %d gold. Gates still need a working smithy." % paid
	)
	assert_eq(state.gold, gold - paid)
	assert_eq(state.fort["walls"][gate_index], gate_before)
	assert_eq(state.fort["walls"][neighbor], siege.fortress.segment(neighbor).max_hp)
	assert_eq(CampaignFort.repair_all(state, db), CampaignSmithy.GATE_LOCK)
	assert_eq(state.gold, gold - paid, "repeating the action charges nothing for the blocked gate")
	assert_empty(state.audit())


func test_bulk_repair_matches_the_round_robin_orders_with_tight_spending() -> void:
	var state := CampaignState.start(db, 12, 0, 0)
	CampaignSupplyFixture.commission(db, state)
	var layout := SiegeBattle.new(db.siege, CampaignFort.field_for(db, state.fort))
	CampaignFort.restore(layout, state.fort)
	var walls: Array = state.fort["walls"]
	for index: int in [1, layout.fortress.gate_index, 7, 13, 16]:
		walls[index] = DataConvert.to_int(walls[index]) - 360
	state.pay("stock", state.gold - 271)
	var reference := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(reference != null)
	if reference == null:
		return
	var progress := true
	var num_sections := CampaignPerimeter.count_sections(layout.fortress)
	while progress:
		progress = false
		for index in num_sections:
			var why := CampaignFort.change(reference, db, SiegeCommand.Action.REPAIR, index, &"")
			progress = progress or why.is_empty()
	assert_true(CampaignFort.repair_all(state, db).begins_with("Repairs done for"))
	assert_eq(CampaignCodec.encode(state), CampaignCodec.encode(reference))
	assert_empty(state.audit())
