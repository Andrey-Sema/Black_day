extends TestCase

const PHASE := CampaignState.Phase

const STORY_CHALLENGE: int = -1
## The bot of Act 1 plays every this many scenes to the end (and the finale).
const FIGHT_EVERY: int = 4

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_validates_graph_links_and_reward_references() -> void:
	assert_empty(db.story.errors)
	assert_eq(db.story.order.size(), StoryCatalog.MISSION_COUNT)
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(StoryCatalog.PATH))
	var entries: Array = raw["entries"]
	var first: Dictionary = entries[0]
	first["next"] = ["bogus", db.story.start]
	first["relic"] = "missing_reward"
	var broken := StoryCatalog.parse(JSON.stringify(raw), db)
	assert_true("invalid content" in " ".join(broken.errors))
	assert_true("invalid forward route" in " ".join(broken.errors))


## The bot plays every FIGHT_EVERY-th scene and the finale to the end; the scenes between are
## prepared and then won outright (each battle on its own is test_story_scenes_..., this test
## is about what a story carries from scene to scene).
func test_bot_reaches_end_of_act_one_with_persistent_upgrades() -> void:
	_gentle_story()
	var profile := StoryProfile.new()
	profile.name = "story_test"
	var initial_veteran_id := 1
	var fought := 0
	while not profile.unlocked(db.story).is_empty() and not db.story.finished(profile.completed):
		var id := profile.unlocked(db.story)[0]
		var state := profile.prepare(db, id)
		if state == null:
			fail("unavailable stage " + id)
			return
		if profile.completed.size() % FIGHT_EVERY == 0 or db.story.next_after(id).is_empty():
			fought += 1
			if not _finish(state):
				return
		else:
			_prepare(state)
			state.phase = PHASE.VICTORY
			state.day = state.duration
		assert_true(profile.record_victory(db), id)
		var options := profile.research_options(db.story)
		if not options.is_empty():
			var a: Dictionary = options[0]
			var b: Dictionary = options[1]
			assert_true(profile.research(db.story, str(a["id"])))
			assert_false(profile.research(db.story, str(b["id"])))
		if profile.completed.size() >= 4 and profile.specialty.is_empty():
			assert_true(profile.specialize(db.story, "artillery"))
		if not profile.relics.is_empty():
			assert_true(profile.equip(profile.relics[0]))
		var encoded := StoryCodec.encode(profile)
		var loaded := StoryCodec.decode(encoded, db)
		if loaded == null:
			fail("invalid checkpoint after " + id)
			return
		assert_eq(StoryCodec.encode(loaded), encoded)
		assert_true(loaded.battle.next_id > initial_veteran_id)
		profile = loaded
	assert_true(db.story.next_after(profile.completed[-1]).is_empty(), "the campaign ended")
	assert_true(profile.completed.size() >= 7)
	assert_true(profile.choices.size() == db.story.research.size())
	assert_true(profile.specialty == "artillery")
	assert_true(profile.verified, "an honest playthrough stays verified")
	assert_true(fought >= 3, "fought %d scenes" % fought)


## All twelve Act 1 scenes are playable, in two parts of six so that parallel test runs share
## them out (tools/run_tests.sh --jobs).
func test_story_scenes_01_to_06_are_playable() -> void:
	_scenes(0)


func test_story_scenes_07_to_12_are_playable() -> void:
	_scenes(6)


func _scenes(first: int) -> void:
	_gentle_story()
	for id: String in db.story.order.slice(first, first + 6):
		var row := db.story.nodes[id]
		var state := CampaignState.start(
			db,
			DataConvert.to_int(row["seed"]),
			DataConvert.to_int(row["difficulty"]),
			DataConvert.to_int(row["oaths"])
		)
		state.story_id = id
		state.duration = DataConvert.to_int(row["days"])
		assert_true(_finish(state), id)


func test_a_fallen_named_squad_stays_out_of_the_next_encounter() -> void:
	var profile := StoryProfile.new()
	var state := profile.prepare(db, db.story.start)
	var victim: Dictionary = state.roster.pop_back()
	var lost_id := DataConvert.to_int(victim["id"])
	state.phase = PHASE.VICTORY
	state.day = state.duration
	assert_true(profile.record_victory(db))
	var next := profile.prepare(db, profile.unlocked(db.story)[0])
	for entry in next.roster:
		assert_false(DataConvert.to_int(entry["id"]) == lost_id)
	assert_true(next.next_id >= state.next_id)


## Plays [param state] to the end with the scripted garrison. Content checks run at the Story
## challenge made gentle again (_gentle_story): the bot has no micro, so it is only expected to
## beat the gentlest setting
## (Standard and Hard are measured by tools/difficulty_survey.gd, see docs/BALANCE.md).
func _finish(state: CampaignState) -> bool:
	state.challenge = STORY_CHALLENGE
	# Keep the old test-only purse on the one-day fixture; this is not a balance test.
	var director := db.rules.director
	var pressure := DataConvert.to_int(db.story.nodes[state.story_id]["budget"]) * 72 / 100
	var gold := clampi(pressure, CampaignBattle.MIN_PRESSURE, director.max_pressure)
	gold += director.assault_bonus_gold + director.enemy_bonus_gold
	if CampaignEvents.hard(state):
		gold += db.rules.events.hard_enemy_gold
	if state.story_id == db.story.start:
		gold = gold * director.opening_percent / 100
	director.story_last_day_gold[db.story.stages[state.story_id]] = gold
	while state.phase != PHASE.VICTORY:
		_prepare(state)
		if not CampaignBattle.begin(state, false) or not _resolve(state):
			return false
		if CampaignBattle.raid_due(state):
			if not CampaignBattle.begin(state, true) or not _resolve(state):
				return false
		state.ransom()
		if not state.advance():
			fail("cannot advance " + state.story_id)
			return false
	return true


func _prepare(state: CampaignState) -> void:
	StoryBot.prepare(db, state)


func _resolve(state: CampaignState) -> bool:
	var world := StoryBot.fight(db, state)
	if world.get_winner() != 0:
		fail(
			(
				"%s day %d phase %d lost to AI after %d ticks"
				% [state.story_id, state.day, state.phase, world.tick]
			)
		)
		return false
	assert_empty(world.validate())
	return CampaignBattle.settle(state, world)


func test_next_mission_has_its_own_keep_and_preserves_the_veteran_roster() -> void:
	var profile := StoryProfile.new()
	var previous := profile.prepare(db, db.story.start)
	previous.earn("assault", 12000)
	for kind: String in ["market", "guild", "house", "castle", "quarry", "armory", "barracks"]:
		assert_eq(previous.build(db, kind), "", kind)
	while previous.roster.size() < previous.squad_cap():
		assert_eq(previous.hire(db, &"archer"), "")
	previous.roster[0]["name"] = "Ada"
	previous.roster[0]["xp"] = 36
	previous.roster[0][CampaignDeployment.WALL] = 3
	previous.roster[1][CampaignDeployment.SPOT] = [10.0, 50.0]
	previous.books["swords"] = ["damage", "health"]
	previous.vouchers["market"] = 45
	previous.quarry_crew = 2
	previous.kits = 2
	previous.hungry = true
	previous.phase = PHASE.VICTORY
	previous.day = previous.duration
	assert_true(profile.record_victory(db))
	var next := profile.prepare(db, profile.unlocked(db.story)[0])
	assert_eq(next.buildings, {"warehouse": true}, "only the fresh scenario buildings")
	for row: Dictionary in next.fort.get("buildings", []) as Array:
		assert_eq(row["kind"], CourtResidences.KIND, "only the new castle’s existing homes")
	assert_eq(next.roster.size(), previous.roster.size(), "no veteran squads are discarded")
	assert_eq(next.roster[0]["name"], "Ada")
	assert_eq(next.roster[0]["xp"], 36)
	assert_false(next.roster[0].has(CampaignDeployment.WALL), "wall posts are site-local")
	assert_false(next.roster[1].has(CampaignDeployment.SPOT), "field posts are site-local")
	assert_eq(next.books, previous.books)
	assert_true(next.vouchers.is_empty())
	assert_eq(next.quarry_crew + next.kits, 0, "local stock is not portable")
	assert_eq(
		next.reserve,
		next.settlement_rules.house_first_reserve if CourtResidences.count(next) > 0 else 0,
		"only local residents"
	)
	assert_true(next.roster.size() > next.squad_cap(), "over-cap veterans do not create barracks")
	assert_false(next.hire(db, &"archer").is_empty())
	assert_eq(next.mana, previous.mana, "the former guild cannot pay from a different fortress")
	assert_true(StoryCodec.decode(StoryCodec.encode(profile), db) != null)


func test_the_second_mission_starts_with_rations_but_needs_a_market_on_day_two() -> void:
	var profile := StoryProfile.new()
	var first := profile.prepare(db, db.story.start)
	first.phase = PHASE.VICTORY
	first.day = first.duration
	assert_true(profile.record_victory(db))
	var next := profile.prepare(db, profile.unlocked(db.story)[0])
	assert_eq(next.day, 1)
	assert_false(next.hungry, "the garrison has rations on arrival before the market is built")
	assert_false(next.buildings.has("market"), "the test does not bypass the new food rules")
	var loaded := StoryCodec.decode(StoryCodec.encode(profile), db)
	assert_true(loaded != null)
	assert_false(loaded.battle.hungry, "rations survive checkpoint reloads")
	assert_true(CampaignBattle.begin(next, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(next, db))
	assert_false(world.supplies.hungry, "the first battle does not reduce combat strength")
	next.phase = PHASE.NIGHT
	var night := StoryCodec.decode(StoryCodec.encode(profile), db)
	assert_true(night != null, "story checkpoints preserve completed assaults before a raid")
	assert_eq(night.battle.phase, PHASE.NIGHT)
	assert_eq(night.battle.build(db, "market"), "")
	assert_true(night.battle.advance())
	assert_false(night.battle.hungry, "a market built during preparations feeds day two")
	assert_true(next.advance())
	assert_eq(next.day, 2)
	assert_true(next.hungry, "without a market the next dawn still has normal hunger")


## A player: "mana crystals do not pile up from day to day". Crystals won in a battle stay
## through the night, the dawn, a saved checkpoint and the next scene of the story.
func test_crystals_pile_up_from_day_to_day_and_scene_to_scene() -> void:
	var state := CampaignState.start(db, 5, 0, 0)
	var start := state.mana
	state.phase = PHASE.NIGHT
	assert_true(Doctrine.victory(state, 1, false, 4) > 0)
	var won := state.mana
	assert_true(won > start)
	assert_true(state.advance())
	assert_eq(state.mana, won, "the dawn keeps them")
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_eq(loaded.mana, won, "the checkpoint keeps them")
	var profile := StoryProfile.new()
	var scene := profile.prepare(db, profile.unlocked(db.story)[0])
	scene.mana = won
	scene.phase = PHASE.VICTORY
	scene.day = scene.duration
	assert_true(profile.record_victory(db))
	var next := profile.prepare(db, profile.unlocked(db.story)[0])
	assert_true(next.mana >= won, "the next scene opens with them: %d" % next.mana)


## Bug: one-day scenes never reached a second morning, so "Hire like yesterday" stayed
## disabled for 39 of 42 scenes. A scene now remembers the hires of the previous one.
func test_a_scene_can_hire_like_the_previous_one() -> void:
	var profile := StoryProfile.new()
	var first := profile.unlocked(db.story)[0]
	var previous := profile.prepare(db, first)
	assert_true(previous.hires_yesterday.is_empty(), "nothing before the first scene")
	assert_eq(previous.hire(db, &"archer"), "")
	assert_eq(previous.hire(db, &"swordsman"), "")
	var next := CampaignState.start(db, 5, 0, 0)
	profile._carry(next, db)
	assert_eq(next.hires_yesterday, PackedStringArray(["archer", "swordsman"]))
	var squads := next.roster.size()
	assert_true(next.repeat_hires(db).begins_with("Hired"))
	assert_true(next.roster.size() > squads, "the hires are repeated")


## Playtest 24.12.2026: one planned tower without metal stopped everything behind it.
func test_fortify_as_before_skips_a_tower_it_cannot_afford_to_forge() -> void:
	var action := SiegeCommand.Action
	var profile := StoryProfile.new()
	var first := profile.prepare(db, profile.unlocked(db.story)[0])
	var gate := (first.fort["walls"] as Array).size() / 2
	while (first.fort["traps"] as Dictionary).has(str(gate)):
		gate += 1
	CampaignSupplyFixture.commission(db, first)
	CampaignSupplyFixture.stock(db, first)
	assert_eq(CampaignFort.change(first, db, action.BUILD_TOWER, gate + 1, &"mortar"), "")
	assert_eq(CampaignFort.change(first, db, action.BUILD_TRAP, gate, &"caltrops"), "")
	assert_true(CampaignBattle.begin(first, false))
	var next := CampaignState.start(db, 5, 0, 0)
	profile._carry(next, db)
	next.metal = 0
	var refusal := CampaignSmithy.tower_refusal(next, &"mortar")
	assert_false(refusal.is_empty())
	var price := db.siege.traps[&"caltrops"].cost
	assert_eq(
		CampaignFort.rebuild(next, db), "Partially fortified for %d gold. %s" % [price, refusal]
	)
	assert_eq(str((next.fort["traps"] as Dictionary)[str(gate)]), "caltrops")


## Every story scene opens with the keep's three stock towers and traps only. "Fortify as
## before" buys the last battle's towers, upgrades and traps again, as far as gold allows,
## and the plan is saved.
func test_fortify_as_before_rebuilds_the_last_battles_works() -> void:
	var action := SiegeCommand.Action
	var profile := StoryProfile.new()
	var first := profile.prepare(db, profile.unlocked(db.story)[0])
	var gate := (first.fort["walls"] as Array).size() / 2
	var traps: Dictionary = first.fort["traps"]
	while traps.has(str(gate)):
		gate += 1
	var stock := (first.fort["towers"] as Dictionary).size()
	assert_eq(CampaignFort.rebuild(first, db), "There is nothing to fortify as before.")
	CampaignSupplyFixture.commission(db, first)
	CampaignSupplyFixture.stock(db, first)
	assert_eq(CampaignFort.change(first, db, action.BUILD_TOWER, gate + 1, &"mortar"), "")
	assert_eq(CampaignFort.change(first, db, action.UPGRADE_RANGE, gate + 1, &""), "")
	assert_eq(CampaignFort.change(first, db, action.BUILD_TRAP, gate, &"caltrops"), "")
	assert_true(CampaignBattle.begin(first, false))
	var next := CampaignState.start(db, 5, 0, 0)
	profile._carry(next, db)
	assert_eq((next.fort["towers"] as Dictionary).size(), stock, "a new scene, a new keep")
	var loaded := CampaignCodec.decode(CampaignCodec.encode(next), db)
	assert_true(loaded != null and not loaded.fort_plan.is_empty(), "the plan is saved")
	CampaignSupplyFixture.commission(db, loaded)
	CampaignSupplyFixture.stock(db, loaded)
	var price := db.siege.towers[&"mortar"].cost + db.rules.economy.range_upgrade_cost
	price += db.siege.traps[&"caltrops"].cost
	assert_eq(CampaignFort.rebuild(loaded, db), "Fortified as before for %d gold." % price)
	var towers: Dictionary = loaded.fort["towers"]
	assert_eq(towers.size(), stock + 1)
	var mortar: Dictionary = {}
	for row: Dictionary in towers.values():
		if str(row["kind"]) == "mortar":
			mortar = row
	assert_eq(DataConvert.to_int(mortar.get("level")), 2)
	assert_eq(DataConvert.to_int(mortar.get("branch")), SiegeTower.Branch.RANGE)
	assert_eq(str((loaded.fort["traps"] as Dictionary)[str(gate)]), "caltrops")
	assert_eq(CampaignFort.rebuild(loaded, db), "The keep already stands as before.")
	assert_empty(loaded.audit())
	loaded.pay("hire", loaded.gold)
	towers.erase(str(DataConvert.to_int(mortar["site"])))
	assert_eq(CampaignFort.rebuild(loaded, db), "Not enough gold.")


## This test checks progression, not balance (tools/difficulty_survey.gd measures that; since
## 0.16.0 the bot is meant to lose some story scenes): the story challenge as it was before.
func _gentle_story() -> void:
	var director := db.rules.director
	director.challenge_budget_percent[0] = 100
	director.challenge_deadline_percent[0] = 140
	director.challenge_waves[0] = 2
	director.challenge_extra_ladders[0] = 0
	director.challenge_extra_squads[0] = 6
	db.rules.camp.vigor_damage_percent[0] = 0
	db.rules.camp.vigor_guard_percent[0] = 0
	db.rules.camp.escalation_damage[0] = 0
	db.rules.camp.escalation_guard[0] = 0
	db.rules.stratagems.mercenary_chance = 0.0
	db.rules.stratagems.necronomicon_chance = 0.0
	for id: String in db.story.nodes:  # one day a scene: the walk through the story stays short
		db.story.nodes[id]["days"] = 1
