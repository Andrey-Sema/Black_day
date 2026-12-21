extends TestCase
## New play stops offering frost, but a legacy fort, roster and replay are not rewritten.

const FROST := &"frost"
const FROST_MAGE := &"frost_mage"
const FIRE_MAGE := &"fire_mage"
const ACTION = SiegeCommand.Action
const Live = preload("res://src/core/siege_live.gd")
const Play = preload("res://tools/act1_play.gd")
const VeteranCase = preload("res://tests/sim/test_session_defense_pale.gd")

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_fresh_campaign_and_battle_no_longer_sell_frost() -> void:
	var state := CampaignState.start(db, 7, 1, 0)
	state.earn("assault", 8000)
	CampaignSupplyFixture.stock(db, state, 3)
	var gold := state.gold
	assert_false(state.hire(db, FROST_MAGE).is_empty())
	assert_eq(state.gold, gold)
	assert_true(db.get_unit(FIRE_MAGE).is_player_offer())
	for action: SiegeCommand.Action in [ACTION.BUILD_TOWER, ACTION.BUILD_WALL_TOWER]:
		assert_false(CampaignFort.change(state, db, action, 2, FROST).is_empty())
	assert_false(
		(
			CampaignFort
			. change(state, db, ACTION.BUILD_TOWER, -1, FROST, -1, Vector2(1700, 300))
			. is_empty()
		)
	)
	assert_eq(state.gold, gold)
	var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(17, 1, 0))
	var order := SiegeCommand.create(0, ACTION.BUILD_TOWER, 2, [], FROST)
	assert_false(order.validate(world).is_empty())
	var panel := SiegePanel.new()
	tree.root.add_child(panel)
	panel.bind_scenario(world.siege)
	assert_false(panel._tower_buttons.has(FROST))
	assert_true(panel._tower_buttons.has(&"flame"))
	panel.free()


func test_signed_checkpoint_restores_owned_frost_but_cannot_add_more() -> void:
	var archive := db.for_legacy_frost()
	var state := CampaignState.start(archive, 7, 1, 0)
	state.earn("assault", 8000)
	CampaignSupplyFixture.stock(db, state, 3)
	assert_eq(state.hire(archive, FROST_MAGE), "")
	assert_eq(CampaignFort.change(state, archive, ACTION.BUILD_WALL_TOWER, 2, FROST), "")
	var decoded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(decoded != null)
	if decoded == null:
		return
	var battle := BattleSetup.from_replay(db, CampaignBattle.scenario(decoded, db))
	assert_true(battle.squads.any(func(s: SimSquad) -> bool: return s.def.id == FROST_MAGE))
	assert_eq(battle.siege.fortress.segment(2).tower_profile, FROST)
	assert_true(battle.validate().is_empty())
	assert_false(decoded.hire(db, FROST_MAGE).is_empty())
	assert_false(db.siege.can_build_tower(FROST))


func test_current_and_old_replays_use_their_original_mage_tent_offer() -> void:
	var current := BattleSetup.commander_replay(7, 1, 0)
	var old := BattleSetup.commander_replay(7, 1, 0)
	old.setup.erase(BattleSetup.FROST_RETIRED)
	var current_world := BattleSetup.from_replay(db, Replay.from_json(current.to_json()))
	var old_world := BattleSetup.from_replay(db, Replay.from_json(old.to_json()))
	assert_false(current_world.db.legacy_frost)
	assert_true(old_world.db.legacy_frost)
	_assert_tent_muster(current_world, FIRE_MAGE, FROST_MAGE)
	_assert_tent_muster(old_world, FROST_MAGE, FIRE_MAGE)
	assert_true(old_world.db.get_unit(FROST_MAGE).is_player_offer())
	assert_true(old_world.db.siege.can_build_tower(FROST))
	assert_false(db.get_unit(FROST_MAGE).is_player_offer())
	assert_false(db.siege.can_build_tower(FROST))


func _assert_tent_muster(world: SimWorld, wanted: StringName, absent: StringName) -> void:
	var camp := EnemyCamp.read({"tents": [{"branch": "mages", "level": 1, "spent": 150}]})
	CampWorks.pitch(world, camp, db.rules.camp)
	CampWorks.muster(world, camp, world.commander)
	assert_true(
		world.squads.any(func(s: SimSquad) -> bool: return s.team == 1 and s.def.id == wanted)
	)
	assert_false(world.squads.any(func(s: SimSquad) -> bool: return s.def.id == absent))


func test_expedition_marsh_defense_builds_flame_instead_of_frost() -> void:
	var profile := Play.new(db)._story_from_predecessor("ridge_pass")
	var state := profile.prepare(db, "ridge_pass")
	assert_true(state != null and CampaignBattle.begin(state, false))
	if state == null or state.phase != CampaignState.Phase.ASSAULT:
		return
	var replay := CampaignBattle.scenario(state, db)
	var campaign: Dictionary = replay.setup["campaign"]
	campaign["fortress_director_v1"] = int(ExpeditionDirector.Plan.MARSH)
	var world := BattleSetup.from_replay(db, replay)
	assert_true(_has_tower(world, &"flame"))
	assert_false(_has_tower(world, FROST))
	replay.setup.erase(BattleSetup.FROST_RETIRED)
	var old := BattleSetup.from_replay(db, replay)
	assert_true(_has_tower(old, FROST))


func _has_tower(world: SimWorld, kind: StringName) -> bool:
	for tower: SiegeTower in world.siege.towers.values():
		if tower.profile.id == kind:
			return true
	return false


func test_native_ash_citadel_musters_fire_mages_without_frost() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var profile := StoryProfile.new()
	profile.completed = PackedStringArray(VeteranCase.predecessors("ash_citadel"))
	var state := profile.prepare(db, "ash_citadel")
	assert_true(state != null and CampaignBattle.begin(state, false))
	if state == null or state.phase != CampaignState.Phase.ASSAULT:
		return
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var app := Live.new()
	var opened := app.open(world, state, 41171, true)
	assert_true(opened, "the real veteran scene is still admitted")
	if not opened:
		return
	var events: Array[SimEvent] = []
	assert_true(app.advance(world) and app.present(world, events))
	assert_true(
		world.squads.any(func(s: SimSquad) -> bool: return s.team == 1 and s.def.id == FIRE_MAGE)
	)
	assert_false(world.squads.any(func(s: SimSquad) -> bool: return s.def.id == FROST_MAGE))
	assert_true(world.validate().is_empty())
