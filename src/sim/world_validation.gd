class_name WorldValidation
extends RefCounted
## Inspect live simulation state without changing it.


static func check(world: SimWorld) -> PackedStringArray:
	var problems := PackedStringArray()
	if world.grid.size() != world.units.size():
		problems.append("grid has %d units, world has %d" % [world.grid.size(), world.units.size()])
	if world.squad_grid.size() != world.squads.size():
		problems.append(
			(
				"squad grid has %d squads, world has %d"
				% [world.squad_grid.size(), world.squads.size()]
			)
		)
	var field := world.bounds.grow(0.5)
	for unit in world.units:
		if not unit.is_alive():
			problems.append("dead unit %d still in world" % unit.id)
		if unit.hp <= 0 or unit.hp > unit.max_hp:
			problems.append("unit %d hp %d outside 1..%d" % [unit.id, unit.hp, unit.max_hp])
		if not unit.pos.is_finite() or not field.has_point(unit.pos):
			problems.append("unit %d bad position %s" % [unit.id, unit.pos])
		if unit.cooldown_ticks < 0 or unit.engaged_ticks < 0:
			problems.append("unit %d negative timer" % unit.id)
		var squad := world.get_squad(unit.squad_id)
		if squad == null or squad.members.find(unit) != unit.slot_index:
			problems.append(
				"unit %d not in slot %d of squad %d" % [unit.id, unit.slot_index, unit.squad_id]
			)
	for squad in world.squads:
		if not squad.is_alive():
			problems.append("empty squad %d kept" % squad.id)
		if not squad.anchor.is_finite() or not is_equal_approx(squad.facing.length(), 1.0):
			problems.append("squad %d bad anchor/facing" % squad.id)
		if not squad.formation_cache_valid():
			problems.append("squad %d stale formation cache" % squad.id)
		if not squad.tactics_are_valid():
			problems.append("squad %d invalid stance, fire mode or formation" % squad.id)
		if not squad.order_is_valid():
			problems.append("squad %d invalid active order" % squad.id)
		for queued in squad.order_queue:
			if not queued.is_valid():
				problems.append("squad %d invalid queued order" % squad.id)
	for projectile in world.projectiles.active:
		if projectile.arrive_tick <= world.tick or projectile.shooter_def == null:
			problems.append("projectile %d stale or broken" % projectile.id)
	if (
		world.projectiles.active.size() + world.projectiles.free_count()
		!= world.projectiles.total_created
	):
		problems.append("projectile pool leaked")
	if world.siege != null:
		problems.append_array(SiegeAudit.validate(world))
	return problems
