extends TestCase
## Campaign progression (0.14.0): hero levels over the whole story, the battle reward carried
## whole between story scenes, lasting research and relic boons, the warehouse's stores and
## the infirmary that carries off the fallen. Numbers: the "progress" section of rules.json.

var db: GameDB
var progress: ProgressRules


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	progress = db.rules.progress


## Heroes used to reach their last level (5) by the sixth of 42 scenes. The curve now has ten
## levels; its first four steps are the old 30 per level, so saved squads keep their levels.
func test_hero_levels_last_the_whole_story() -> void:
	assert_eq(HeroProgress.level(0, progress), 1)
	assert_eq(HeroProgress.level(29, progress), 1)
	for old_level in range(2, 6):
		var xp := (old_level - 1) * HeroProgress.LEVEL_XP
		assert_eq(HeroProgress.level(xp, progress), old_level, "old curve at %d xp" % xp)
	var top: int = progress.hero_level_xp[-1]
	assert_eq(HeroProgress.level(top - 1, progress), HeroProgress.MAX_LEVEL - 1)
	assert_eq(HeroProgress.level(top, progress), HeroProgress.MAX_LEVEL)
	assert_eq(HeroProgress.level(HeroProgress.MAX_XP, progress), HeroProgress.MAX_LEVEL)
	assert_eq(HeroProgress.to_next(0, progress), HeroProgress.LEVEL_XP)
	assert_eq(HeroProgress.to_next(top, progress), 0)
	var battles := top / progress.battle_xp
	assert_true(battles >= 30, "the last level takes %d won battles" % battles)
	assert_true(top <= HeroProgress.MAX_XP, "the curve fits the save bound")


func test_a_falling_level_curve_is_rejected() -> void:
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(RulesCatalog.PATH))
	var section: Dictionary = raw["progress"]
	var curve: Array = section["hero_level_xp"]
	curve[5] = curve[4]
	var broken := RulesCatalog.parse(JSON.stringify(raw), SimWorld.TICK_RATE)
	assert_true("cost more and more" in " ".join(broken.errors))
	assert_empty(db.rules.errors)


func test_late_hero_perks() -> void:
	var heroes := db.rules.heroes
	var perks := Leadership.perks(heroes, HeroProgress.MAX_LEVEL, 0, progress)
	assert_true("Tactician" in perks and "Paragon" in perks, str(perks))
	assert_false("Tactician" in Leadership.perks(heroes, progress.tactician_level - 1, 0, progress))
	var cooldown := heroes.ability_cooldown_ticks
	assert_eq(HeroProgress.cooldown(progress, progress.tactician_level - 1, cooldown), cooldown)
	assert_true(HeroProgress.cooldown(progress, progress.tactician_level, cooldown) < cooldown)
	var state := CampaignState.start(db, 5, 1, 0)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var captain := _hero_squad(world)
	var other: SimSquad
	for squad in world.squads:
		if squad.team == 0 and squad != captain:
			other = squad
			break
	captain.hero_level = progress.paragon_level - 1
	var reach := heroes.legend_aura_range
	other.anchor = captain.anchor + Vector2(reach * 1.1, 0)
	var before := Leadership.resolve_bonus(world, other)
	captain.hero_level = progress.paragon_level
	assert_true(HeroProgress.aura_range(db.rules, captain) > reach * 1.1)
	assert_eq(
		Leadership.resolve_bonus(world, other) - before,
		Leadership.aura_of(heroes, captain) + progress.paragon_resolve + heroes.command_resolve,
		"a paragon's aura reaches further and is stronger"
	)


## A hero with more experience than the old cap (120) is saved and fights at its new level.
func test_high_level_heroes_are_saved_and_fight_at_their_level() -> void:
	var state := CampaignState.start(db, 5, 1, 0)
	var hero := _hero_row(state)
	HeroProgress.experience(hero, 500)
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(loaded != null, "500 xp is a valid save")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(loaded, db))
	assert_eq(_hero_squad(world).hero_level, HeroProgress.level(500, progress))
	assert_true(_hero_squad(world).hero_level > 5)
	hero["xp"] = HeroProgress.MAX_XP + 1
	assert_eq(CampaignCodec.decode(CampaignCodec.encode(state), db), null, "beyond the bound")


## Saves of 0.13 have no "boons" key; they still load (signed, verified) with none.
func test_saves_from_before_boons_still_load() -> void:
	var state := CampaignState.start(db, 7, 1, 0)
	HeroProgress.experience(_hero_row(state), 120)
	var root: Dictionary = JSON.parse_string(CampaignCodec.encode(state))
	var data: Dictionary = root["state"]
	data.erase("boons")
	root["signature"] = Seal.signature_of(JSON.stringify(data))
	var loaded := CampaignCodec.decode(JSON.stringify(root), db)
	assert_true(loaded != null, "an old save loads")
	assert_true(loaded.verified, "and stays verified")
	assert_true(loaded.boons.is_empty())
	assert_eq(HeroProgress.level(DataConvert.to_int(_hero_row(loaded)["xp"]), progress), 5)
	data["boons"] = ["gold", "gold"]
	root["signature"] = Seal.signature_of(JSON.stringify(data))
	assert_eq(CampaignCodec.decode(JSON.stringify(root), db), null, "a boon twice")
	data["boons"] = ["wings"]
	root["signature"] = Seal.signature_of(JSON.stringify(data))
	assert_eq(CampaignCodec.decode(JSON.stringify(root), db), null, "an unknown boon")


## A better rating still matters below the carry cap.
func test_only_a_share_of_the_last_battle_reward_carries() -> void:
	var economy := db.rules.economy
	var excellent := _scene_end(496, 120)
	var normal := _scene_end(276, 120)
	var carry_excellent := StoryProfile.carried_gold(excellent, progress)
	var carry_normal := StoryProfile.carried_gold(normal, progress)
	assert_eq(carry_excellent, economy.story_base_gold + 496 / 2 + 120 / 3)
	assert_eq(carry_excellent - carry_normal, (496 - 276) / 2, "the rating still matters")
	var spent := _scene_end(400, 0)
	spent.pay("fort", 300)  # gold spent at night after the battle: only what is left carries
	assert_eq(StoryProfile.carried_gold(spent, progress), economy.story_base_gold + 50)
	var profile := StoryProfile.new()
	profile.battle = excellent
	var next := CampaignState.start(db, 5, 0, 0)
	profile._carry(next, db)
	var stores := progress.story_warehouse_gold
	assert_eq(next.gold, mini(economy.gold_limit, carry_excellent + stores))
	assert_empty(next.audit(), "the carry passes the ledger audit")


func test_hoarded_gold_cannot_bypass_the_cap_even_with_a_warehouse() -> void:
	var economy := db.rules.economy
	var profile := StoryProfile.new()
	profile.battle = _scene_end(9000, 9000)
	var next := CampaignState.start(db, 5, 0, 0)
	profile._carry(next, db)
	assert_eq(next.gold, economy.story_base_gold + progress.story_gold_carry_cap)
	assert_empty(next.audit(), "the capped carry passes the ledger audit")
	assert_eq(next.ledger.entries.size(), 1, "the warehouse cannot add gold beyond the cap")


## The warehouse used to come back free in every scene and only punished when it blew up.
## Standing to the end it now sends its stores to the next scene; a ruin rebuilds cheaper.
func test_a_standing_warehouse_sends_its_stores_on() -> void:
	var profile := StoryProfile.new()
	profile.battle = _scene_end(300, 0)
	var kept := CampaignState.start(db, 5, 0, 0)
	profile._carry(kept, db)
	profile.battle.buildings.erase("warehouse")
	var lost := CampaignState.start(db, 5, 0, 0)
	profile._carry(lost, db)
	assert_eq(kept.gold - lost.gold, progress.story_warehouse_gold)
	assert_empty(kept.audit())
	assert_true(lost.buildings.has("warehouse"), "a new scene, a new warehouse")
	var full := db.rules.economy.building_cost["warehouse"]
	lost.buildings.erase("warehouse")
	assert_eq(lost.building_price("warehouse"), full * progress.warehouse_rebuild_percent / 100)
	var gold := lost.gold
	assert_eq(lost.build(db, "warehouse"), "")
	assert_eq(gold - lost.gold, full * progress.warehouse_rebuild_percent / 100)


## Free reinforcements made the infirmary pointless in the story. It now carries a share of
## the fallen (every fallen hero) off the field as wounded: veterans and heroes survive.
func test_the_infirmary_carries_off_the_fallen() -> void:
	var without := _battle_with_losses(false)
	var with := _battle_with_losses(true)
	assert_true(_hero_row(without, &"marshal").is_empty(), "a fallen marshal needs an infirmary")
	var hero := _hero_row(with, &"marshal")
	assert_false(hero.is_empty(), "the infirmary carries the marshal off")
	if hero.is_empty():
		return
	assert_eq((hero["wounded"] as Array).size(), 1)
	assert_true(DataConvert.to_int(hero["xp"]) > 0, "and the hero keeps learning")
	var general := _hero_row(without, &"captain")
	var general_with_infirmary := _hero_row(with, &"captain")
	assert_eq(general.get("wounded"), [without.day + 1], "the General rests until dawn")
	assert_eq(general_with_infirmary.get("wounded"), general.get("wounded"))
	assert_true(_wounded(with) > _wounded(without), "more wounded, fewer dead")
	var loaded := CampaignCodec.decode(CampaignCodec.encode(with), db, true)
	assert_true(loaded != null, "the carried off fit the save format")


func test_research_and_relics_last_the_whole_scene() -> void:
	var profile := StoryProfile.new()
	profile.choices = PackedStringArray(["reserve", "field_orders", "stonework"])
	profile.relics = PackedStringArray(["moon_glass"])
	profile.equipped = "moon_glass"
	var state := profile.prepare(db, db.story.start)
	assert_eq(state.boons, PackedStringArray(["powder", "training", "armor", "mana"]))
	var gunner := db.get_unit(&"arquebusier")
	var archer := db.get_unit(&"archer")
	assert_eq(state.hire_price(gunner), gunner.cost_gold * progress.boon_hire_percent / 100)
	assert_eq(state.hire_price(archer), archer.cost_gold)
	var replay := CampaignBattle.scenario(state, db)
	var settings: Dictionary = replay.setup["campaign"]
	assert_eq(DataConvert.to_int(settings["wall_guard"]), progress.boon_wall_guard_percent)
	var plain := StoryProfile.new().prepare(db, db.story.start)
	var plain_settings: Dictionary = CampaignBattle.scenario(plain, db).setup["campaign"]
	assert_false(plain_settings.has("wall_guard"))
	assert_eq(StoryBoons.xp_percent(progress, state.boons), progress.boon_xp_percent)
	assert_eq(StoryBoons.reward_percent(progress, state.boons), 100)
	assert_eq(
		StoryBoons.reward_percent(progress, PackedStringArray(["gold"])),
		progress.boon_reward_percent
	)
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_eq(loaded.boons, state.boons, "boons are saved")
	state.buildings["war_school"] = true  # tier 4 needs it (0.16.0)
	assert_eq(state.hire(db, &"arquebusier"), "")
	assert_empty(state.audit())


## A scene's state after its last battle: [param reward] gold won, [param rest] gold besides.
func _scene_end(reward: int, rest: int) -> CampaignState:
	var state := CampaignState.start(db, 5, 0, 0)
	state.story_id = db.story.start
	state.open_balance("carry", rest)
	state.earn("assault", reward)
	return state


## Removes both heroes and half of each normal squad in one battle.
func _battle_with_losses(infirmary: bool) -> CampaignState:
	var state := CampaignState.start(db, 11, 1, 0)
	state.reinforce(db.get_unit(&"marshal"))
	if infirmary:
		state.buildings["infirmary"] = true
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	for squad in world.squads:
		if squad.team == 0:
			var keep := 0 if squad.def.has_tag(&"hero") else squad.members.size() / 2
			squad.members.resize(keep)
	CampaignBattle._update_roster(state, world)
	return state


func _wounded(state: CampaignState) -> int:
	var count := 0
	for row in state.roster:
		count += (row["wounded"] as Array).size()
	return count


func _hero_row(state: CampaignState, kind: StringName = &"") -> Dictionary:
	for row in state.roster:
		var id := StringName(str(row["kind"]))
		if (kind == &"" or id == kind) and db.get_unit(id).has_tag(&"hero"):
			return row
	return {}


func _hero_squad(world: SimWorld) -> SimSquad:
	for squad in world.squads:
		if squad.team == 0 and squad.def.has_tag(&"hero"):
			return squad
	return null
