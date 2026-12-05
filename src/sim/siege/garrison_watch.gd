class_name GarrisonWatch
extends RefCounted
## The garrison's own answer to siege engines, so the strong tools of SiegeOrders (push a
## ladder off, set a wooden engine alight, countermine) do not need a click every time.
## It acts for defender squads that hold (stance defensive or hold ground) and have no order
## or siege task of the player's; aggressive squads chase the enemy instead. It never moves a
## squad off its post for a push or a fire: only engines already at work in reach count.
## Sappers are the exception: they walk to dig against a mine close by.
## Timing comes from the "troops" section of data/rules.json.


## Acts for [param squad] if an engine calls for it. True when it gave the squad a siege task
## (a countermine), which SiegeOrders then runs as if the player had ordered it.
static func respond(world: SimWorld, squad: SimSquad) -> bool:
	var troops := world.db.rules.troops
	if (world.tick + squad.id) % troops.response_ticks != 0 or not watching(world, squad):
		return false
	var siege := world.siege
	for machine in siege.machines:
		if _push(world, squad, machine):
			squad.engine_ready = world.tick + troops.push_cooldown_ticks
			return false
	if troops.auto_ignite != 0:
		for machine in siege.machines:
			if _ignite(world, squad, machine):
				squad.engine_ready = world.tick + troops.ignite_cooldown_ticks
				return false
	return _countermine(world, squad)


## Whether [param squad] answers engines on its own right now.
static func watching(world: SimWorld, squad: SimSquad) -> bool:
	return (
		(not world.attacker_controlled or world.assault_player != null)
		and squad.team == 0
		and not squad.routed
		and squad.stance != SimSquad.Stance.AGGRESSIVE
		and squad.order == SimSquad.Order.NONE
		and squad.order_queue.is_empty()
		and squad.engine_ready <= world.tick
		and not world.siege.tasks.has(squad.id)
	)


## Tick the access engine [param machine] landed at the wall (SiegeWarfare sets its next work
## tick one period after landing and never moves it while the engine stands there).
static func landed_at(machine: SiegeMachine) -> int:
	return machine.ready_at - machine.profile.period


## Whether [param squad] stands where it can throw [param machine] off the wall.
static func can_push(squad: SimSquad, machine: SiegeMachine) -> bool:
	return (
		not squad.def.has_tag(&"cavalry")
		and squad.wall_section >= 0
		and machine.profile.mode == &"access"
		and machine.state == SiegeMachine.State.ACCESS
		and squad.occupies_wall(machine.target_section)
	)


static func _push(world: SimWorld, squad: SimSquad, machine: SiegeMachine) -> bool:
	if (
		not can_push(squad, machine)
		or landed_at(machine) + world.db.rules.troops.push_delay_ticks > world.tick
	):
		return false
	var section := world.siege.fortress.segments[machine.target_section]
	SiegeOrders.push_off(world.siege, machine, section)
	return true


static func _ignite(world: SimWorld, squad: SimSquad, machine: SiegeMachine) -> bool:
	var at_work := (
		machine.state == SiegeMachine.State.WORK or machine.state == SiegeMachine.State.ACCESS
	)
	# A ladder the squad itself will push off is not worth a firebrand.
	if (
		not at_work
		or can_push(squad, machine)
		or not machine.profile.wood
		or machine.heat_until > world.tick
		or not SiegeOrders.in_reach(world, squad, machine.pos, SiegeOrders.FIRE_REACH)
	):
		return false
	SiegeHazards.ignite_engine(world, world.siege, machine)
	return true


static func _countermine(world: SimWorld, squad: SimSquad) -> bool:
	if not squad.def.has_tag(&"sapper"):
		return false
	var wall := world.siege.fortress
	var reach := world.db.rules.troops.countermine_range
	for machine in world.siege.machines:
		if machine.profile.mode != &"dig" or machine.state != SiegeMachine.State.WORK:
			continue
		var face := wall.face(wall.segments[machine.target_section], 0, squad.def.radius + 4.0)
		if squad.anchor.distance_to(face) <= reach:
			world.siege.tasks[squad.id] = SiegeTask.new(SiegeCommand.Action.COUNTERMINE, machine.id)
			return true
	return false
