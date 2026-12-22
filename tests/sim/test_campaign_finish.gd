extends TestCase


func test_raven_keep_opens_both_routes_when_the_last_assault_is_won() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var story := StoryFlow.new()
	story.bind(db)
	story.request("profile", "route_regression")
	var flow := CampaignFlow.new()
	story.process(flow)
	flow.state = CampaignState.start(db, 53, 0, 0)
	assert_false(story.can_return(flow.state), "the default scene is not a story mission")
	story.request("deploy", "raven_keep")
	assert_true(story.process(flow))
	var state := flow.state
	assert_true(story.can_return(state))
	flow.db = db
	state.day = state.duration
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	world.siege.winner = 0
	assert_true(flow.process(world, null))
	assert_eq(state.phase, CampaignState.Phase.VICTORY)
	story.sync(state, true)
	assert_true(story.open)
	assert_eq(story.profile.unlocked(db.story), PackedStringArray(["salt_road", "ridge_pass"]))
	var reopened := StoryFlow.new()
	reopened.bind(db)
	reopened.request("profile", "route_regression")
	reopened.process(flow)
	assert_eq(reopened.profile.unlocked(db.story), PackedStringArray(["salt_road", "ridge_pass"]))
	var old := BattleSave.new()
	old.profile_name = "route_regression"
	assert_false(reopened.can_resume(state, old), "a finished mission may not resume")
	reopened.request("deploy", "salt_road")
	assert_true(reopened.process(flow))
	assert_eq(flow.state.story_id, "salt_road")


func test_a_fallen_player_captain_loses_the_campaign_battle() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 84, 0, 0)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var captain: SimUnit
	for unit in world.units:
		if unit.team == 0 and unit.def.id == &"captain":
			captain = unit
			break
	assert_true(captain != null)
	Combat.apply_damage(world, captain, captain.hp * 100, captain.pos)
	world.siege.assault_end = 1  # losing the captain takes priority over holding to the deadline
	world.step()
	assert_eq(world.get_winner(), 1)
	assert_true(world.alive_count(0) > 0)
	assert_true(CampaignBattle.settle(state, world))
	assert_eq(state.phase, CampaignState.Phase.DEFEAT)
	assert_true(state.summary.begins_with("The General fell."))


func test_event_notice_shows_a_banner_and_opens_the_chronicle() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field())
	var journal := SiegeJournal.new()
	tree.root.add_child(journal)
	siege.message("The well is poisoned")
	siege.message("Breach: %s", ["east wall, middle"])
	journal.collect(siege)
	journal._process(0.1)
	assert_true(journal._banner.visible)
	assert_eq(journal._records.size(), 2)
	assert_true(journal._card.text.ends_with("middle"))
	journal._card.pressed.emit()
	assert_true(journal._details.visible)
	assert_true(journal._list.get_child_count() > 2)
	journal.collect(siege)
	assert_eq(journal._records.size(), 2)
	assert_true(journal.dismiss())
	journal.free()


func test_preparation_keeps_the_chronicle_above_the_morning_report() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field())
	var journal := SiegeJournal.new()
	tree.root.add_child(journal)
	for viewport_size: Vector2 in [Vector2(1280, 720), Vector2(860, 484)]:
		journal.reset()
		journal.size = viewport_size
		journal.set_preparing(false)
		siege.message("Assault repelled")
		journal.collect(siege)
		journal._process(0.1)
		assert_true(journal._banner.visible)
		journal.set_preparing(true)
		assert_false(journal._banner.visible)
		assert_true(journal._card.get_rect().end.y < 136.0)
		journal._card.pressed.emit()
		assert_true(journal._details.visible)
		assert_true(journal.dismiss())
	journal.free()


func test_clicking_the_barracks_opens_recruitment() -> void:
	var scene := load("res://scenes/sandbox/battle_sandbox.tscn") as PackedScene
	var sandbox := scene.instantiate() as Node2D
	tree.root.add_child(sandbox)
	var hud := sandbox.get("_hud") as BattleHud
	hud.menu.hide()
	(sandbox.get("_story") as StoryFlow).open = false
	var flow := sandbox.get("_campaign") as CampaignFlow
	assert_eq(flow.state.build(flow.db, "barracks"), "")
	sandbox.call("_open_scenario")
	hud.bar.show_page(&"keep")
	var world := sandbox.get("world") as SimWorld
	for work in world.siege.works.buildings:
		if work.kind != "barracks":
			continue
		var foot := BattleSpace.project(work.point)
		var point := sandbox.get_global_transform_with_canvas() * (foot - Vector2(0, 20))
		var input := sandbox.get("_battle_input") as RefCounted
		input.call("_handle_selection", point, true, false, false)
		input.call("_handle_selection", point, false, false, false)
	assert_eq(hud.bar.current, &"army")
	assert_eq(hud.campaign_panel._class, &"infantry")
	sandbox.free()


func test_housing_limit_income_and_building_markups() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 84, 0, 0)
	var next_barracks := state.building_price("barracks")
	assert_eq(state.build(db, "barracks"), "")
	assert_eq(state.building_price("barracks") - next_barracks, 63)
	assert_eq(state.squad_cap(), db.rules.economy.squad_cap + db.rules.economy.barracks_squads)
	assert_eq(state.building_limit("house"), 6)
	assert_eq(state.building_limit("tenement"), 0)
	assert_eq(db.rules.town.tax_low, 10)
	assert_eq(db.rules.town.tax_high, 15)
	assert_eq(db.rules.economy.tenement_daily, 250)
