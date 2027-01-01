extends TestCase
## Chapter selection and paid muster are tested separately from the P6 balance survey.

const RUN := "test_expanded_chapter"
const Store = preload("res://src/core/story_campaign_checkpoint.gd")
const EXPANDED := "res://data/strategy_expanded.json"


func after_each() -> void:
	for slot: String in ["old", "new", "empty"]:
		var path := ProjectSettings.globalize_path(Store.slot_path(RUN, slot))
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func test_expanded_and_baseline_are_distinct_authored_graphs() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var old := StrategicChapter.load_default(db)
	var expanded := StrategicChapter.load_default(db, true)
	assert_empty(old.errors)
	assert_empty(expanded.errors)
	if not old.valid() or not expanded.valid():
		return
	assert_eq(old.places().size(), 5)
	assert_eq(expanded.places().size(), 10)
	assert_eq(old.db.story.prologue.size(), 2)
	assert_eq(expanded.db.story.prologue.size(), 7)
	assert_false(expanded.roads.identity() == old.roads.identity())
	assert_eq(expanded.mission_at("north_ridge"), "ridge_assault")
	assert_true(expanded.db.story.is_assault("ridge_assault"))
	assert_eq(expanded.mission_at("river_mill"), "")
	assert_true(expanded.base_rules.recruit_nodes.has("west_fork"))
	assert_false(old.base_rules.recruit_nodes.has("west_fork"))
	var policy := expanded.base_rules.write()
	assert_true(StrategicBaseRules.read(policy) != null)
	(policy["recruit_nodes"] as Array).append("west_fork")
	assert_true(StrategicBaseRules.read(policy) == null, "duplicate/fifth refused")
	(policy["recruit_nodes"] as Array)[-1] = "north_track"
	assert_true(StrategicBaseRules.read(policy) == null, "distinct fifth refused")
	(policy["recruit_nodes"] as Array).pop_back()
	(policy["recruit_nodes"] as Array)[-1] = "river_post"
	assert_true(StrategicBaseRules.read(policy) == null, "duplicate among four refused")
	assert_false(db.story.nodes.has("ridge_assault"))
	var first := StrategicCampaign.begin(old, RUN, "old")
	var second := StrategicCampaign.begin(expanded, RUN, "new")
	if first == null or second == null:
		fail("both authored campaigns must open")
		return
	assert_true(StrategicCampaign.load_slot(expanded, RUN, "old") == null)
	assert_true(StrategicCampaign.load_slot(old, RUN, "new") == null)
	var reopened := StrategicCampaign.load_slot(old, RUN, "old")
	assert_true(reopened != null)
	if reopened != null:
		assert_eq(reopened.snapshot.write(), first.snapshot.write())
	reopened = StrategicCampaign.load_slot(expanded, RUN, "new")
	assert_true(reopened != null)
	if reopened != null:
		assert_eq(reopened.snapshot.write(), second.snapshot.write())


func test_paid_muster_after_a_real_dawn_cannot_mint_stock_or_bypass_battle() -> void:
	var data: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(EXPANDED))
	data["stocks"]["player_gold"] = {"gold": 0}
	data["armies"][0]["party"] = []
	# This fixture uses its own numbers, not the provisional campaign balance.
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var militia := db.get_unit(&"militia")
	militia.cost_gold = 17
	militia.squad_size = 4
	for site: Dictionary in data["holdings"]["sites"]:
		for grant: Dictionary in site["yields"]:
			grant["amounts"] = {"gold": 11}
	var chapter := StrategicChapter.parse(JSON.stringify(data), db)
	assert_empty(chapter.errors)
	if not chapter.valid():
		return
	var campaign := StrategicCampaign.begin(chapter, RUN, "empty")
	if campaign == null:
		fail("empty lawful campaign must open")
		return
	var before := campaign.snapshot.write()
	assert_false(campaign.march("north_track"))
	assert_false(campaign.march("south_track"))
	assert_false(campaign.recruit_retinue())
	assert_eq(campaign.snapshot.write(), before)
	assert_eq(campaign.advance(1440), 1440)
	assert_eq(campaign.gold(), 22)
	var quote := campaign.recruit_quote()
	assert_true(DataConvert.to_bool(quote.get("ok")), str(quote))
	assert_eq(quote.get("gold"), 17)
	assert_true(campaign.recruit_retinue(), campaign.problem)
	assert_eq(campaign.gold(), 5)
	assert_eq(campaign.snapshot.estate.treasury.base_spends().size(), 1)
	var roster: StrategicArmyRoster = campaign.snapshot.estate.rosters[chapter.army]
	assert_eq(roster.squads().size(), 1)
	assert_eq(roster.squads()[0]["kind"], "militia")
	assert_eq(roster.squads()[0]["fit"], 4)
	assert_true(campaign.march("north_track"), campaign.problem)
	# The army is en route: there must be no forged or pre-credited result.
	assert_false(campaign.snapshot.story.has_fact("road_bandits_won"))
	assert_eq(campaign.advance(300), 300)
	assert_true(campaign.snapshot.pending_request() != null)
	if campaign.snapshot.pending_request() != null:
		assert_eq(campaign.snapshot.pending_request().mission_id, "road_bandits")


func test_standalone_expedition_uses_checked_budget_without_an_act_stage() -> void:
	var data: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(EXPANDED))
	for row: Dictionary in data["entries"]:
		if row["id"] == "ridge_assault":
			row["budget"] = 1000
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var director := db.rules.director
	director.challenge_budget_percent = [80, 100, 125]
	director.story_daily_enemy_cap = 1100
	var chapter := StrategicChapter.parse(JSON.stringify(data), db)
	assert_empty(chapter.errors)
	if not chapter.valid():
		return
	var state := CampaignState.new(db.rules.economy)
	state.story_id = "ridge_assault"
	assert_false(chapter.db.story.stages.has(state.story_id))
	for row: Array in [[-1, 800], [0, 1000], [1, 1100]]:
		state.challenge = row[0]
		assert_eq(StoryEnemyBudget.expedition(state, chapter.db), row[1])
	state.story_id = "road_escort"
	assert_eq(StoryEnemyBudget.expedition(state, chapter.db), 0)
	state.story_id = "no_such_battle"
	assert_eq(StoryEnemyBudget.expedition(state, chapter.db), 0)
	state.story_id = "ridge_assault"
	# Corrupted in-memory authored definitions cannot silently inherit an Act I budget.
	chapter.db.story.nodes[state.story_id]["budget"] = 999999
	assert_eq(StoryEnemyBudget.expedition(state, chapter.db), 0)
	# Ordinary paired-stage expedition remains on its own stage curve and bonus.
	director.story_daily_enemy_cap = 2000
	director.story_first_day_gold.fill(500)
	director.story_last_day_gold.fill(500)
	director.west_front_bonus_percent = 10
	state.story_id = "iron_chapel"
	state.challenge = 0
	state.day = 1
	state.duration = 1
	assert_true(db.story.stages.has(state.story_id))
	assert_eq(StoryEnemyBudget.expedition(state, db), 550)


func test_authored_assault_reservation_fits_each_native_purse_ceiling() -> void:
	# Data compatibility, not a test of today's exact balance: derive the ceiling
	# from the production constructor's existing explicit expedition rule.
	var chapter := StrategicChapter.load_default(GameDB.load_default(SimWorld.TICK_RATE), true)
	assert_empty(chapter.errors)
	if not chapter.valid():
		return
	var opening := chapter.open(RUN, "check_cap")
	if opening == null:
		fail("authored expanded chapter cannot open")
		return
	for mission: String in chapter.db.story.prologue:
		if not chapter.db.story.is_assault(mission):
			continue
		var permit: Dictionary = opening.estate.permits.write().get(mission, {})
		var contribution: Dictionary = permit.get("amounts", {})
		assert_eq(contribution.get("powder"), 0)
		for level: int in [-1, 0, 1]:
			var state := chapter.prepare(mission, level)
			if state == null:
				fail("authored assault does not prepare")
				return
			var budget := StoryEnemyBudget.expedition(state, chapter.db)
			var limit := budget * state.economy.expedition_gold_percent / 100
			assert_true(
				DataConvert.to_int(contribution.get("gold")) <= limit,
				"funded %s cap exceeds the native purse at level %d" % [mission, level]
			)
			# A budget below the paid fortress/defence cost must not create an
			# empty opposing roster. The native owner correctly refuses that case.
			if not CampaignBattle.begin(state, false):
				fail("authored expedition cannot begin")
				return
			var world := BattleSetup.from_replay(
				chapter.db, CampaignBattle.scenario(state, chapter.db)
			)
			if (
				world == null
				or world.assault_player == null
				or world.assault_player.director == null
			):
				fail("authored expedition did not construct")
				return
			var army_spend := world.assault_player.director.spent.get("army", 0) as int
			var defender_count := 0
			for squad: SimSquad in world.squads:
				if squad.team == 0:
					defender_count += 1
			assert_true(army_spend > 0 and defender_count > 0, "requires paid opposing squads")
