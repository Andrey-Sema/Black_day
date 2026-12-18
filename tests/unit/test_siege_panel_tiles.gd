extends TestCase

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_combat_fortification_tiles_refresh_on_phase_and_shop_changes() -> void:
	var panel := SiegePanel.new()
	tree.root.add_child(panel)
	var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(17, 1, 0, false))
	var empty: Array[SimSquad] = []
	panel.bind_scenario(world.siege)
	var tile := panel._tower_buttons[&"catapult"]
	world.siege.phase = SiegeBattle.Phase.ASSAULT
	panel.update_scenario(world, empty)
	assert_false(tile.disabled)
	var assault_tip := tile.tooltip_text
	world.siege.phase = SiegeBattle.Phase.NIGHT
	panel.update_scenario(world, empty)
	assert_true(tile.disabled)
	assert_true(tile.tooltip_text != assault_tip)
	world.siege.phase = SiegeBattle.Phase.ASSAULT
	panel.update_scenario(world, empty)
	assert_false(tile.disabled)
	assert_eq(tile.tooltip_text, assault_tip)
	var state := CampaignState.start(db, 72, 0, 0)
	var morning := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	panel.bind_scenario(morning.siege)
	panel.update_scenario(morning, empty, true, 450)
	assert_true(panel._tower_buttons[&"catapult"].disabled)
	panel.update_scenario(morning, empty, true, 480)
	assert_false(panel._tower_buttons[&"catapult"].disabled)
	panel.bind_scenario(world.siege)
	panel.update_scenario(world, empty)
	assert_eq(panel._tower_buttons[&"catapult"].tooltip_text, assault_tip)
	panel.free()
