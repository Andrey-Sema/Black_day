class_name SiegeOrders
extends RefCounted
## Engineering and access tasks are evaluated on fixed ticks alongside ordinary squad orders.

const WORK_REACH: float = 45.0
const FIRE_REACH: float = 195.0
const ARROW_TRAVEL: float = 420.0
const WAIT_REACH: float = 40.0
const WAIT_SLOT_REACH: float = 5.0
const ESCORT_GAP: float = 30.0
const ESCORT_LANDING: float = 120.0
const WALL_STRIKE_REACH: float = 150.0
## Waiting infantry releases a stalled engine after this many ticks.
const STALL_TICKS: int = SimWorld.TICK_RATE * 6
const SORTIE_REACH: float = 220.0


static func assign(world: SimWorld, command: SiegeCommand) -> void:
	var assigned := false
	for squad in FormationPlan.collect(world, command.squad_ids):
		if SiegeThreats.eligible_defender(squad, command.operation):
			if (
				command.operation == SiegeCommand.Action.ATTACK_ENGINE
				and not SiegeThreats.can_attack_engine(squad)
			):
				SiegeThreats.warn_no_engine_attack(world.siege, squad)
				assigned = true  # Already explained why the command was refused.
				continue
			squad.finish_order()
			squad.order_queue.clear()
			world.siege.tasks[squad.id] = SiegeTask.new(command.operation, command.target)
			assigned = true
	if not assigned:
		world.siege.message("This action needs eligible defenders")


## Called before a squad decides what to do. True means a siege task owns its anchor.
static func prepare(world: SimWorld, squad: SimSquad) -> bool:
	var siege := world.siege
	if squad.order != SimSquad.Order.NONE:
		siege.tasks.erase(squad.id)
		if _resolve_walk_order(world, squad):
			squad.mode = SimSquad.Mode.HOLD
			return true
		if squad.team == 0 and not squad.def.flyer and not squad.tunnel_open:
			if squad.order == SimSquad.Order.MOVE or squad.order == SimSquad.Order.RETREAT:
				squad.order_point = siege.fortress.ground_order_point(
					squad.anchor, squad.order_point, squad.def.radius
				)
	var task: SiegeTask = siege.tasks.get(squad.id)
	if task == null and squad.team == 0 and GarrisonWatch.respond(world, squad):
		task = siege.tasks.get(squad.id)
	if task != null:
		_player_task(world, squad, task)
		return true
	if squad.carried_engine >= 0 and LadderCrew.walk(world, squad):
		return true
	return _attacker_walk(world, squad)


## Keeps a pending exit order intact while the safe landing is occupied.
static func _resolve_walk_order(world: SimWorld, squad: SimSquad) -> bool:
	if squad.wall_section < 0:
		return false
	var siege := world.siege
	var wall := siege.fortress
	if world.attacker_controlled and squad.team == 1 and squad.order_point.x < wall.x:
		return false
	if squad.order == SimSquad.Order.ATTACK and (squad.team != 0 or squad.has_rampart_positions()):
		var target := world.get_squad(squad.order_target_id)
		if target != null and (squad.def.is_ranged() or target.wall_section == squad.wall_section):
			return false
	siege.dismount(world, squad, squad.team)
	return squad.wall_section >= 0


static func _attacker_walk(world: SimWorld, squad: SimSquad) -> bool:
	if squad.team == 0 or squad.def.flyer or squad.tunnel_open:
		return false
	if world.attacker_controlled and squad.order == SimSquad.Order.NONE:
		return false
	var siege := world.siege
	var wall := siege.fortress
	var west := wall.west_section(squad.assault_lane)
	if world.front != null and world.front.tunnel(world, squad):
		return true
	if squad.wall_section >= 0:
		var section := wall.segment(squad.wall_section)
		if (
			section != null
			and section.captured
			and world.tick >= squad.wall_since + SiegeBattle.EXIT_DELAY
		):
			siege.dismount(world, squad, 0)
		return false
	var destination := Vector2(siege.objective_x, squad.anchor.y)
	if world.assault_player != null:
		destination = StoryAssault.access_goal(world, squad)
		if not destination.is_finite():
			squad.climb_machine = -1
			return false
	elif wall.side(squad.anchor) < 0.0 and (not west or not wall.ring.outside(squad.anchor)):
		return SiegeThreats.storm_keep(world, squad, west)
	var machine := siege.entry_machine(squad, destination)
	if machine == null or wall.segment(machine.target_section).hp == 0:
		squad.climb_machine = -1
		if west:
			return WestAssault.awaiting(world, squad, destination)
		return _await_entry(world, squad, destination)
	var section := wall.segment(machine.target_section)
	var outward := wall.outward(section)
	var entry := wall.face(section, 1, squad.def.radius + 4.0)
	var nearby := absf(squad.anchor.x - wall.center(section).x) < 320.0
	var modules := PackedInt32Array()
	if nearby and wall.ring != null:
		modules = WallPlaces.plan(world, squad, section.index, false)
		if modules.is_empty():
			squad.climb_machine = -1
			return false
	if nearby and _climbing(world, squad, machine, entry, outward):
		return _queue_for_ladder(world, squad, entry, outward)
	if squad.anchor.distance_to(entry) > SiegeBattle.MOUNT_DISTANCE:
		squad.climb_machine = -1
		# Near the wall, approach the entrance even if an enemy on top is attracting the squad.
		if nearby:
			SquadAI.move_for_siege(world, squad, entry, 12.0)
			return true
		return false
	if squad.climb_machine != machine.id:
		squad.climb_machine = machine.id
		squad.climb_at = (
			world.tick + roundi(siege.catalog.number("climb_seconds") * SimWorld.TICK_RATE)
		)
	if world.tick >= squad.climb_at:
		siege.mount(world, squad, section, -1, modules)
		squad.climb_machine = -1
		return false
	squad.mode = SimSquad.Mode.HOLD
	return true


## Another squad of [param squad]'s side is going up [param machine] right now.
static func _climbing(
	world: SimWorld, squad: SimSquad, machine: SiegeMachine, entry: Vector2, outward: Vector2
) -> bool:
	for other in world.allied_squads(squad.team):
		if (
			other != squad
			and other.climb_machine == machine.id
			and other.wall_section < 0
			and not other.routed
			and other.is_alive()
		):
			var own_entry := entry + outward * (other.def.radius - squad.def.radius)
			if other.anchor.distance_squared_to(own_entry) <= SiegeBattle.MOUNT_DISTANCE ** 2:
				return true
	return false


## A queue spot is not a climb reservation. Only the squad actually at the ladder can
## start its timer, and a routed or displaced climber no longer owns the ladder.
static func _queue_for_ladder(
	world: SimWorld, squad: SimSquad, entry: Vector2, outward: Vector2
) -> bool:
	squad.climb_machine = -1
	var spot := world.clamp_to_field(WaitingLine.behind(world, squad, entry, outward.x))
	if squad.anchor.distance_to(spot) > WAIT_SLOT_REACH:
		SquadAI.move_for_siege(world, squad, spot, WAIT_SLOT_REACH * 0.5)
		return true
	squad.mode = SimSquad.Mode.HOLD
	squad.facing = -outward
	return true


## With no way in, follow the nearest working engine or hack the wall; never ignore a sortie.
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
	if CavalryDecoy.ride(world, squad):
		return true  # riders draw the wall's fire instead of waiting
	var wait := Vector2(wall.x + world.db.rules.director.wait_distance, squad.anchor.y)
	var closest := INF
	var at_wall := false
	for machine in siege.machines:
		var gap := absf(machine.pos.y - squad.anchor.y)
		if squad.assault_lane == machine.target_section:
			gap = maxf(0.0, gap - siege.catalog.number("access_spacing") * 0.5)
		if (
			not machine.active()
			or wall.west_section(machine.target_section)
			or wall.segment(machine.target_section).hp == 0
			or gap >= closest
		):
			continue
		if _stalled(world, machine):
			continue
		if machine.profile.mode == &"camp" or EngineAim.shoots(machine):
			# The attackers' own camp is no way onto the wall, and stone-throwers hunt the
			# towers first (EngineAim): waiting for their breach left whole waves idle.
			continue
		closest = gap
		var keep := AssaultDirector.formation_offset(wall, squad)
		var lane_y := wall.segment(machine.target_section).center() + keep.y
		var line_x := wall.x + world.db.rules.director.wait_distance + keep.x
		wait = world.clamp_to_field(Vector2(line_x, lane_y))
		at_wall = _press_breach(world, squad, machine)
		if at_wall:
			var section := wall.segment(machine.target_section)
			wait = wall.face(section, 1, squad.def.radius + 8.0)
		elif machine.profile.mode == &"access" and not squad.def.has_tag(&"cavalry"):
			var section := wall.segment(machine.target_section)
			var landing := wall.face(section, 1, squad.def.radius + 4.0)
			wait = machine.pos + Vector2(ESCORT_GAP + squad.back_extent(), 0.0) + keep
			if wait.x - landing.x < ESCORT_LANDING:
				# The engine is about to land: stand ready at its foot, within climbing reach.
				wait = landing
		elif machine.state == SiegeMachine.State.APPROACH and not squad.def.has_tag(&"cavalry"):
			wait = EngineRoute.shield_spot(siege, machine, squad, keep.y, line_x)
	if closest == INF and not squad.def.has_tag(&"cavalry"):
		# No engine to follow: stand at the wall and hack at it (WallAssault). Field works in
		# the way are walked round or hacked through (FieldWorks). They used to keep the
		# squad at the waiting spot whenever the player had built anything on the field, and
		# whole waves stood and stared (a player's report, 0.18.0).
		var section := SiegeThreats.recover_foot_lane(world, squad)
		var face := wall.face(section, 1, squad.def.radius + 2.0)
		var margin := squad.def.radius
		wait = face
		if squad.siege_detour_lane != section.index:
			# A short masonry seam is not a manoeuvre target. Preserve an attacker's
			# frontage until an observed threat explicitly selects another lane.
			var band := (
				section.band
				if wall.ring == null
				else Vector2(wall.bounds.position.y, wall.bounds.end.y)
			)
			wait.y = clampf(squad.anchor.y, band.x + margin, band.y - margin)
		at_wall = true
	wait = (
		WaitingLine.along_wall(world, squad, wait)
		if at_wall
		else WaitingLine.behind(world, squad, wait)
	)
	wait = world.clamp_to_field(wait)
	if squad.anchor.distance_to(wait) <= WAIT_SLOT_REACH:
		squad.mode = SimSquad.Mode.HOLD
		squad.facing = Vector2.LEFT
		return true
	SquadAI.move_for_siege(world, squad, wait, WAIT_SLOT_REACH * 0.5)
	return true


## [param machine] makes no headway: carried by a crew that fled, or stuck for STALL_TICKS.
static func _stalled(world: SimWorld, machine: SiegeMachine) -> bool:
	if machine.carried():
		var crew := world.get_squad(machine.bearers)
		if crew == null or crew.routed:
			return true
	return (
		machine.state == SiegeMachine.State.APPROACH and world.tick - machine.moved_at > STALL_TICKS
	)


## Infantry hacks the masonry beside a working ram instead of waiting behind it.
static func _press_breach(world: SimWorld, squad: SimSquad, engine: SiegeMachine) -> bool:
	return (
		world.commander != null
		and not squad.def.has_tag(&"cavalry")
		and engine.state == SiegeMachine.State.WORK
		and engine.profile.mode in [&"ram", &"lob", &"ball", &"bolt"]
	)


## A defender squad outside the wall close enough that waiting attackers turn to fight it.
static func _sortie_near(world: SimWorld, squad: SimSquad) -> bool:
	return world.squad_grid.has_unmounted_opponent(
		squad.anchor, SORTIE_REACH, squad.team, world.siege.fortress.x
	)


static func _player_task(world: SimWorld, squad: SimSquad, task: SiegeTask) -> void:
	squad.mode = SimSquad.Mode.HOLD
	var siege := world.siege
	if (
		task.operation == SiegeCommand.Action.ATTACK_ENGINE
		and not SiegeThreats.can_attack_engine(squad)
	):
		siege.tasks.erase(squad.id)
		SiegeThreats.warn_no_engine_attack(siege, squad)
		return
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
	var wall := siege.fortress
	var section := wall.segment(task.target)
	if section == null:
		return true
	var place := Vector2i(task.target, 0)
	if task.operation == SiegeCommand.Action.REPAIR:
		if (
			not siege.needs_repair(section)
			or (section.gate and CampaignSmithy.siege_gate_blocked(world, siege))
		):
			return true
	elif section.hp == 0:
		return true
	else:
		if (
			squad.has_rampart_positions()
			and (squad.wall_section == task.target or task.target in squad.wall_modules)
		):
			return true
		place = WallPlaces.pick(world, squad, task.target)
		if place.x < 0:
			if squad.wall_section >= 0 and not squad.has_rampart_positions():
				siege.dismount(world, squad, 0)
			siege.message("No free wall positions for this squad.")
			return true
		section = wall.segment(place.x)
		if (
			squad.wall_section >= 0
			and (wall.ring != null or wall.walk_joins(squad.wall_section, place.x))
		):
			return WallPlaces.walk(world, squad, section, place.y)
	if squad.wall_section >= 0:
		siege.dismount(world, squad, 0)
		if squad.wall_section >= 0:
			return false
	var rows := 1 if wall.ring != null else siege.works.rampart_rows(section)
	var depth := (rows - 1) * wall.half_width * 2.0
	var point := wall.face(section, 0, depth + squad.def.radius + 4.0)
	if squad.anchor.distance_to(point) > WORK_REACH:
		SquadAI.move_for_siege(world, squad, point, WORK_REACH * 0.6)
		return false
	if task.operation == SiegeCommand.Action.MOUNT:
		if not siege.mount(world, squad, section, place.y):
			siege.message("No free wall positions for this squad.")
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
	var section := siege.fortress.segment(machine.target_section)
	match task.operation:
		SiegeCommand.Action.COUNTERMINE:
			if machine.profile.mode != &"dig":
				return true
			return _countermine(world, squad, task, machine, section)
		SiegeCommand.Action.PUSH:
			if machine.profile.mode != &"access":
				return true
			if not squad.occupies_wall(section.index):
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
	if SiegeThreats.intercept_camp_guard(world, squad, machine):
		return false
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
	var weapon_range := squad.attack_range()
	if not shoot and squad.def.is_ranged():
		weapon_range = UnitAI.BACKUP_REACH
	var reach := weapon_range + squad.def.radius + 12.0
	var west := wall.west_section(machine.target_section)
	var inside := squad.wall_section >= 0 or wall.side(squad.anchor) < 0.0
	var outside := wall.side(machine.pos) > 0.0 and inside
	if west:
		inside = squad.wall_section >= 0 or not wall.ring.outside(squad.anchor)
		outside = machine.pos.x < wall.ring.rear_x and inside
	var way_out := wall.nearest_passage(squad.anchor, machine.pos, squad.def.radius) != null
	var post := EngineAim.wall_post(siege, machine)
	if outside and post != null and not squad.def.has_tag(&"cavalry"):
		var at_foot := (
			absf(machine.pos.x - wall.center(post).x) <= wall.half_width + WALL_STRIKE_REACH
		)
		if shoot or (at_foot and (squad.wall_section >= 0 or not way_out)):
			if not squad.occupies_wall(post.index):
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
	var reach := squad.attack_range() + squad.def.radius + 12.0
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
		var show_attack := machine.active()
		if shoot:
			if not BattleSupplies.pay_shot(world, unit):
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
		if show_attack:
			world.events.append(SimEvent.weapon_at(unit, machine.pos, shoot))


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
	damage = maxi(1, BowSchool.engine_damage(world, unit, damage) * machine.troop_percent / 100)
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
