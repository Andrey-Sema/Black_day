class_name SiegeOrders
extends RefCounted
## Engineering and access tasks are evaluated on fixed ticks alongside ordinary squad orders.

const WORK_REACH: float = 45.0
const FIRE_REACH: float = 195.0
const ARROW_TRAVEL: float = 420.0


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
	if task != null:
		_player_task(world, squad, task)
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
	if squad.team == 0 or squad.def.has_tag(&"flyer") or squad.tunnel_open:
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
		return false
	var destination := Vector2(siege.objective_x, squad.anchor.y)
	var machine := siege.entry_machine(squad, destination)
	if machine == null or wall.segments[machine.target_section].hp == 0:
		squad.climb_machine = -1
		return false
	var section := wall.segments[machine.target_section]
	var entry := wall.face(section, 1, squad.def.radius + 4.0)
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
				machine.damage(machine.hp)
				siege.message("Access pushed away at section %d" % (section.index + 1))
				return true
			return false
		SiegeCommand.Action.IGNITE_ENGINE:
			if not machine.profile.wood:
				return true
			if not _approach(world, squad, machine.pos, FIRE_REACH):
				return false
			SiegeHazards.ignite_engine(world, siege, machine)
			return true
	_hit_engine(world, squad, machine)
	return not machine.active()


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
			machine.damage(machine.hp)
			siege.message("Countermine cleared section %d" % (section.index + 1))
			return true
	return false


static func _hit_engine(world: SimWorld, squad: SimSquad, machine: SiegeMachine) -> void:
	var siege := world.siege
	var shoot := squad.def.is_ranged() and squad.fire_mode != SimSquad.FireMode.HOLD_FIRE
	var weapon_range := squad.def.attack_range
	if not shoot and squad.def.is_ranged():
		weapon_range = UnitAI.BACKUP_REACH
	var reach := weapon_range + squad.def.radius + 12.0
	if not shoot and squad.wall_section >= 0:
		siege.dismount(world, squad, 0)
	if not _approach(world, squad, machine.pos, reach * 0.9):
		return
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
			machine.damage(damage)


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
	var shot := SiegeShot.new(
		SiegeShot.Target.MACHINE, 0, unit.pos, machine.pos, world.tick, delay, unit.def.damage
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
	var wall := siege.fortress
	var elevation := wall.height if squad.wall_section >= 0 else 0.0
	if (
		squad.anchor.distance_to(target) <= reach
		and not wall.blocks_line(squad.anchor, target, elevation)
	):
		return true
	if squad.wall_section >= 0:
		siege.dismount(world, squad, 0)
	SquadAI.move_for_siege(world, squad, target, reach * 0.7)
	return false
