extends TestCase
## Doctrines on the C++ owner. A player's third White Mill day fell back to the old simulation
## (F9 of 24.12.2026): "Royal levy" adds cavalry_damage_percent, which the owner's list did not
## know, and the Noble House perks (aura, cooldown, sweep) would have been refused next.
const LIST = preload("res://src/sim/siege/siege_session_doctrine.gd")
const Orders = preload("res://src/core/siege_live_orders.gd")
const WHITE := "res://tests/sim/fixtures/white_mill_d4_morning.json"
const TICKS: int = 240


## A new doctrine effect must be taught to the owner together with its data.
func test_every_battle_effect_is_known_to_the_owner() -> void:
	for effect in DoctrineCatalog.BATTLE_EFFECTS:
		assert_true(effect in LIST.LIST, "the owner does not admit doctrine effect %s" % effect)


func test_a_day_with_every_doctrine_learnt_is_admitted() -> void:
	var runner := _runner()
	if runner == null:
		return
	var effects := runner.world.supplies.doctrine
	for effect: String in ["cavalry_damage_percent", "hero_aura", "hero_cooldown", "hero_cleave"]:
		assert_true(Doctrine.amount(effects, effect) > 0, effect)
	runner.start(TICKS)
	runner.collect()
	assert_true(runner.live.stopped.is_empty(), runner.live.stopped)
	assert_eq(runner.world.cpp_ticks, TICKS)
	assert_empty(runner.world.validate())


## Several selected squads sent at one engine: the owner's packets name one squad each, and the
## whole order was refused.
func test_a_group_is_sent_at_an_engine() -> void:
	var runner := _runner()
	if runner == null:
		return
	var world := runner.world
	var target: SiegeMachine
	var able := PackedInt32Array()
	while world.tick < 2400 and able.size() < 2:
		runner.start(20)
		runner.collect()
		for machine in world.siege.machines:
			able = _able(runner, machine)
			target = machine
			if able.size() >= 2:
				break
	assert_true(able.size() >= 2, "two squads can reach one engine")
	if able.size() < 2:
		return
	var command := _attack(world, target, able)
	var packet := PackedInt64Array()
	assert_true(Orders.queue(world, runner.live.owner, command, packet), "the group order")
	assert_eq(packet[0], Orders.ORDER_LIST)
	assert_eq(packet[1], able.size())


static func _attack(world: SimWorld, machine: SiegeMachine, ids: PackedInt32Array) -> SiegeCommand:
	return SiegeCommand.create(world.tick + 1, SiegeCommand.Action.ATTACK_ENGINE, machine.id, ids)


static func _able(runner: SimRunner, machine: SiegeMachine) -> PackedInt32Array:
	var world := runner.world
	var out := PackedInt32Array()
	if not machine.active():
		return out
	for squad in world.squads:
		if squad.team != 0 or not squad.is_alive():
			continue
		var one := _attack(world, machine, [squad.id])
		var part := Orders.encode(world, runner.live.owner, one)
		if Orders._accepted(world, runner.live.owner, part):
			out.append(squad.id)
	return out


func _runner() -> SimRunner:
	if not NativeBridge.enabled or not NativeBridge.available():
		return null
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(WHITE), db, false, true)
	if state == null:
		fail("White Mill's fourth morning must load")
		return null
	for branch: String in db.doctrine.ranks:
		state.doctrine[branch] = db.doctrine.ranks[branch].size()
	if not CampaignBattle.begin(state, false):
		fail("the campaign begins the battle")
		return null
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, 1):
		fail("the owner admits it: %s [%s]" % [SimRoute.refusal(world, true), SiegeRefusal.text()])
		return null
	return runner
