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
	assert_eq(camp.gold, db.rules.director.endless_start_gold)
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
	var gate := world.siege.fortress.segments[world.siege.fortress.gate_index]
	world.siege.damage_wall(world, gate, 300)
	var damaged := gate.hp
	var paid := camp.gold
	assert_true(world.queue_command(EndlessCommand.create(world.tick + 1, ACTION.REPAIR)))
	world.step()
	assert_true(gate.hp > damaged, "the walls are mended")
	var cost := db.rules.economy.repair_cost
	assert_true(paid > camp.gold and (paid - camp.gold) % cost == 0, "paid per section mended")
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
	assert_eq(camp.gold - gold, per_kill, "loot plus the tier-4 bounty")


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
