extends TestCase
## Endless siege rounds: three waves, a truce to repair and hire with the war chest, and the
## attackers' growing purse.

const ACTION := EndlessCommand.Action

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_attackers_get_more_gold_the_longer_the_siege_lasts() -> void:
	var rules := db.rules.director
	var waves: Array[int] = [1, 12, 13, 30, 31, 50]
	var gold: Array[int] = [300, 300, 550, 550, 800, 800]
	for i in waves.size():
		assert_eq(rules.endless_bonus(waves[i]), gold[i], "wave %d" % waves[i])
	assert_eq(rules.endless_bonus(51), 1000)
	assert_eq(rules.endless_bonus(400), 1000)
	var world := _endless(11)
	var director := world.commander
	director._prepare_endless_wave(world)
	var base := mini(7200, 980 + director.difficulty * 250)
	var first := base + 300 + db.rules.director.enemy_bonus_gold
	assert_eq(director.budget - director.spent, first, "first wave: +300 and +3200 gold")


func test_three_waves_then_a_truce_to_repair_and_hire() -> void:
	var world := _endless(12)
	var camp := world.commander.camp
	assert_true(camp != null, "the endless siege has a war chest")
	assert_eq(camp.gold, db.rules.director.endless_start_gold + 400)
	var guard := 0
	while world.commander.waves < 3 and guard < SimWorld.TICK_RATE * 120:
		world.step()
		guard += 1
	assert_eq(world.commander.waves, 3)
	assert_eq(camp.stage, EndlessCamp.Stage.CLEARING, "the round ends after three waves")
	var hire := EndlessCommand.create(world.tick + 1, ACTION.HIRE, &"spearman")
	assert_false(hire.validate(world).is_empty(), "no hiring while the round is on")
	_clear_attackers(world)
	world.step()  # the fallen leave the field
	world.step()
	assert_eq(camp.stage, EndlessCamp.Stage.TRUCE, "a clear field opens the truce")
	assert_eq(camp.rounds, 1)
	var chest := camp.gold
	assert_true(chest >= db.rules.director.endless_round_gold, "the round pays the chest")
	for i in SimWorld.TICK_RATE * 5:
		world.step()
	assert_eq(world.commander.waves, 3, "no wave comes during the truce")
	var squads := _defenders(world)
	hire = EndlessCommand.create(world.tick + 1, ACTION.HIRE, &"spearman")
	assert_eq(hire.validate(world), "")
	assert_true(world.queue_command(hire))
	world.step()
	assert_eq(_defenders(world), squads + 1, "a squad joins the garrison")
	assert_eq(camp.gold, chest - db.get_unit(&"spearman").cost_gold)
	var siege := world.siege
	for section in siege.fortress.segments:
		section.hp = section.max_hp
	for tower: SiegeTower in siege.towers.values():
		tower.hp = tower.max_hp(siege.catalog)
	var gate := siege.fortress.segments[siege.fortress.gate_index]
	var panel := siege.fortress.segments[0]
	siege.damage_wall(world, gate, 300)
	siege.damage_wall(world, panel, 40)
	var damaged := gate.hp
	var paid := camp.gold
	assert_true(world.queue_command(EndlessCommand.create(world.tick + 1, ACTION.REPAIR)))
	world.step()
	assert_true(gate.hp > damaged, "the gate is mended")
	assert_eq(panel.hp, panel.max_hp, "the wall is mended")
	assert_eq(paid - camp.gold, 52 + 17, "one full-price gate and one discounted wall")
	var first := _first_defender(world)
	var ids := PackedInt32Array([first.id])
	assert_true(
		world.queue_command(EndlessCommand.create(world.tick + 1, ACTION.DISMISS, &"", ids))
	)
	world.step()
	assert_true(world.get_squad(first.id) == null, "a dismissed squad leaves the field")
	assert_true(world.queue_command(EndlessCommand.create(world.tick + 1, ACTION.NEXT_WAVE)))
	world.step()
	world.step()
	assert_eq(camp.stage, EndlessCamp.Stage.WAVES)
	assert_eq(world.commander.waves, 4, "the next round starts when the garrison is ready")
	assert_empty(world.validate())


func test_truce_orders_replay_exactly() -> void:
	var command := EndlessCommand.create(42, ACTION.DISMISS, &"", PackedInt32Array([3, 5]))
	var copy := SimCommand.from_dict(command.to_dict()) as EndlessCommand
	assert_true(copy != null)
	assert_eq(copy.tick, 42)
	assert_eq(copy.operation, ACTION.DISMISS)
	assert_eq(copy.squad_ids, PackedInt32Array([3, 5]))
	var hire := SimCommand.from_dict(EndlessCommand.create(7, ACTION.HIRE, &"archer").to_dict())
	assert_eq((hire as EndlessCommand).profile, &"archer")
	var field := BattleSetup.open_field(db, 1, {&"pikeman": 1}, {&"archer": 1})
	assert_false(hire.validate(field).is_empty(), "only the endless siege takes truce orders")


func test_kills_fill_the_war_chest_by_tier() -> void:
	var world := _endless(13)
	var camp := world.commander.camp
	var gold := camp.gold
	var squad := world.spawn_squad(&"halberdier", 1, Vector2(2000.0, 500.0), Vector2.LEFT)
	var victim := squad.members[0]
	Combat.apply_damage(world, victim, victim.hp + 10, victim.pos)
	var per_kill := roundi(db.rules.economy.loot_per_kill) + db.rules.economy.kill_bounty[3]
	assert_eq(camp.gold - gold, per_kill + 1, "loot, tier-4 bounty and flat coin")


func _endless(seed_value: int) -> SimWorld:
	return BattleSetup.from_replay(db, BattleSetup.endless_replay(seed_value, 0, 0))


func _clear_attackers(world: SimWorld) -> void:
	for unit in world.units:
		if unit.team == 1:
			unit.state = SimUnit.State.FLED
	for machine in world.siege.machines:
		machine.destroy()


func _defenders(world: SimWorld) -> int:
	var count := 0
	for squad in world.squads:
		count += int(squad.team == 0)
	return count


func _first_defender(world: SimWorld) -> SimSquad:
	for squad in world.squads:
		if squad.team == 0:
			return squad
	return null


func test_endless_field_works_are_not_free_and_failed_work_does_not_charge() -> void:
	var world := _endless(19)
	var camp := world.commander.camp
	var build := SiegeCommand.create(1, SiegeCommand.Action.BUILD_WALL, -1, [], &"along")
	build.point = Vector2(1540.0, 260.0)
	assert_false(build.validate(world).is_empty(), "cannot build during the assault")
	camp.stage = EndlessCamp.Stage.TRUCE
	var gold := camp.gold
	assert_eq(build.validate(world), "")
	build.apply(world)
	assert_eq(world.siege.works.walls.size(), 1)
	assert_eq(camp.gold, gold - db.rules.economy.field_wall_cost)
	build.apply(world)
	assert_eq(world.siege.works.walls.size(), 1)
	assert_eq(camp.gold, gold - db.rules.economy.field_wall_cost, "invalid repeat is free")


func test_powder_is_shared_between_endless_towers_and_refilled_at_night() -> void:
	var world := _endless(21)
	var camp := world.commander.camp
	var wall := world.siege.fortress
	var section := wall.segments[wall.gate_index]
	var tower := SiegeTower.new(
		section.index, db.siege.towers[&"arquebus"], roundi(section.center())
	)
	var enemy := world.spawn_squad(&"militia", 1, wall.face(section, 1, 90.0), Vector2.LEFT)
	assert_true(enemy != null)
	camp.powder = 0
	SiegeWarfare._tower(world, world.siege, tower)
	assert_eq(world.siege.shots.size(), 0)
	assert_eq(camp.powder, 0)
	var buy := EndlessCommand.create(1, ACTION.BUY_POWDER)
	assert_false(buy.validate(world).is_empty(), "no shopping during a wave")
	camp.stage = EndlessCamp.Stage.TRUCE
	assert_eq(buy.validate(world), "")
	var gold := camp.gold
	buy.apply(world)
	assert_eq(camp.gold, gold - camp.economy.powder_price)
	var stock := camp.powder
	SiegeWarfare._tower(world, world.siege, tower)
	assert_eq(world.siege.shots.size(), 1)
	assert_eq(camp.powder, stock - camp.economy.powder_per_shot)


func test_legacy_spoils_still_share_the_recorded_finite_budget() -> void:
	var replay := BattleSetup.endless_replay(23, 0, 0)
	replay.setup.erase(SideStats.TUNING_V2)
	var world := BattleSetup.from_replay(db, replay)
	var camp := world.commander.camp
	var gold := camp.gold
	for i in 2000:
		camp.record_kill(db.get_unit(&"halberdier"))
	assert_eq(camp.gold - gold, db.rules.director.endless_spoils_cap)
	assert_eq(camp.earn_spoils(9999), 0, "another lucky find cannot bypass the allowance")
	camp.stage = EndlessCamp.Stage.TRUCE
	camp.stage_end = world.tick
	assert_true(camp.update(world))
	assert_eq(camp.earn_spoils(1), 1, "new round, new allowance")


func test_night_begins_at_truce_and_only_authorized_automatic_repairs_charge() -> void:
	var world := _endless(25)
	var camp := world.commander.camp
	camp.stage = EndlessCamp.Stage.TRUCE
	camp.stage_end = world.tick + 100
	assert_eq(BattleAtmosphere.mood_for(world), BattleAtmosphere.Mood.NIGHT)
	var siege := world.siege
	for section in siege.fortress.segments:
		section.hp = section.max_hp
	for tower: SiegeTower in siege.towers.values():
		tower.hp = tower.max_hp(siege.catalog)
	var gate := siege.fortress.segments[siege.fortress.gate_index]
	gate.damage(100)
	var damaged := gate.hp
	var quote := CampaignFort.repair_price(db.rules.economy, gate)
	var gold := camp.gold
	world.tick = SimWorld.TICK_RATE
	camp.update(world)
	assert_eq(gate.hp, damaged, "paid automatic repair is initially off")
	siege.toggle_night_repair()
	world.tick += SimWorld.TICK_RATE
	camp.update(world)
	assert_true(gate.hp > damaged)
	assert_eq(gold - camp.gold, quote)
	assert_true(siege.night_repair_enabled(), "repair does not leave the mode")


func test_dismissing_the_same_squad_twice_before_cleanup_pays_only_once() -> void:
	var world := _endless(29)
	var camp := world.commander.camp
	camp.stage = EndlessCamp.Stage.TRUCE
	var squad := _first_defender(world)
	var dupe := EndlessCommand.create(
		1, ACTION.DISMISS, &"", PackedInt32Array([squad.id, squad.id])
	)
	assert_false(dupe.validate(world).is_empty(), "reject repeated ids in a selection")
	var order := EndlessCommand.create(1, ACTION.DISMISS, &"", PackedInt32Array([squad.id]))
	var gold := camp.gold
	var refund := EndlessCamp.refund(squad)
	order.apply(world)
	order.apply(world)
	assert_eq(camp.gold, gold + refund)
