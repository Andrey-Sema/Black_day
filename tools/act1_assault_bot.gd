extends RefCounted
## A scripted player for story assaults on the C++ owner (tools/act1_cpp.gd). It orders only
## through SimRunner.queue_command, with the commands the battle interface builds (the
## BattleSession support orders, BattleOrders.click with attack-move armed): it hires with
## the field purse, sends every engine at the wall, then attack-moves the army to the keep.
## The world it reads is the owner's projection; the owner accepts or refuses every order.
## Accepted orders are recorded in the battle's replay, as the scene records them for a save.

## Field purse kept back from hiring (gold), so the campaign keeps a treasury.
const RESERVE_GOLD: int = 600
## Squad kinds hired in turn, once each: line infantry, shooters, a shield and a healer.
const HIRES: Array[StringName] = [
	&"halberdier",
	&"swordsman",
	&"crossbowman",
	&"pikeman",
	&"archer",
	&"swordsman",
	&"pavise",
	&"halberdier",
	&"crossbowman",
	&"medic",
	&"swordsman",
	&"pikeman",
]
## Ticks between attack-move orders to the whole army (squads hired since, idle squads).
const REORDER_TICKS: int = 10 * SimWorld.TICK_RATE

var orders: int = 0  ## orders the owner accepted
var refusals: PackedStringArray = []  ## orders the projection or the owner refused, with why
var _replay: Replay
var _engines_sent: Dictionary[int, bool] = {}
var _next_attack: int = 0
var _hire_index: int = 0


func _init(replay: Replay) -> void:
	_replay = replay


## Queues at most one order for the next tick. True while it has more to say soon.
## The owner takes engine orders and attack-moves at tick zero, the rest from the next tick.
func act(runner: SimRunner) -> bool:
	var world := runner.world
	if world.assault_player == null or world.siege == null:
		return false
	var cmd := _engine(world)
	if cmd == null and world.tick > 0:
		cmd = _hire(world)
	if cmd == null and world.tick >= _next_attack:
		cmd = _attack(world)
		_next_attack = world.tick + REORDER_TICKS
	if cmd == null:
		return false
	var problem := cmd.validate(world)
	if problem.is_empty() and runner.queue_command(cmd):
		orders += 1
		_replay.record(cmd)
	else:
		var why := problem if not problem.is_empty() else "refused by the C++ owner"
		refusals.append("t%d %s: %s" % [world.tick, JSON.stringify(cmd.to_dict()), why])
	return true


## The next affordable hire of the list (the hire panel offers only those).
func _hire(world: SimWorld) -> SimCommand:
	var assault := world.assault_player
	while _hire_index < HIRES.size():
		var kind := HIRES[_hire_index]
		_hire_index += 1
		var price: int = assault.offers.get(kind, -1)
		if price < 1 or assault.gold_left() - price < RESERVE_GOLD:
			continue
		var cmd := AssaultPlayerCommand.hire(world.tick + 1, kind)
		if cmd.validate(world).is_empty():
			return cmd
	return null


## Each engine once: the ram and the guns at the gate (or the intact wall next to a broken
## gate), the ladder at the tower-free wall nearest the keep.
func _engine(world: SimWorld) -> SimCommand:
	for machine in world.siege.machines:
		if (
			_engines_sent.has(machine.id)
			or not machine.active()
			or machine.profile.mode == &"camp"
			or machine.state == SiegeMachine.State.ACCESS
		):
			continue
		_engines_sent[machine.id] = true
		var section := _target(world, machine.profile.mode == &"access")
		if section >= 0:
			return AssaultPlayerCommand.order_engine(world.tick + 1, machine.id, section)
	return null


func _target(world: SimWorld, ladder: bool) -> int:
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	var aim := world.siege.keep.point.y if ladder else wall.center(gate).y
	var best := -1
	var best_distance := INF
	for section in wall.segments:
		if section.hp <= 0 or (ladder and section.tower_profile != &""):
			continue
		if ladder and section.index == wall.gate_index:
			continue
		var distance := absf(wall.center(section).y - aim)
		if distance < best_distance:
			best_distance = distance
			best = section.index
	return best


## One attack-move of every fighting squad to the keep, as a box selection would give.
func _attack(world: SimWorld) -> SimCommand:
	var ids := PackedInt32Array()
	for squad in world.allied_squads(1):
		if squad.is_alive() and not squad.routed and not squad.autonomous_guard:
			ids.append(squad.id)
	if ids.is_empty():
		return null
	var keep := world.siege.keep.point
	return AttackMoveCommand.create(world.tick + 1, ids, keep, FormationPlan.Arrangement.LINE)
