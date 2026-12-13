extends TestCase

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_camp_placement_is_replayable_and_spends_once() -> void:
	var replay := _replay()
	var world := BattleSetup.from_replay(db, replay)
	var other := BattleSetup.from_replay(db, replay)
	var camp := world.assault_player.field_camp
	var at := _site(world, &"barracks")
	assert_true(at.is_finite())
	var build := AssaultPlayerCommand.build_camp(1, &"barracks", at)
	var data := build.to_dict()
	assert_true(world.queue_command(build))
	assert_true(world.queue_command(SimCommand.from_dict(data)))
	assert_true(other.queue_command(SimCommand.from_dict(data)))
	assert_true(other.queue_command(SimCommand.from_dict(data)))
	assert_false(
		world.queue_command(AssaultPlayerCommand.build_camp(1, &"warehouse", Vector2.ZERO))
	)
	world.step()
	other.step()
	assert_eq(world.checksum(), other.checksum())
	assert_eq(camp.entries.size(), 1)
	assert_eq(world.assault_player.spent, camp.offers[&"barracks"])
	assert_eq(camp.at(&"barracks"), at)
	assert_true(camp.covers(at, 0.0))
	assert_false(world.queue_command(AssaultPlayerCommand.build_camp(2, &"warehouse", at)))
	assert_false(
		world.queue_command(
			AssaultPlayerCommand.order_engine(
				2, camp.entries[&"barracks"].id, world.siege.fortress.gate_index
			)
		)
	)
	assert_empty(world.validate())


func test_depot_delivers_finite_powder_and_does_not_refill_defenders() -> void:
	var world := BattleSetup.from_replay(db, _replay())
	var site := _site(world, &"warehouse")
	assert_true(world.queue_command(AssaultPlayerCommand.build_camp(1, &"warehouse", site)))
	world.step()
	var camp := world.assault_player.field_camp
	var limit := db.rules.economy.powder_shipment
	assert_eq(camp.powder_left, limit)
	world.supplies.powder = 0
	var foe := world.assault_player.defender_powder
	for i in 20:
		world.tick = i * db.rules.camp.infirmary_ticks
		camp.update(world)
	assert_eq(camp.powder_left, 0)
	assert_eq(world.supplies.powder, limit)
	assert_eq(world.assault_player.defender_powder, foe)


func test_infirmary_and_workshop_only_affect_friendly_local_available_targets() -> void:
	var world := BattleSetup.from_replay(db, _replay())
	var clinic := _site(world, &"infirmary")
	assert_true(world.queue_command(AssaultPlayerCommand.build_camp(1, &"infirmary", clinic)))
	world.step()
	var shop := _site(world, &"workshop")
	assert_true(world.queue_command(AssaultPlayerCommand.build_camp(2, &"workshop", shop)))
	world.step()
	var friendly := world.spawn_squad(&"archer", 1, clinic + Vector2(0, 90), Vector2.LEFT, 1)
	var enemy := world.spawn_squad(&"archer", 0, clinic + Vector2(0, -90), Vector2.RIGHT, 1)
	friendly.members[0].hp -= 10
	enemy.members[0].hp -= 10
	var ram := world.siege.machines[0]
	var other := world.siege.machines[1]
	ram.pos = shop + Vector2(0, -100)
	other.pos = shop + Vector2(0, 100)
	ram.hp -= 25
	other.hp -= 25
	other.player_ordered = true
	var camp := world.assault_player.field_camp
	world.tick = db.rules.camp.infirmary_ticks
	camp.update(world)
	assert_eq(friendly.members[0].max_hp - friendly.members[0].hp, 10 - db.rules.camp.field_heal)
	assert_eq(enemy.members[0].max_hp - enemy.members[0].hp, 10)
	assert_eq(ram.max_hp - ram.hp, 25 - db.rules.camp.field_engine_repair)
	assert_eq(other.max_hp - other.hp, 25)
	camp.entries[&"infirmary"].destroy()
	camp.entries[&"workshop"].destroy()
	camp.update(world)
	assert_eq(friendly.members[0].max_hp - friendly.members[0].hp, 10 - db.rules.camp.field_heal)
	assert_eq(ram.max_hp - ram.hp, 25 - db.rules.camp.field_engine_repair)


func test_camp_building_cost_stays_out_of_the_keep_and_survives_settlement_audit() -> void:
	var state := _profile().battle
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var camp := world.assault_player.field_camp
	var site := _site(world, &"barracks")
	var before := state.gold
	assert_true(world.queue_command(AssaultPlayerCommand.build_camp(1, &"barracks", site)))
	world.step()
	world.siege.keep.damage(world, world.siege.keep.hp)
	world.step()
	assert_true(CampaignBattle.settle(state, world))
	assert_eq(state.gold, before - camp.offers[&"barracks"] + 350)
	assert_false(state.buildings.has("barracks"))
	assert_empty(state.audit())


func test_guard_responds_only_to_a_grounded_intruder_inside_and_not_in_legacy_replays() -> void:
	var replay := _replay()
	var world := BattleSetup.from_replay(db, replay)
	var defense := world.assault_player.garrison_response
	world.tick = db.rules.camp.infirmary_ticks
	defense.update(world)
	assert_eq(_moving(world), 0)
	var intruder := world.siege.keep.point + Vector2(175, 0)
	world.spawn_squad(&"swordsman", 1, intruder, Vector2.LEFT)
	defense.update(world)
	assert_true(_moving(world) > 0)
	assert_true(_moving(world) <= db.rules.camp.field_defense_squads)

	replay.setup.erase("expedition_field_v1")
	var old := BattleSetup.from_replay(db, replay)
	assert_true(old.assault_player.garrison_response == null)
	assert_true(old.assault_player.field_camp.offers.is_empty())


func _moving(world: SimWorld) -> int:
	var count := 0
	for squad in world.allied_squads(0):
		if squad.order == SimSquad.Order.ATTACK_MOVE:
			count += 1
	return count


func _site(world: SimWorld, kind: StringName) -> Vector2:
	var area := StoryFieldCamp.zone(world).grow(-60.0)
	var camp := world.assault_player.field_camp
	for x in floori(area.size.x / 90.0):
		for y in floori(area.size.y / 90.0):
			var at := area.position + Vector2(x, y) * 90.0
			if camp.blocker(world, kind, at).is_empty():
				return at
	return Vector2.INF


func _replay() -> Replay:
	return CampaignBattle.scenario(_profile().battle, db)


func _profile() -> StoryProfile:
	var profile := StoryProfile.new()
	profile.completed.append(db.story.start)
	var state := profile.prepare(db, "ridge_pass")
	CampaignBattle.begin(state, false)
	return profile
