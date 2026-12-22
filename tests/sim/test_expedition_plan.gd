extends TestCase

const PHASE := CampaignState.Phase

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_prepared_camp_pays_once_and_survives_reload_and_battle_start() -> void:
	var state := _state()
	var preview := _world(state)
	var at := _free_site(preview, &"barracks")
	assert_true(at.is_finite())
	var price: int = preview.assault_player.field_camp.offers[&"barracks"]
	var before := state.gold
	assert_eq(ExpeditionPlan.buy(state, preview, &"barracks", at), "")
	assert_eq(state.gold, before - price)
	assert_true(not ExpeditionPlan.buy(state, preview, &"barracks", at).is_empty())
	assert_true(not ExpeditionPlan.buy(state, preview, &"infirmary", at).is_empty())
	assert_eq(state.gold, before - price, "duplicate and occupied orders never charge")
	assert_empty(state.audit())

	var saved := CampaignCodec.encode(state)
	var restored := CampaignCodec.decode(saved, db)
	if restored == null:
		fail("expedition checkpoint did not load")
		return
	assert_eq(restored.expedition_works, state.expedition_works)
	var ready := _world(restored)
	assert_eq(ready.assault_player.field_camp.at(&"barracks"), at)
	assert_eq(ready.assault_player.field_camp.spent, 0)
	var barracks := ready.assault_player.field_camp.entries[&"barracks"]
	assert_eq(SiegeView.machine_label(null, barracks), StoryFieldCamp.title(&"barracks"))
	var foe := ready.siege.add_machine(&"camp_works", 0, Vector2(2500, 200))
	assert_eq(SiegeView.machine_label(null, foe), SiegeView.tr_enemy(foe.profile.title))
	var flow := CampaignFlow.new()
	flow.state = restored
	flow.db = db
	flow.receive("advance", "")
	assert_true(flow.process(ready, null))
	assert_eq(restored.phase, PHASE.ASSAULT)
	var battle := _world(restored)
	var camp := battle.assault_player.field_camp
	assert_eq(camp.at(&"barracks"), at)
	assert_eq(camp.spent, 0)
	assert_eq(battle.assault_player.gold_left(), before - price)
	assert_false(battle.queue_command(AssaultPlayerCommand.build_camp(1, &"barracks", at)))

	battle.siege.keep.damage(battle, battle.siege.keep.hp)
	battle.step()
	assert_true(CampaignBattle.settle(restored, battle))
	assert_eq(
		restored.gold,
		before - price + 875,
		"settlement adds only the rating; the plan is not charged twice"
	)
	assert_empty(restored.audit())


func test_preparation_undo_refunds_once_and_cannot_be_called_in_combat() -> void:
	var state := _state()
	var world := _world(state)
	var at := _free_site(world, &"workshop")
	var balance := state.gold
	assert_eq(ExpeditionPlan.buy(state, world, &"workshop", at), "")
	assert_true(state.gold < balance)
	assert_eq(ExpeditionPlan.refund(state, _world(state), &"workshop"), "")
	assert_eq(state.gold, balance)
	assert_true(state.expedition_works.is_empty())
	assert_true(not ExpeditionPlan.refund(state, _world(state), &"workshop").is_empty())
	assert_eq(state.gold, balance)
	assert_eq(ExpeditionPlan.buy(state, world, &"workshop", at), "")
	assert_true(CampaignBattle.begin(state, false))
	assert_true(not ExpeditionPlan.refund(state, _world(state), &"workshop").is_empty())
	assert_true(state.expedition_works.has(&"workshop"))
	assert_empty(state.audit())


func test_defense_malformed_data_and_end_of_the_day_do_not_import_camp_works() -> void:
	var state := _state()
	var world := _world(state)
	var wall := world.siege.fortress
	var at := _free_site(world, &"workshop")
	assert_true(ExpeditionPlan.read({"not_a_building": [at.x, at.y]}, wall) == null)
	assert_true(ExpeditionPlan.read({"workshop": [0, 0]}, wall) == null)
	assert_true(
		ExpeditionPlan.read({"workshop": [at.x, at.y], "warehouse": [at.x, at.y]}, wall) == null
	)
	assert_eq(ExpeditionPlan.buy(state, world, &"workshop", at), "")
	state.duration = 3
	state.phase = PHASE.NIGHT
	assert_true(state.advance())
	assert_true(state.expedition_works.is_empty())
	assert_true(_world(state).assault_player.field_camp.entries.is_empty())
	var defense := CampaignState.start(db, 7, 0, 0)
	assert_true(not ExpeditionPlan.buy(defense, world, &"workshop", at).is_empty())


func _state() -> CampaignState:
	var profile := StoryProfile.new()
	profile.completed.append(db.story.start)
	return profile.prepare(db, "ridge_pass")


func _world(state: CampaignState) -> SimWorld:
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


static func _free_site(world: SimWorld, kind: StringName) -> Vector2:
	var camp := world.assault_player.field_camp
	var area := StoryFieldCamp.zone(world).grow(-75.0)
	for x in floori(area.size.x / 90.0):
		for y in floori(area.size.y / 90.0):
			var candidate := area.position + Vector2(x, y) * 90.0
			if camp.blocker(world, kind, candidate).is_empty():
				return candidate
	return Vector2.INF
