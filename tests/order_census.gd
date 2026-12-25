class_name OrderCensus
extends RefCounted
## Counts the orders the C++ owner refuses. In one moment of a battle it asks for every plain
## order of every kind of squad to a grid of places over the whole field, without giving any of
## them, and names each refusal by what was asked. A refusal is explained only by the facts a
## player can see (OrderReasons); anything else is a defect of the core (docs/CORE_STABILITY.md).

const Orders = preload("res://src/core/siege_live_orders.gd")
const STEP: float = 480.0
const EDGE: float = 100.0

var asked: int = 0
var accepted: int = 0
var on_works: int = 0  ## of those asked, orders to gates, walls, towers, engines and traps
## "order | from | to" -> how many refusals nobody can explain, and one example of each.
var unexplained: Dictionary[String, int] = {}
var examples: Dictionary[String, String] = {}

var _world: SimWorld
var _owner: SiegeSession


## Opens a battle of [param scene] (its first morning, or a later day or night on a worn and
## built-up fort) and counts at its start, with the gates open, and in
## the middle of the fight. Prints the table; returns how many refusals nobody can explain.
static func survey(scene: String, day: int = 1, raid: bool = false) -> int:
	var runner := _open(GameDB.load_default(SimWorld.TICK_RATE), scene, day, raid)
	if runner == null:
		return 1
	var sum := 0
	for moment: String in ["shut", "open", "fight"]:
		if moment == "shut":
			_man_the_wall(runner)
		elif moment == "open":
			_open_gates(runner)
		runner.start(900 if moment == "fight" else 300 if moment == "shut" else 20)
		runner.collect()
		if not runner.live.stopped.is_empty():
			print("%s: stopped: %s" % [scene, runner.live.stopped])
			return sum + 1
		if runner.live.winner != SimWorld.NO_WINNER:
			break
		var census := OrderCensus.new()
		census.take(runner)
		sum += census.total()
		print(
			(
				"%s day %d%s %s: asked %d (%d to works), taken %d, unexplained %d"
				% [
					scene,
					day,
					" night" if raid else "",
					moment,
					census.asked,
					census.on_works,
					census.accepted,
					census.total()
				]
			)
		)
		for key in census.unexplained:
			print("  %5d  %s   e.g. %s" % [census.unexplained[key], key, census.examples[key]])
	return sum


## Sends every squad to a place of its own over the whole field and counts those that stand still
## far from it: an order taken must also be carried out. Hardy and fast, so that the enemy does
## not answer for the way.
static func marches(scene: String, day: int = 1, raid: bool = false) -> int:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for kind: StringName in db.units:
		var def := db.get_unit(kind)
		if def.is_player_offer() or def.id == &"captain":
			def.max_hp = 60000
			def.speed *= 2.0
	var runner := _open(db, scene, day, raid)
	if runner == null:
		return 1
	var world := runner.world
	_open_gates(runner)
	_advance(runner, 20)
	var places := PackedVector2Array()
	var area := world.bounds.grow(-EDGE)
	for x in range(int(area.position.x), int(area.end.x), 520):
		for y in range(int(area.position.y), int(area.end.y), 470):
			places.append(Vector2(x, y))
	var squads: Array[SimSquad] = []
	for squad in world.squads:
		if squad.team == 0 and not squad.autonomous_guard and squad.wall_section < 0:
			squads.append(squad)
	var sum := 0
	var next := 0
	while next < places.size() and not squads.is_empty():
		var sent := {}
		for squad in squads:
			if next == places.size():
				break
			if not squad.is_alive() or squad.routed:
				continue
			var ids := PackedInt32Array([squad.id])
			if not runner.queue_command(MoveCommand.create(world.tick + 1, ids, places[next])):
				print("  %s refused: %s to %s" % [scene, squad.def.id, places[next]])
				sum += 1
			sent[squad] = [squad.anchor, places[next]]
			next += 1
		if sent.is_empty() or not _advance(runner, 1500):
			break
		var slow := _standing(runner, sent, 60)
		# One that goes through a gap man by man waits for its own: only who stands on is lost.
		if not slow.is_empty():
			slow = _standing(runner, slow, 600)
		for squad: SimSquad in slow:
			var from: Vector2 = (sent[squad] as Array)[0]
			var to: Vector2 = (sent[squad] as Array)[1]
			var way := "from %s to %s stands at %s" % [from, to, squad.anchor]
			print("  %s: %s %d %s" % [scene, squad.def.id, squad.id, way])
			sum += 1
	if not runner.live.stopped.is_empty():
		print("%s: stopped: %s" % [scene, runner.live.stopped])
		sum += 1
	print("%s marches: %d of %d places, %d astray" % [scene, next, places.size(), sum])
	return sum


## Those of [param sent] (squad -> [from, to]) that did not move for [param ticks] far from their
## place. A fight holds a squad where it is: that is no fault of the way.
static func _standing(runner: SimRunner, sent: Dictionary, ticks: int) -> Dictionary:
	var before := {}
	for squad: SimSquad in sent:
		before[squad] = squad.anchor
	var still := {}
	if not _advance(runner, ticks):
		return still
	for squad: SimSquad in sent:
		var to: Vector2 = (sent[squad] as Array)[1]
		if (
			squad.is_alive()
			and squad.anchor.distance_to(before[squad] as Vector2) < 2.0
			and squad.anchor.distance_to(to) > 420.0
			and not _fights(runner.world, squad)
		):
			still[squad] = sent[squad]
	return still


static func _fights(world: SimWorld, squad: SimSquad) -> bool:
	const REACH: float = 200.0
	for other in world.squads:
		if other.team != squad.team and other.is_alive():
			if other.anchor.distance_to(squad.anchor) < REACH:
				return true
	return false


## Whether the battle still goes on after [param ticks].
static func _advance(runner: SimRunner, ticks: int) -> bool:
	for i in ticks / 20:
		runner.start(20)
		runner.collect()
	return runner.live.stopped.is_empty() and runner.live.winner == SimWorld.NO_WINNER


static func _open(db: GameDB, scene: String, day: int, raid: bool) -> SimRunner:
	var state := TrialPowers.open_scene(db, scene, StoryFlow.TRIAL_PROFILE).battle
	CampaignLedger.mark_trial(state)
	state.earn(CampaignLedger.TRIAL_REASON, 900000)
	_hire_everybody(db, state)
	while state.day < day and state.day < state.duration:
		TrialPowers.apply(state, "trial_skip", 0)
		state.raided = true
		state.advance()
	if day > 1:
		_wear(db, state)
	if raid:
		TrialPowers.apply(state, "trial_skip", 0)
	if state.day != day or not CampaignBattle.begin(state, raid):
		print("%s: no battle on day %d" % [scene, day])
		return null
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(world, false)
	if runner.begin_defense(state, 5):
		return runner
	print("%s: the owner refused the battle: %s" % [scene, SiegeRefusal.text()])
	return null


## One squad of every kind the player may hire, as far as the keep has room.
static func _hire_everybody(db: GameDB, state: CampaignState) -> void:
	while state.can_build("barracks"):
		state.build(db, "barracks")
	for kind: StringName in db.units:
		var def := db.get_unit(kind)
		if def.is_player_offer() and state.roster.size() < state.squad_cap():
			state.reinforce(def)


## The fort of a later day: a breach in the front, in the north and in the west, and the
## player's own towers, ditches and walls on the field.
static func _wear(db: GameDB, state: CampaignState) -> void:
	const A := SiegeCommand.Action
	var siege := SiegeBattle.new(db.siege, CampaignFort.field_for(db, state.fort))
	CampaignFort.restore(siege, state.fort)
	var wall := siege.fortress
	wall.segments[wall.gate_index + 2].damage(1 << 20)
	if wall.ring != null:
		for i: int in [2, wall.ring.pieces.size() / 2]:
			var piece := wall.ring.pieces[i]
			if not piece.gate:
				piece.damage(1 << 20)
	CampaignFort.store(state, siege)
	state.metal = 9
	var x := wall.x
	var works: Array[Array] = [
		[A.BUILD_TOWER, &"arrow", Vector2(x + 500, 300)],
		[A.BUILD_TRAP, &"moat", Vector2(x + 420, 800)],
		[A.BUILD_TRAP, &"stakes", Vector2(x + 620, 560)],
		[A.BUILD_WALL, &"wall", Vector2(x + 820, 700)],
	]
	for work in works:
		var kind: SiegeCommand.Action = work[0]
		var profile: StringName = work[1]
		var at: Vector2 = work[2]
		var refusal := CampaignFort.change(state, db, kind, -1, profile, -1, at)
		if not refusal.is_empty():
			print("  not built: %s: %s" % [profile, refusal])


## The first three squads of foot go up on the front wall.
static func _man_the_wall(runner: SimRunner) -> void:
	var world := runner.world
	var sent := 0
	for squad in world.squads:
		if squad.team != 0 or squad.wall_section >= 0 or not WallPlaces.can_garrison(squad):
			continue
		if squad.def.id == &"captain" or squad.autonomous_guard:
			continue
		var order := SiegeCommand.create(
			world.tick + 1, SiegeCommand.Action.MOUNT, 2 + sent * 3, [squad.id]
		)
		sent += int(runner.queue_command(order))
		if sent == 3:
			return


static func _open_gates(runner: SimRunner) -> void:
	var wall := runner.world.siege.fortress
	var gates: Array[SiegeSegment] = wall.segments.duplicate()
	if wall.ring != null:
		gates.append_array(wall.ring.pieces)
	for gate in gates:
		if gate.gate and gate.hp > 0:
			runner.queue_command(
				SiegeCommand.create(
					runner.world.tick + 1, SiegeCommand.Action.OPEN_GATE, gate.index
				)
			)


func take(runner: SimRunner) -> void:
	_world = runner.world
	_owner = runner.live.owner
	var kinds: Dictionary[String, bool] = {}
	var field := PackedInt32Array()
	for squad in _world.squads:
		if squad.team != 0 or not squad.is_alive() or squad.autonomous_guard or squad.routed:
			continue
		if squad.wall_section < 0:
			field.append(squad.id)
		var key := "%s %s" % [_place(squad.anchor, squad), _sort(squad)]
		if kinds.has(key):
			continue
		kinds[key] = true
		_ask_all(PackedInt32Array([squad.id]), _place(squad.anchor, squad), _sort(squad))
	if field.size() > 1:
		_ask_all(field, "group", "everybody")
	_ask_works()


func total() -> int:
	var sum := 0
	for key in unexplained:
		sum += unexplained[key]
	return sum


func _ask_all(ids: PackedInt32Array, from: String, sort: String) -> void:
	var tick := _world.tick + 1
	var bounds := _world.bounds.grow(-EDGE)
	var y := bounds.position.y
	while y <= bounds.end.y:
		var x := bounds.position.x
		while x <= bounds.end.x:
			var at := Vector2(x + 0.5, y + 0.25)
			_ask(MoveCommand.create(tick, ids, at), ids, from, sort, at)
			_ask(AttackMoveCommand.create(tick, ids, at), ids, from, sort, at)
			_ask(RetreatCommand.create(tick, ids, at), ids, from, sort, at)
			var line := FormLineCommand.create(
				tick, ids, at - Vector2(0, 60), at + Vector2(0, 60), false, true
			)
			_ask(line, ids, from, sort, at)
			x += STEP
		y += STEP
	var anchor := _world.get_squad(ids[0]).anchor
	for shape: FormationPlan.Arrangement in FormationPlan.Arrangement.values():
		if (
			shape == FormationPlan.Arrangement.WEDGE
			and not FormationPlan.can_wedge(FormationPlan.collect(_world, ids))
		):
			continue
		var move := MoveCommand.create(tick, ids, anchor + Vector2(-40, 30), shape)
		_ask(move, ids, from, sort, anchor)
	for stance: SimSquad.Stance in SimSquad.Stance.values():
		_ask(SetStanceCommand.create(tick, ids, stance), ids, from, sort, anchor)
	for enemy in _world.squads:
		if enemy.team == 1 and enemy.is_alive() and enemy.wall_section < 0:
			_ask(AttackCommand.create(tick, ids, enemy.id), ids, from, sort, enemy.anchor)
			break


func _ask(
	order: SimCommand, ids: PackedInt32Array, from: String, sort: String, to: Vector2
) -> void:
	asked += 1
	if Orders.takes(_world, _owner, order):
		accepted += 1
		return
	if not OrderReasons.of(_world, order).is_empty():
		return
	var key := "%s | %s %s | %s" % [order.get_kind(), sort, from, _place(to, null)]
	unexplained[key] = unexplained.get(key, 0) + 1
	examples[key] = "squads %s from %s to %s" % [ids, _world.get_squad(ids[0]).anchor, to]


## Every order to a gate, a wall section, a tower, a siege engine and a trap: each kind of squad
## and each target of each order. The rule book (SimCommand.validate) is what the interface goes
## by, so an order it allows and the owner does not take is a defect.
func _ask_works() -> void:
	const A := SiegeCommand.Action
	var siege := _world.siege
	var tick := _world.tick + 1
	for gate: SiegeCommand.Action in SiegeCommand.GATE_ACTIONS:
		for target in _sections():
			_ask_work(SiegeCommand.create(tick, gate, target), "")
	for site: int in siege.towers:
		for turn: StringName in [SiegeCommand.AIM_LEFT, SiegeCommand.AIM_RIGHT]:
			_ask_work(SiegeCommand.create(tick, A.AIM_TOWER, site, [], turn), "tower")
		for machine in siege.machines:
			_ask_work(
				BatteryFocusCommand.create(tick, site, machine.id), String(machine.profile.id)
			)
	var kinds: Dictionary[StringName, bool] = {}
	for squad in _world.squads:
		if squad.team != 0 or not squad.is_alive() or squad.autonomous_guard or squad.routed:
			continue
		if kinds.has(squad.def.id):
			continue
		kinds[squad.def.id] = true
		var ids: Array = [squad.id]
		for work: SiegeCommand.Action in SiegeCommand.SQUAD_ACTIONS:
			var targets := _sections()
			for machine in siege.machines:
				targets.append(machine.id)
			for i: int in siege.traps:
				targets.append(i)
			for target in targets:
				_ask_work(SiegeCommand.create(tick, work, target, ids), String(squad.def.id))


func _sections() -> PackedInt32Array:
	var out := PackedInt32Array()
	var wall := _world.siege.fortress
	for section in wall.segments:
		out.append(section.index)
	if wall.ring != null:
		for piece in wall.ring.pieces:
			out.append(piece.index)
	return out


func _ask_work(order: SimCommand, who: String) -> void:
	if not order.validate(_world).is_empty():
		return
	asked += 1
	on_works += 1
	if Orders.takes(_world, _owner, order):
		accepted += 1
		return
	if not OrderReasons.of(_world, order).is_empty():
		return
	var what := order.get_kind()
	var target := ""
	if order is SiegeCommand:
		var siege := order as SiegeCommand
		what = str(SiegeCommand.Action.find_key(siege.operation)).to_lower()
		target = str(siege.target)
	var key := "%s | %s" % [what, who]
	unexplained[key] = unexplained.get(key, 0) + 1
	examples[key] = "target %s: %s" % [target, SiegeRefusal.native()]


func _sort(squad: SimSquad) -> String:
	var busy := squad.members.any(func(u: SimUnit) -> bool: return u.engaged_ticks > 0)
	return "%s%s" % [squad.def.id, " in a fight" if busy else ""]


func _place(at: Vector2, squad: SimSquad) -> String:
	if squad != null and squad.wall_section >= 0:
		return "on the wall"
	var wall := _world.siege.fortress
	if at.x >= wall.x:
		return "east"
	if wall.ring == null:
		return "yard"
	if at.x < wall.ring.rear_x:
		return "west"
	if not wall.ring.outside(at):
		return "yard"
	return "north" if at.y < wall.ring.yard.get_center().y else "south"
