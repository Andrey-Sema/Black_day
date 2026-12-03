class_name SiegeOrders
extends RefCounted
## Engineering and access tasks are evaluated on fixed ticks alongside ordinary squad orders.

const WORK_REACH: float = 45.0
const FIRE_REACH: float = 195.0
const ARROW_TRAVEL: float = 420.0
## Attackers waiting for a way onto the wall stop within this distance of their waiting point.
const WAIT_REACH: float = 40.0
## Tight tolerance at reserved spots keeps waiting squads in distinct slots.
const WAIT_SLOT_REACH: float = 5.0
## Infantry following a ladder or siege tower keeps this far behind it (px).
const ESCORT_GAP: float = 30.0
## Closer than this to its landing spot, escorts wait at the spot itself, ready to climb.
const ESCORT_LANDING: float = 120.0
## Foot soldiers on the wall walk strike an engine at the foot of the wall within this reach
## (poles, stones and boiling water over the parapet), px from the wall walk.
const WALL_STRIKE_REACH: float = 150.0
## Waiting attackers engage defender squads on the ground this close.
const SORTIE_REACH: float = 220.0
## A squad that finds its waiting spot taken lines up this far behind the squad there (px).
const WAIT_GAP: float = 48.0
## Most squads one waiting line holds before a newcomer stands in the last one (0.17.0: bigger
## squads thin out more slowly at the wall, and a dozen or more wait on one lane at once).
const WAIT_LINE: int = 24
## Spots along the wall a storming squad tries, alternating sides (_along_wall).
const WALL_SLOTS: int = 9


static func assign(world: SimWorld, command: SiegeCommand) -> void:
	var assigned := false
	for squad in FormationPlan.collect(world, command.squad_ids):
		if _eligible(squad, command.operation):
			squad.finish_order()
			squad.order_queue.clear()
			world.siege.tasks[squad.id] = SiegeTask.new(command.operation, command.target)
			assigned = true
	if not assigned:
		world.siege.message("This action needs eligible defenders")


static func _eligible(squad: SimSquad, operation: SiegeCommand.Action) -> bool:
	if squad.team != 0 or squad.routed:
		return false
	if operation == SiegeCommand.Action.REPAIR or operation == SiegeCommand.Action.COUNTERMINE:
		return squad.def.has_tag(&"sapper")
	if operation == SiegeCommand.Action.MOUNT or operation == SiegeCommand.Action.PUSH:
		return not squad.def.has_tag(&"cavalry")
	return true


## Called before a squad decides what to do. True means a siege task owns its anchor.
static func prepare(world: SimWorld, squad: SimSquad) -> bool:
	var siege := world.siege
	if squad.order != SimSquad.Order.NONE:
		siege.tasks.erase(squad.id)
		_resolve_walk_order(world, squad)
	var task: SiegeTask = siege.tasks.get(squad.id)
	if task == null and squad.team == 0 and GarrisonWatch.respond(world, squad):
		task = siege.tasks.get(squad.id)
	if task != null:
		_player_task(world, squad, task)
		return true
	if squad.carried_engine >= 0 and LadderCrew.walk(world, squad):
		return true
	return _attacker_walk(world, squad)


static func _resolve_walk_order(world: SimWorld, squad: SimSquad) -> void:
	if squad.wall_section < 0:
		return
	if (
		world.attacker_controlled
		and squad.team == 1
		and squad.order_point.x < world.siege.fortress.x
	):
		return
	if squad.order == SimSquad.Order.ATTACK:
		var target := world.get_squad(squad.order_target_id)
		if target != null and (squad.def.is_ranged() or target.wall_section == squad.wall_section):
			return
	world.siege.dismount(world, squad, squad.team)


static func _attacker_walk(world: SimWorld, squad: SimSquad) -> bool:
	if squad.team == 0 or squad.def.flyer or squad.tunnel_open:
		return false
	if world.attacker_controlled and squad.order == SimSquad.Order.NONE:
		return false
	if world.front != null and world.front.tunnel(world, squad):
		return true
	var siege := world.siege
	var wall := siege.fortress
	if squad.wall_section >= 0:
		var section := wall.segments[squad.wall_section]
		if section.captured and world.tick >= squad.wall_since + SiegeBattle.EXIT_DELAY:
			siege.dismount(world, squad, 0)
		return false
	if wall.side(squad.anchor) < 0.0:
		return _storm_keep(world, squad)
	var destination := Vector2(siege.objective_x, squad.anchor.y)
	var machine := siege.entry_machine(squad, destination)
	if machine == null or wall.segments[machine.target_section].hp == 0:
		squad.climb_machine = -1
		return _await_entry(world, squad, destination)
	var section := wall.segments[machine.target_section]
	var entry := wall.face(section, 1, squad.def.radius + 4.0)
	if absf(squad.anchor.x - wall.x) < 320.0 and _climbing(world, squad, machine):
		return _queue_for_ladder(world, squad, machine, entry)
	if squad.anchor.distance_to(entry) > SiegeBattle.MOUNT_DISTANCE:
		squad.climb_machine = -1
		# Near the wall, approach the entrance even if an enemy on top is attracting the squad.
		if absf(squad.anchor.x - wall.x) < 320.0:
			SquadAI.move_for_siege(world, squad, entry, 12.0)
			return true
		return false
	if squad.climb_machine != machine.id:
		squad.climb_machine = machine.id
		squad.climb_at = (
			world.tick + roundi(siege.catalog.number("climb_seconds") * SimWorld.TICK_RATE)
		)
	if world.tick >= squad.climb_at:
		siege.mount(world, squad, section)
		squad.climb_machine = -1
		return false
	squad.mode = SimSquad.Mode.HOLD
	return true


## Another squad of [param squad]'s side is going up [param machine] right now.
static func _climbing(world: SimWorld, squad: SimSquad, machine: SiegeMachine) -> bool:
	for other in world.allied_squads(squad.team):
		if (
			other != squad
			and other.climb_machine == machine.id
			and other.wall_section < 0
			and other.is_alive()
		):
			return true
	return false


## Squads that reach a ladder together line up at its foot, one behind the other, and climb
## from their places in the line as fast as one alone (two squads used to stand in one
## another there while both climbed).
static func _queue_for_ladder(
	world: SimWorld, squad: SimSquad, machine: SiegeMachine, entry: Vector2
) -> bool:
	var spot := world.clamp_to_field(_behind_waiting(world, squad, entry))
	if squad.anchor.distance_to(spot) > WAIT_SLOT_REACH:
		squad.climb_machine = -1
		SquadAI.move_for_siege(world, squad, spot, WAIT_SLOT_REACH * 0.5)
		return true
	squad.mode = SimSquad.Mode.HOLD
	squad.facing = Vector2.LEFT
	if squad.climb_machine != machine.id:
		squad.climb_machine = machine.id
		squad.climb_at = (
			world.tick + roundi(world.siege.catalog.number("climb_seconds") * SimWorld.TICK_RATE)
		)
	elif world.tick >= squad.climb_at:
		world.siege.mount(world, squad, world.siege.fortress.segments[machine.target_section])
		squad.climb_machine = -1
		return false
	return true


## Melee attackers with no way in (no ladder, breach or open gate) follow a ladder or siege
## tower that is still on its way (and climb as soon as it lands), or wait out of bow range on
## the lane of the nearest working engine; with no engine left they stand at the wall and hack
## at it (WallAssault). They head in when entry_machine() or a passage offers a way. They still
## meet sorties, and a boss never waits: it leads the assault.
static func _await_entry(world: SimWorld, squad: SimSquad, destination: Vector2) -> bool:
	var siege := world.siege
	var wall := siege.fortress
	if (
		world.attacker_controlled
		or squad.def.is_ranged()
		or (world.front != null and squad.id == world.front.boss_squad)
		or wall.nearest_passage(squad.anchor, destination, squad.def.radius) != null
		or _sortie_near(world, squad)
	):
		return false
	var wait := Vector2(wall.x + world.db.rules.director.wait_distance, squad.anchor.y)
	var closest := INF
	var at_wall := false
	for machine in siege.machines:
		var gap := absf(machine.pos.y - squad.anchor.y)
		if squad.assault_lane == machine.target_section:
			gap = maxf(0.0, gap - siege.catalog.number("access_spacing") * 0.5)
		if not machine.active() or wall.segments[machine.target_section].hp == 0 or gap >= closest:
			continue
		if machine.profile.mode == &"camp" or EngineAim.shoots(machine):
			# The attackers' own camp is no way onto the wall, and stone-throwers hunt the
			# towers first (EngineAim): waiting for their breach left whole waves idle.
			continue
		closest = gap
		var keep := AssaultDirector.formation_offset(wall, squad)
		var lane_y := wall.segments[machine.target_section].center() + keep.y
		var line_x := wall.x + world.db.rules.director.wait_distance + keep.x
		wait = world.clamp_to_field(Vector2(line_x, lane_y))
		at_wall = _press_breach(world, squad, machine)
		if at_wall:
			var section := wall.segments[machine.target_section]
			wait = wall.face(section, 1, squad.def.radius + 8.0)
		elif machine.profile.mode == &"access" and not squad.def.has_tag(&"cavalry"):
			var section := wall.segments[machine.target_section]
			var landing := wall.face(section, 1, squad.def.radius + 4.0)
			wait = machine.pos + Vector2(ESCORT_GAP + squad.back_extent(), 0.0) + keep
			if wait.x - landing.x < ESCORT_LANDING:
				# The engine is about to land: stand ready at its foot, within climbing reach.
				wait = landing
	if closest == INF and not squad.def.has_tag(&"cavalry"):
		# No engine to follow: stand at the wall and hack at it (WallAssault). Field works in
		# the way are walked round or hacked through (FieldWorks). They used to keep the
		# squad at the waiting spot whenever the player had built anything on the field, and
		# whole waves stood and stared (a player's report, 0.18.0).
		var face := wall.face(wall.section_at(squad.anchor.y), 1, squad.def.radius + 2.0)
		wait = Vector2(face.x, squad.anchor.y)
		at_wall = true
	wait = _along_wall(world, squad, wait) if at_wall else _behind_waiting(world, squad, wait)
	wait = world.clamp_to_field(wait)
	if squad.anchor.distance_to(wait) <= WAIT_SLOT_REACH:
		squad.mode = SimSquad.Mode.HOLD
		squad.facing = Vector2.LEFT
		return true
	SquadAI.move_for_siege(world, squad, wait, WAIT_SLOT_REACH * 0.5)
	return true


## Infantry storms the section once its engine is at work: it hacks at the masonry beside
## the ram instead of watching from out of range (0.18.0; before, only every third squad on
## the hard setting did).
static func _press_breach(world: SimWorld, squad: SimSquad, engine: SiegeMachine) -> bool:
	return (
		world.commander != null
		and not squad.def.has_tag(&"cavalry")
		and engine.state == SiegeMachine.State.WORK
		and engine.profile.mode in [&"ram", &"lob", &"ball", &"bolt"]
	)


## A spot at the wall for [param squad] beside the squads already hacking at it, as near
## [param wait] as there is room; behind them only when the wall is full. Squads storming the
## wall used to queue in one column on their lane, up to a field's width long, and only the
## head of it fought (a player's report, 0.18.0).
static func _along_wall(world: SimWorld, squad: SimSquad, wait: Vector2) -> Vector2:
	var bounds := world.siege.fortress.bounds
	var step := squad.width() + WAIT_GAP
	var margin := squad.width() * 0.5
	for k in WALL_SLOTS:
		var side := float((k + 1) / 2) * (1.0 if k % 2 == 1 else -1.0)
		var spot := wait + Vector2(0.0, side * step)
		if spot.y - margin < bounds.position.y or spot.y + margin > bounds.end.y:
			continue
		if _waiting_at(world, squad, spot, wait) == null:
			return spot
	return _behind_waiting(world, squad, wait)


## Squads waiting on one lane used to be given one spot: the later squad stood inside the
## first, whose settled soldiers shoved it out at several times walking pace every few ticks,
## and its men danced back and forth for as long as they waited. A squad now lines up behind
## every friendly squad holding where it would stand that is nearer the spot than it is (so the
## squads keep their order in the line and never swap places).
static func _behind_waiting(world: SimWorld, squad: SimSquad, wait: Vector2) -> Vector2:
	var spot := wait
	for attempt in WAIT_LINE:
		var blocker := _waiting_at(world, squad, spot, wait)
		if blocker == null:
			break
		spot.x = blocker.anchor.x + blocker.back_extent() + squad.def.radius + WAIT_GAP
	return spot


## A friendly squad holding on the ground, nearer [param wait] than [param squad], whose ranks
## would overlap [param squad] at [param spot] (both face the wall, to the left: their ranks
## reach back to the right of the anchor).
static func _waiting_at(world: SimWorld, squad: SimSquad, spot: Vector2, wait: Vector2) -> SimSquad:
	# Nearness along the line (across the field), not straight to the spot: squads side by
	# side at different heights each measured their own way and each thought itself first, so
	# three wide squads could stand in one another for good (0.17.0).
	var mine := absf(squad.anchor.x - wait.x)
	var width := squad.width()
	var front_edge := spot.x - squad.def.radius
	var back_edge := spot.x + squad.back_extent()
	for other in world.allied_squads(squad.team):
		if (
			other == squad
			or other.team != squad.team
			or other.mode != SimSquad.Mode.HOLD
			or other.routed
			or other.wall_section >= 0
			or not other.is_alive()
		):
			continue
		var theirs := absf(other.anchor.x - wait.x)
		if theirs > mine or (theirs == mine and other.id > squad.id):
			continue
		if absf(other.anchor.y - spot.y) * 2.0 >= other.width() + width:
			continue
		var front := maxf(front_edge, other.anchor.x - other.def.radius - WAIT_GAP * 0.5)
		var back := minf(back_edge, other.anchor.x + other.back_extent() + WAIT_GAP * 0.5)
		if front < back:
			return other
	return null


## Inside the walls an attacker squad with no defender near marches on the castle and stands
## beside it (holding it; its soldiers strike it through WallAssault). Defenders near: the
## ordinary fight goes on.
static func _storm_keep(world: SimWorld, squad: SimSquad) -> bool:
	var keep := world.siege.keep
	for other in world.opposing_squads(squad.team):
		if (
			other.team != squad.team
			and other.is_alive()
			and not other.routed
			and other.wall_section < 0
			and other.anchor.distance_squared_to(squad.anchor) < SORTIE_REACH * SORTIE_REACH
		):
			return false
	var side := clampf(squad.anchor.y - keep.point.y, -keep.radius, keep.radius)
	var spot := keep.point + Vector2(keep.radius + squad.def.radius + 4.0, side)
	if squad.anchor.distance_to(spot) <= WAIT_REACH:
		squad.mode = SimSquad.Mode.HOLD
		squad.facing = Vector2.LEFT
		return true
	SquadAI.move_for_siege(world, squad, spot, WAIT_REACH * 0.5)
	return true


## A defender squad outside the wall close enough that waiting attackers turn to fight it.
static func _sortie_near(world: SimWorld, squad: SimSquad) -> bool:
	for other in world.opposing_squads(squad.team):
		if (
			other.team != squad.team
			and other.is_alive()
			and other.wall_section < 0
			and world.siege.fortress.side(other.anchor) > 0.0
			and other.anchor.distance_squared_to(squad.anchor) < SORTIE_REACH * SORTIE_REACH
		):
			return true
	return false


static func _player_task(world: SimWorld, squad: SimSquad, task: SiegeTask) -> void:
	squad.mode = SimSquad.Mode.HOLD
	var siege := world.siege
	var completed := false
	match task.operation:
		SiegeCommand.Action.MOUNT, SiegeCommand.Action.REPAIR:
			completed = _on_wall_task(world, squad, task)
		SiegeCommand.Action.IGNITE_TRAP:
			completed = _ignite_trap(world, squad, task)
		_:
			var machine := siege.get_machine(task.target)
			if machine == null or not machine.active():
				completed = true
			else:
				completed = _engine_task(world, squad, task, machine)
	if completed:
		siege.tasks.erase(squad.id)


static func _on_wall_task(world: SimWorld, squad: SimSquad, task: SiegeTask) -> bool:
	var siege := world.siege
	var section := siege.fortress.segments[task.target]
	if task.operation == SiegeCommand.Action.REPAIR:
		if not siege.needs_repair(section):
			return true
	elif squad.wall_section == task.target or section.hp == 0:
		return true
	if squad.wall_section >= 0:
		siege.dismount(world, squad, 0)
	var point := siege.fortress.face(section, 0, squad.def.radius + 4.0)
	if squad.anchor.distance_to(point) > WORK_REACH:
		SquadAI.move_for_siege(world, squad, point, WORK_REACH * 0.6)
		return false
	if task.operation == SiegeCommand.Action.MOUNT:
		siege.mount(world, squad, section)
		return true
	if world.tick >= task.ready_at:
		var amount := roundi(siege.catalog.number("repair"))
		if section.hp < section.max_hp:
			siege.repair_wall(world, section, amount)
		else:
			siege.repair_tower(section, amount, world.tick)
		task.ready_at = world.tick + SimWorld.TICK_RATE
	return not siege.needs_repair(section)


static func _engine_task(
	world: SimWorld, squad: SimSquad, task: SiegeTask, machine: SiegeMachine
) -> bool:
	var siege := world.siege
	var section := siege.fortress.segments[machine.target_section]
	match task.operation:
		SiegeCommand.Action.COUNTERMINE:
			if machine.profile.mode != &"dig":
				return true
			return _countermine(world, squad, task, machine, section)
		SiegeCommand.Action.PUSH:
			if machine.profile.mode != &"access":
				return true
			if squad.wall_section != section.index:
				var climb := SiegeTask.new(SiegeCommand.Action.MOUNT, section.index)
				_on_wall_task(world, squad, climb)
				return section.hp == 0
			if machine.state == SiegeMachine.State.ACCESS:
				push_off(siege, machine, section)
				return true
			return false
		SiegeCommand.Action.IGNITE_ENGINE:
			if not machine.profile.wood:
				return true
			if not _approach(world, squad, machine.pos, FIRE_REACH):
				return false
			SiegeHazards.ignite_engine(world, siege, machine)
			return true
	if machine.carried():
		# The ladder is out of reach on its crew's shoulders: go for the crew instead.
		var crew := world.get_squad(machine.bearers)
		if crew != null and crew.is_alive():
			var order := SquadOrder.new(SimSquad.Order.ATTACK, crew.anchor, squad.facing, crew.id)
			squad.issue(order, false)
		return true
	return _hit_engine(world, squad, machine) or not machine.active()


## Throws a landed ladder or siege tower off [param section].
static func push_off(siege: SiegeBattle, machine: SiegeMachine, section: SiegeSegment) -> void:
	machine.destroy()
	siege.message("Access pushed away at section %d", [section.index + 1])


## Whether [param squad] reaches [param target] from where it stands (wall walk included).
static func in_reach(world: SimWorld, squad: SimSquad, target: Vector2, reach: float) -> bool:
	var wall := world.siege.fortress
	var elevation := wall.height if squad.wall_section >= 0 else 0.0
	return (
		squad.anchor.distance_to(target) <= reach
		and not wall.blocks_line(squad.anchor, target, elevation)
	)


static func _countermine(
	world: SimWorld, squad: SimSquad, task: SiegeTask, machine: SiegeMachine, section: SiegeSegment
) -> bool:
	var siege := world.siege
	if squad.wall_section >= 0:
		siege.dismount(world, squad, 0)
	var point := siege.fortress.face(section, 0, squad.def.radius + 4.0)
	if squad.anchor.distance_to(point) > WORK_REACH:
		SquadAI.move_for_siege(world, squad, point, WORK_REACH * 0.6)
	elif machine.state == SiegeMachine.State.WORK:
		if task.ready_at == 0:
			task.ready_at = world.tick + SimWorld.TICK_RATE * 2
		elif world.tick >= task.ready_at:
			machine.destroy()
			siege.message("Countermine cleared section %d", [section.index + 1])
			return true
	return false


## Attacks [param machine] with [param squad]. Shooters inside the keep climb the wall that
## faces the engine; foot soldiers strike an engine at the foot of the wall from the wall walk
## when no gate or breach leads out; riders need a way out. True when the order cannot be
## carried out (the squad is told why and freed instead of waiting at the wall for ever).
static func _hit_engine(world: SimWorld, squad: SimSquad, machine: SiegeMachine) -> bool:
	var siege := world.siege
	var wall := siege.fortress
	var shoot := squad.def.is_ranged() and squad.fire_mode != SimSquad.FireMode.HOLD_FIRE
	var weapon_range := squad.def.attack_range
	if not shoot and squad.def.is_ranged():
		weapon_range = UnitAI.BACKUP_REACH
	var reach := weapon_range + squad.def.radius + 12.0
	var inside := squad.wall_section >= 0 or wall.side(squad.anchor) < 0.0
	var outside := wall.side(machine.pos) > 0.0 and inside
	var way_out := wall.nearest_passage(squad.anchor, machine.pos, squad.def.radius) != null
	var post := _post_against(siege, machine)
	if outside and post != null and not squad.def.has_tag(&"cavalry"):
		var at_foot := absf(machine.pos.x - wall.x) <= wall.half_width + WALL_STRIKE_REACH
		if shoot or (at_foot and (squad.wall_section >= 0 or not way_out)):
			if squad.wall_section != post.index:
				_on_wall_task(world, squad, SiegeTask.new(SiegeCommand.Action.MOUNT, post.index))
				return false
			if not shoot:
				reach = WALL_STRIKE_REACH + squad.def.radius
			_strike_engine(world, squad, machine, reach, shoot)
			return false
	if outside and squad.wall_section < 0 and not way_out:
		siege.message("No way out to the %s: open the gate", [machine.profile.title])
		return true
	if squad.wall_section >= 0 and not shoot:
		siege.dismount(world, squad, 0)
	if _approach(world, squad, machine.pos, reach * 0.9):
		_strike_engine(world, squad, machine, reach, shoot)
	return false


## Defending shooters with no soldier to shoot at fire on the nearest engine in reach without
## leaving their place (a ram at the gate or a ladder crew used to roll in unopposed while
## the wall's bows waited for people). True when the squad has an engine to shoot.
static func idle_engine_fire(world: SimWorld, squad: SimSquad) -> bool:
	if (
		squad.team != 0
		or not squad.def.is_ranged()
		or squad.fire_mode == SimSquad.FireMode.HOLD_FIRE
		or squad.order != SimSquad.Order.NONE
	):
		return false
	var siege := world.siege
	var reach := squad.def.attack_range + squad.def.radius + 12.0
	var best: SiegeMachine
	var best_distance := reach
	for machine in siege.machines:
		if not machine.active() or machine.carried() or machine.profile.mode == &"camp":
			continue
		var distance := squad.anchor.distance_to(machine.pos)
		if distance <= best_distance:
			best = machine
			best_distance = distance
	if best == null:
		return false
	squad.mode = SimSquad.Mode.HOLD
	_strike_engine(world, squad, best, reach, true)
	return true


## The standing wall section facing [param machine] (the one it works on once there), or
## null when that section is breached or held by the enemy.
static func _post_against(siege: SiegeBattle, machine: SiegeMachine) -> SiegeSegment:
	var section := siege.fortress.section_at(machine.pos.y)
	if machine.state != SiegeMachine.State.APPROACH:
		section = siege.fortress.segments[machine.target_section]
	if section.hp == 0 or section.captured:
		return null
	return section


static func _strike_engine(
	world: SimWorld, squad: SimSquad, machine: SiegeMachine, reach: float, shoot: bool
) -> void:
	var siege := world.siege
	if shoot and squad.fire_mode == SimSquad.FireMode.VOLLEY:
		for unit in squad.members:
			if unit.is_alive() and not _engine_in_reach(siege, unit, machine, reach):
				return
	for unit in squad.members:
		if not unit.is_alive() or not _engine_in_reach(siege, unit, machine, reach):
			continue
		if shoot:
			if world.supplies != null and not world.supplies.pay_shot(unit):
				continue
			unit.cooldown_ticks = unit.def.attack_interval_ticks
			_shoot_engine(world, siege, unit, machine)
		else:
			var damage := unit.def.melee_damage if unit.def.is_ranged() else unit.def.damage
			unit.cooldown_ticks = (
				UnitAI.BACKUP_INTERVAL_TICKS
				if unit.def.is_ranged()
				else unit.def.attack_interval_ticks
			)
			var blow := troop_damage(siege, unit.def, damage, false)
			machine.damage(maxi(1, blow * machine.troop_percent / 100))


## Damage [param base] of [param def]'s shot ([param shot]) or blow on a siege engine. Engines
## are exposed to foot shooters (siege.json troop_engine_damage, +10%) but shrug off swords,
## hooves and riders' pistols (melee_engine_damage, -40%).
static func troop_damage(siege: SiegeBattle, def: UnitDef, base: int, shot: bool) -> int:
	var foot_shot := shot and not def.has_tag(&"cavalry")
	var key := "troop_engine_damage" if foot_shot else "melee_engine_damage"
	return maxi(1, roundi(base * siege.catalog.number(key)))


static func _engine_in_reach(
	siege: SiegeBattle, unit: SimUnit, machine: SiegeMachine, reach: float
) -> bool:
	return (
		not unit.withdrawing
		and unit.cooldown_ticks == 0
		and unit.pos.distance_to(machine.pos) <= reach
		and not siege.fortress.blocks_line(unit.pos, machine.pos, unit.z)
	)


static func _shoot_engine(
	world: SimWorld, siege: SiegeBattle, unit: SimUnit, machine: SiegeMachine
) -> void:
	var delay := ceili(unit.pos.distance_to(machine.pos) / ARROW_TRAVEL * SimWorld.TICK_RATE)
	var damage := troop_damage(siege, unit.def, unit.def.damage, true)
	damage = maxi(1, damage * machine.troop_percent / 100)
	var shot := SiegeShot.new(
		SiegeShot.Target.MACHINE, 0, unit.pos, machine.pos, world.tick, delay, damage
	)
	shot.target_id = machine.id
	shot.arrow = unit.def.projectile == UnitDef.Projectile.ARROW
	shot.elevation = unit.z
	siege.shots.append(shot)


static func _ignite_trap(world: SimWorld, squad: SimSquad, task: SiegeTask) -> bool:
	var siege := world.siege
	var trap: SiegeTrap = siege.traps.get(task.target)
	if trap == null or trap.spent or trap.profile.mode != &"tar":
		return true
	if not _approach(world, squad, trap.position, FIRE_REACH):
		return false
	SiegeHazards.ignite_trap(world, siege, trap)
	return true


static func _approach(world: SimWorld, squad: SimSquad, target: Vector2, reach: float) -> bool:
	var siege := world.siege
	if in_reach(world, squad, target, reach):
		return true
	if squad.wall_section >= 0:
		siege.dismount(world, squad, 0)
	SquadAI.move_for_siege(world, squad, target, reach * 0.7)
	return false
