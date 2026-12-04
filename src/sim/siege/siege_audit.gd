class_name SiegeAudit
extends RefCounted
## Determinism and invariants for the additional state present in a siege.


static func checksum(world: SimWorld) -> int:
	var siege := world.siege
	var data := [
		siege.phase,
		siege.winner,
		siege.assault_end,
		siege.night_end,
		siege.powder_hp,
		siege.powder_heat,
		siege.night_repair_enabled(),
		siege.gate_sealed,
		siege.wall_guard,
		siege.tower_damage,
		siege.tower_reach,
		siege.tower_rate,
		siege.engine_rate,
		siege.quarry_workers,
		siege.keep.checksum(),
		siege.incidents.checksum() if siege.incidents != null else 0,
	]
	for section in siege.fortress.segments:
		data.append(
			[
				section.hp,
				section.level,
				section.leaves_open,
				section.grate_raised,
				section.captured,
				section.heat_until
			]
		)
	for machine in siege.machines:
		data.append(
			[
				machine.id,
				machine.pos,
				machine.hp,
				machine.state,
				machine.target_section,
				machine.ready_at,
				machine.heat_until,
				machine.shots,
				machine.slow_until,
				machine.marked_until,
				machine.march_speed,
				machine.aim_site,
				machine.aim_moves
			]
		)
	for tower: SiegeTower in siege.towers.values():
		data.append(
			[
				tower.section,
				tower.site,
				tower.profile.id,
				tower.hp,
				tower.level,
				tower.branch,
				tower.ready_at,
				tower.heat_until,
				tower.struck_until
			]
		)
	for trap: SiegeTrap in siege.traps.values():
		data.append(
			[trap.section, trap.profile.id, trap.spent, trap.ready_at, trap.heat_until, trap.hp]
		)
	for building in siege.works.buildings:
		data.append(building.to_row())
	if not siege.works.is_empty():
		data.append(siege.works.checksum())
	for shot in siege.shots:
		data.append(
			[
				shot.kind,
				shot.team,
				shot.origin,
				shot.point,
				shot.start_tick,
				shot.hit_tick,
				shot.section,
				shot.target_id,
				shot.damage,
				shot.radius,
				shot.bounces,
				shot.lob,
				shot.arrow,
				shot.effect,
				shot.elevation,
				shot.skewer,
				shot.skewer_from
			]
		)
	for projectile in world.projectiles.active:
		(
			data
			. append(
				[
					projectile.id,
					projectile.origin,
					projectile.target,
					projectile.origin_height,
					projectile.target_height,
					projectile.arc_height,
					projectile.launch_tick,
					projectile.arrive_tick,
				]
			)
		)
	for squad in world.squads:
		data.append(
			[
				squad.wall_section,
				squad.wall_place,
				squad.wall_since,
				squad.climb_machine,
				squad.climb_at
			]
		)
		var task: SiegeTask = siege.tasks.get(squad.id)
		if task != null:
			data.append([squad.id, task.operation, task.target, task.ready_at])
	for unit in world.units:
		data.append([unit.z, unit.slow_until, unit.slow_factor, unit.rampart_slot])
	return hash(data)


static func validate(world: SimWorld) -> PackedStringArray:
	var siege := world.siege
	var wall := siege.fortress
	var problems := PackedStringArray()
	for section in wall.segments:
		if section.hp < 0 or section.hp > section.max_hp or (section.hp == 0 and section.captured):
			problems.append("invalid wall section %d" % section.index)
	for machine in siege.machines:
		if machine.hp < 0 or machine.hp > machine.max_hp or not machine.pos.is_finite():
			problems.append("invalid siege machine %d" % machine.id)
		if machine.hp == 0 and machine.state != SiegeMachine.State.DESTROYED:
			problems.append("engine %d has no hit points" % machine.id)
	for tower: SiegeTower in siege.towers.values():
		if (
			tower.level < 1
			or tower.level > 3
			or tower.hp < 0
			or tower.hp > tower.max_hp(siege.catalog)
			or siege.towers.get(tower.site) != tower
			or wall.section_at(tower.site).index != tower.section
		):
			problems.append("invalid tower in section %d" % tower.section)
	for piece in siege.works.walls:
		if piece.hp <= 0 or piece.hp > piece.max_hp:
			problems.append("invalid field wall %d" % piece.id)
	for tower in siege.works.towers:
		if tower.hp <= 0 or tower.hp > tower.max_hp(siege.catalog) or not tower.on_field():
			problems.append("invalid field tower")
	var positions: Dictionary[Vector2, bool] = {}
	for squad in world.squads:
		if squad.wall_section < -1 or squad.wall_section >= wall.segments.size():
			problems.append("invalid wall assignment for squad %d" % squad.id)
			continue
		if squad.wall_section >= 0 and wall.segments[squad.wall_section].hp == 0:
			problems.append("squad %d on a breached wall" % squad.id)
		var height := wall.height if squad.wall_section >= 0 else 0.0
		for unit in squad.members:
			if unit.rampart_slot.is_finite():
				if unit.pos != unit.rampart_slot or positions.has(unit.rampart_slot):
					problems.append("invalid rampart position for unit %d" % unit.id)
				positions[unit.rampart_slot] = true
			if unit.z != height or unit.slow_factor <= 0.0 or unit.slow_factor > 1.0:
				problems.append("invalid elevation or speed status for unit %d" % unit.id)
	for shot in siege.shots:
		if shot.hit_tick <= world.tick or not shot.point.is_finite():
			problems.append("invalid siege shot")
	return problems
