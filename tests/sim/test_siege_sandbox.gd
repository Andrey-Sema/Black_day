extends TestCase
## Exercise the actual sandbox as both an unattended assault and a successful defense.

const ACTION := SiegeCommand.Action
const PHASE := SiegeBattle.Phase

var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func test_standard_assault_deploys_ladders_climbs_batters_and_digs() -> void:
	# The engines' work is watched at their full pace: slowed (0.20.0) the ladder, set out
	# 130 px from the wall, is still in reach when the garrison's first volley lands.
	_db.rules.combat.enemy_speed_percent = 100
	var world := _sandbox()
	var siege := world.siege
	# This test watches the attack: without the watchtower spotting for the cannon (0.14.0)
	# the miner lives long enough to dig. Since 0.15.0 the cannon is the anti-engine tower
	# (engine bonus, leads rolling engines) and breaks the miner and ladders on its own, so it
	# stands down too.
	for site: int in siege.towers.keys():
		if siege.towers[site].profile.mode in [&"watch", &"ball"]:
			siege.towers.erase(site)
	# The garrison's own answer to engines (GarrisonWatch) is held back: this test follows the
	# engines through their whole work, which pushing and countermining would cut short.
	for squad in world.squads:
		if squad.team == 0:
			squad.engine_ready = 1 << 30
	var climbing := false
	var climbed := false
	var mining := false
	var breached := false
	for unused in 4700:  # assault_seconds (203 s) plus night repairs
		world.step()
		climbing = climbing or siege.get_machine(1).state == SiegeMachine.State.ACCESS
		mining = mining or siege.get_machine(9).state == SiegeMachine.State.WORK
		breached = breached or siege.fortress.segments[siege.fortress.gate_index].hp == 0
		for squad in world.squads:
			climbed = climbed or (squad.team == 1 and squad.wall_section >= 0)
		if world.tick % 300 == 0:
			assert_empty(world.validate())
		if siege.phase == PHASE.FINISHED:
			break
	assert_true(climbing, "ladder deployed")
	assert_true(climbed, "attackers reached the wall walk")
	assert_true(mining, "miner showed dust during work")
	assert_true(siege.get_machine(3).shots > 0, "ram hit the gate")
	assert_true(breached, "gate became a breach during the assault")
	assert_eq(siege.phase, PHASE.FINISHED)
	assert_true(world.get_winner() in [0, 1])
	assert_empty(world.validate())


func test_defense_orders_repel_the_siege_and_complete_night_repairs() -> void:
	var world := _sandbox()
	var siege := world.siege
	var sappers := PackedInt32Array()
	for squad in world.squads:
		if squad.team == 0 and squad.def.has_tag(&"sapper"):
			sappers.append(squad.id)
	var defenses: Array[SiegeCommand] = [
		SiegeCommand.create(1, ACTION.BUILD_TOWER, 1, [], &"ballista"),
		SiegeCommand.create(1, ACTION.BUILD_TOWER, 3, [], &"cannon"),
		SiegeCommand.create(1, ACTION.BUILD_TRAP, siege.fortress.gate_index, [], &"mine"),
		SiegeCommand.create(1, ACTION.COUNTERMINE, 9, [sappers[0]]),
		SiegeCommand.create(160, ACTION.REPAIR, siege.fortress.gate_index, [sappers[1]]),
		SiegeCommand.create(160, ACTION.REPAIR, 0, [sappers[2]]),
	]
	for command in defenses:
		assert_true(world.queue_command(command), str(command.operation))
	for section: int in [0, 1, 2, 3]:
		for level in 2:
			assert_true(world.queue_command(SiegeCommand.create(2, ACTION.UPGRADE_POWER, section)))
	_run_to_end(world)
	assert_eq(siege.phase, PHASE.FINISHED)
	assert_eq(world.get_winner(), 0)
	assert_true(world.alive_count(0) > 0)
	assert_eq(siege.get_machine(9).state, SiegeMachine.State.DESTROYED)
	assert_true("Night repairs complete" in siege.warning_log)
	assert_empty(world.validate())


func test_siege_commands_round_trip_and_match_threaded_simulation() -> void:
	var replay := BattleSetup.sandbox_replay(7, true)
	var threaded := BattleSetup.from_replay(_db, replay)
	var runner := SimRunner.new(threaded)
	var guard := threaded.squads[0]
	var commands: Array[SiegeCommand] = [
		SiegeCommand.create(1, ACTION.OPEN_GATE),
		SiegeCommand.create(2, ACTION.LOWER_GRATE),
		SiegeCommand.create(5, ACTION.RAISE_GRATE),
		SiegeCommand.create(10, ACTION.CLOSE_GATE),
		SiegeCommand.create(1, ACTION.MOUNT, 1, [guard.id]),
		SiegeCommand.create(25, ACTION.PUSH, 1, [guard.id]),
		SiegeCommand.create(1, ACTION.BUILD_TOWER, 1, [], &"mortar"),
		SiegeCommand.create(10, ACTION.UPGRADE_RANGE, 1),
		SiegeCommand.create(8, ACTION.BUILD_TRAP, 2, [], &"caltrops"),
	]
	for command in commands:
		assert_true(runner.queue_command(command))
		replay.record(command)
	assert_false(
		SiegeCommand.create(1, ACTION.MOUNT, 999, [guard.id]).validate(threaded).is_empty()
	)
	assert_false(
		SiegeCommand.create(1, ACTION.BUILD_TOWER, 1, [], &"unknown").validate(threaded).is_empty()
	)
	assert_false(
		SiegeCommand.create(1, ACTION.ATTACK_ENGINE, 0, [guard.id]).validate(threaded).is_empty()
	)
	for frame in 80:
		runner.start(4)
		runner.collect()
	var decoded := Replay.from_json(replay.to_json())
	var plain := BattleSetup.from_replay(_db, decoded)
	for index in decoded.commands.size():
		assert_eq(decoded.commands[index].to_dict(), commands[index].to_dict())
		assert_true(plain.queue_command(decoded.commands[index]))
	for tick in threaded.tick:
		plain.step()
	assert_eq(plain.checksum(), threaded.checksum())
	assert_eq(
		plain.siege.fortress.segments[plain.siege.fortress.gate_index].gate_state(),
		SiegeSegment.GateState.SHUT
	)
	assert_empty(threaded.validate())


func _sandbox() -> SimWorld:
	return BattleSetup.from_replay(_db, BattleSetup.sandbox_replay(7, true))


func _run_to_end(world: SimWorld) -> void:
	for tick in 4700:  # assault_seconds (203 s) plus night repairs
		world.step()
		if world.tick % 300 == 0:
			assert_empty(world.validate())
		if world.siege.phase == PHASE.FINISHED:
			return
