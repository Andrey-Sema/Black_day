class_name BattleWitness
extends RefCounted
## Re-plays a finished battle in the background and checks that it ends the way the player's
## game says. The simulation is deterministic (setup, seed and orders: the replay), so the
## same orders reach the same tick with the same world checksum on the same build. A memory
## editor that gave a squad more soldiers, a wall more stone or the treasury more gold in the
## middle of the fight leaves a world the orders cannot reach: the witness disagrees, the
## battle earns no achievements or records and its campaign turns unverified.
## Runs on a worker thread at low priority; battles longer than [constant MAX_TICKS] are not
## checked (their result stands, the log says so), so phones do not burn minutes of battery.

enum Verdict { PENDING, HONEST, FORGED, UNCHECKED }

const Proof = preload("res://src/core/siege_proof.gd")

## Twenty minutes of battle: a phone re-plays this in a few minutes in the background.
const MAX_TICKS: int = SimWorld.TICK_RATE * 60 * 20

var verdict: Verdict = Verdict.PENDING
## The re-played world at the claimed tick (HONEST: the world the player's battle ended in).
var world: SimWorld
## The battle as recorded (setup and orders), handed on to achievements and records.
var replay: Replay
var tick: int = 0
var checksum: String = ""
var winner: int = SimWorld.NO_WINNER
## Whether the battle belonged to the campaign (its state turns unverified when FORGED).
var campaign: bool = false
## Set by the owner of the battle: what to award once the witness agrees.
var trusted: bool = true
var _task: int = -1
var _stop: bool = false
## The orders the battle's world accepted, in the order it accepted them.
var _orders: Array[SimCommand] = []


## Witness for [param played], a world built from [param source] that has just ended.
func _init(db: GameDB, source: Replay, played: SimWorld) -> void:
	# A deep copy: the orders of the running game are not shared with the worker thread.
	replay = Replay.from_dict(source.to_dict())
	tick = played.tick
	checksum = Proof.claim(played)
	winner = played.get_winner()
	if replay == null or tick > MAX_TICKS:
		verdict = Verdict.UNCHECKED
		return
	world = BattleSetup.from_replay(db, replay)
	_orders = taken_orders(replay)


## Starts the re-play: on a worker thread when [param background], else at once.
func start(background: bool = true) -> void:
	if verdict != Verdict.PENDING:
		return
	if background:
		_task = WorkerThreadPool.add_task(_run, false, "battle witness")
	else:
		_run()


## True once the verdict is in (and the worker is done with the world).
func done() -> bool:
	if _task != -1 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	return _task == -1 and verdict != Verdict.PENDING


## Stops the re-play and waits for the worker (the game is closing the battle scene).
func cancel() -> void:
	_stop = true
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	if verdict == Verdict.PENDING:
		verdict = Verdict.UNCHECKED


## The orders of [param source] its world took, in the order it took them. An order is
## checked when it is queued (a target alive, a truce on): a re-play queues each one at the
## tick the battle took it ([method feed]), so the same orders pass the same checks.
static func taken_orders(source: Replay) -> Array[SimCommand]:
	var orders: Array[SimCommand] = []
	for command in source.commands:
		if command.queued_at >= 0:
			orders.append(command)
	orders.sort_custom(
		func(a: SimCommand, b: SimCommand) -> bool: return a.queued_order < b.queued_order
	)
	return orders


## Queues the orders from [param next] on that the battle took by [param target]'s tick;
## returns the index of the first order still to come.
static func feed(target: SimWorld, orders: Array[SimCommand], next: int) -> int:
	while next < orders.size() and orders[next].queued_at <= target.tick:
		target.queue_command(orders[next])
		next += 1
	return next


## Worker thread: touches only its own world.
func _run() -> void:
	var next := 0
	while true:
		next = feed(world, _orders, next)
		if world.tick >= tick or _stop:
			break
		world.step()
		world.drain_diagnostics()
	if _stop:
		return
	var same := Proof.matches(world, checksum) and world.get_winner() == winner
	verdict = Verdict.HONEST if same else Verdict.FORGED
