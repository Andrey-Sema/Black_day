class_name RecordAudit
extends RefCounted
## Checks a claimed record by replaying the run that set it. The simulation is deterministic
## (seed + setup + commands), so a replay reaches exactly the waves the real run reached on the
## same build: a record whose replay falls short was forged.


## Waves the endless siege in [param replay] reaches within [param max_ticks].
static func endless_waves(db: GameDB, replay: Replay, max_ticks: int) -> int:
	if not DataConvert.to_bool(replay.setup.get("endless")):
		return 0
	var world := BattleSetup.from_replay(db, replay)
	if world.commander == null:
		return 0
	for command in replay.commands:
		world.queue_command(command)
	while world.get_winner() == SimWorld.NO_WINNER and world.tick < max_ticks:
		world.step()
	return world.commander.waves


## True when [param replay] reaches at least [param claimed] waves.
static func verify_endless(db: GameDB, replay: Replay, claimed: int, max_ticks: int) -> bool:
	return claimed > 0 and endless_waves(db, replay, max_ticks) >= claimed
