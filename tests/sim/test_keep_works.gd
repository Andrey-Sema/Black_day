extends TestCase
## Story keep works bought with renown, and the veteran hero's path.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_renown_buys_ranks_in_order_between_scenes() -> void:
	var rules := db.rules.keep
	var profile := StoryProfile.new()
	assert_eq(profile.renown(rules, db.story), 0)
	assert_false(profile.upgrade_keep(rules, db.story, "masonry"), "no renown yet")
	for i in 4:
		profile.completed.append(profile.unlocked(db.story)[0])
	var earned := profile.renown_earned(db.story)
	assert_true(earned >= 4, "one per scene, more for bosses")
	assert_true(profile.upgrade_keep(rules, db.story, "masonry"))
	assert_eq(KeepWorks.rank(profile.keep, "masonry"), 1)
	assert_eq(profile.renown(rules, db.story), earned - rules.rank_cost[0])
	assert_false(profile.upgrade_keep(rules, db.story, "towers"), "unknown branch")
	profile.battle = CampaignState.start(db, 1, 1, 0)
	assert_false(profile.upgrade_keep(rules, db.story, "garrison"), "not during a scene")
	profile.battle.phase = CampaignState.Phase.VICTORY
	assert_true(profile.upgrade_keep(rules, db.story, "garrison"))
	profile.battle = null
	var saved := StoryCodec.encode(profile)
	var loaded := StoryCodec.decode(saved, db)
	assert_true(loaded != null)
	assert_eq(loaded.keep, profile.keep, "ranks are saved and signed")
	profile.keep = {"masonry": 3, "artillery": 3, "garrison": 3}
	assert_eq(StoryCodec.decode(StoryCodec.encode(profile), db), null, "more than renown paid")
	assert_eq(KeepWorks.read({"masonry": 4}), null)
	assert_eq(KeepWorks.read({"walls": 1}), null)
	assert_eq(KeepWorks.read(null), {})


func test_ranks_strengthen_walls_towers_repairs_and_the_garrison() -> void:
	var rules := db.rules.keep
	var state := CampaignState.start(db, 9, 1, 0)
	var cap := state.squad_cap()
	state.keep = {"masonry": 3, "artillery": 3, "garrison": 3}
	assert_eq(state.squad_cap(), cap + rules.squad_slots)
	state.reinforce(db.get_unit(&"archer"))
	assert_eq(DataConvert.to_int(state.roster.back()["xp"]), rules.recruit_xp, "drilled recruits")
	var replay := CampaignBattle.scenario(state, db)
	var settings: Dictionary = replay.setup["campaign"]
	assert_eq(DataConvert.to_int(settings["wall_guard"]), rules.wall_guard_percent * 2)
	assert_eq(DataConvert.to_int(settings["tower_damage"]), rules.tower_damage_percent * 2)
	assert_eq(DataConvert.to_int(settings["tower_reach"]), rules.tower_reach_percent)
	var world := BattleSetup.from_replay(db, replay)
	assert_eq(world.siege.wall_guard, rules.wall_guard_percent * 2)
	var section := world.siege.fortress.segments[0]
	var before := section.hp
	world.siege.damage_wall(world, section, 100)
	assert_eq(before - section.hp, 100 * (100 - world.siege.wall_guard) / 100, "walls hold")
	var walls: Array = state.fort["walls"]
	walls[0] = DataConvert.to_int(walls[0]) - 400
	var damaged := DataConvert.to_int(walls[0])
	assert_eq(CampaignFort.change(state, db, SiegeCommand.Action.REPAIR, 0, &""), "")
	var repaired := DataConvert.to_int((state.fort["walls"] as Array)[0]) - damaged
	assert_true(repaired > db.rules.economy.repair_amount, "masons repair more: %d" % repaired)
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_eq(loaded.keep, state.keep)


func test_a_veteran_hero_chooses_a_path_once() -> void:
	var state := CampaignState.start(db, 5, 1, 0)
	var hero: Dictionary = {}
	for row in state.roster:
		if db.get_unit(StringName(str(row["kind"]))).has_tag(&"hero"):
			hero = row
	assert_false(hero.is_empty(), "the campaign starts with a hero")
	var id := DataConvert.to_int(hero["id"])
	assert_true(HeroProgress.choose_mastery(state, id, "inspiring", db).begins_with("The hero"))
	HeroProgress.experience(hero, HeroProgress.LEVEL_XP * 2)
	assert_eq(HeroProgress.choose_mastery(state, id, "bold", db), "Choose a hero's path.")
	assert_eq(HeroProgress.choose_mastery(state, id, "inspiring", db), "")
	assert_eq(HeroProgress.mastery(hero), HeroProgress.Mastery.INSPIRING)
	assert_true(HeroProgress.choose_mastery(state, id, "steady", db).contains("already"))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var captain: SimSquad
	var other: SimSquad
	for squad in world.squads:
		if squad.team == 0 and squad.def.has_tag(&"hero"):
			captain = squad
		elif squad.team == 0 and other == null:
			other = squad
	assert_eq(captain.hero_mastery, HeroProgress.Mastery.INSPIRING)
	other.anchor = captain.anchor + Vector2(20, 0)
	var heroes := db.rules.heroes
	assert_true(Leadership.resolve_bonus(world, other) >= heroes.legend_aura_resolve, "aura")
	assert_eq(
		Leadership.perks(heroes, captain.hero_level, captain.hero_mastery),
		PackedStringArray(["Inspiring"])
	)
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(loaded != null, "the path is saved")
	hero["mastery"] = "bold"
	assert_eq(CampaignCodec.decode(CampaignCodec.encode(state), db), null, "unknown path")


func test_the_survey_bot_spends_renown_like_a_player() -> void:
	assert_eq(StoryBot.buy_keep(db.rules.keep, 0), {})
	assert_eq(StoryBot.buy_keep(db.rules.keep, 3), {"artillery": 1, "masonry": 1, "garrison": 1})
	var full := StoryBot.buy_keep(db.rules.keep, 100)
	for branch in KeepWorks.BRANCHES:
		assert_eq(KeepWorks.rank(full, branch), KeepWorks.MAX_RANK, branch)
	assert_eq(StoryBot.renown_before(db, db.story.order[0]), 0, "nothing before the first scene")
	assert_true(StoryBot.renown_before(db, db.story.order[5]) >= 5)


## Bug: the smithy's 2 armour and the garrison's third rank met a clamp at 2, so the rank
## bought nothing for anyone with a smithy.
func test_garrison_armour_adds_to_the_smithy() -> void:
	var state := CampaignState.start(db, 9, 1, 0)
	CampaignSupplyFixture.commission(db, state)
	state.keep = {"garrison": 3}
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_eq(world.supplies.armor, 2 + db.rules.keep.armor, "smithy plus garrison works")


## The inspiring path used to lose the steady bonus and gain nothing at the legend level
## (both paths had the same legend aura); now its legend aura is stronger.
func test_an_inspiring_legend_outshines_a_steady_one_for_the_line() -> void:
	var state := CampaignState.start(db, 5, 1, 0)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var captain: SimSquad
	var other: SimSquad
	for squad in world.squads:
		if squad.team == 0 and squad.def.has_tag(&"hero"):
			captain = squad
		elif squad.team == 0 and other == null:
			other = squad
	other.anchor = captain.anchor + Vector2(20, 0)
	var heroes := db.rules.heroes
	captain.hero_level = heroes.legend_level
	captain.hero_mastery = HeroProgress.Mastery.STEADY
	var steady_line := Leadership.resolve_bonus(world, other)
	var steady_self := Leadership.resolve_bonus(world, captain)
	captain.hero_mastery = HeroProgress.Mastery.INSPIRING
	var inspiring_line := Leadership.resolve_bonus(world, other)
	var inspiring_self := Leadership.resolve_bonus(world, captain)
	var gain := heroes.inspiring_aura_resolve - heroes.legend_aura_resolve
	assert_eq(inspiring_line - steady_line, gain, "the line stands firmer")
	assert_true(gain > 0, "an inspiring legend lends more than a steady one")
	assert_true(steady_self > inspiring_self, "a steady legend's own squad stands firmest")
	captain.hero_level = heroes.veteran_level
	assert_eq(Leadership.aura_of(heroes, captain), heroes.legend_aura_resolve, "early aura")
	captain.hero_mastery = HeroProgress.Mastery.STEADY
	assert_eq(Leadership.aura_of(heroes, captain), 0, "a steady veteran has no aura yet")
