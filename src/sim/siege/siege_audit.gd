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
	if siege.castle_events != null:
		data.append(siege.castle_events.checksum())
	if siege.corners != null:
		data.append(siege.corners.checksum())
	if siege.ring_turrets != null:
		data.append(siege.ring_turrets.checksum())
	if siege.fortress.west_field:
		data.append(siege.fortress.bounds)
		if world.commander != null:
			data.append([world.commander.west_budget, world.commander.west_spent])
	if siege.west_support_v2:
		data.append(SiegeBattle.WEST_SUPPORT_V2)
	if siege.crown_reserves_left >= 0:
		data.append([EnemyNecronomicon.LIMIT_V1, siege.crown_reserves_left])
	var fire := siege.danger.fire_checksum()
	if fire != 0:
		data.append(fire)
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
		if section.dismantled:
			data.append(["dismantled", section.index])
		if section.tower_profile != &"":
			data.append(section.tower_profile)
	if siege.fortress.ring != null:
		for piece in siege.fortress.ring.pieces:
			data.append(
				[piece.hp, piece.leaves_open, piece.grate_raised, piece.captured, piece.heat_until]
			)
			if piece.dismantled:
				data.append(["dismantled", piece.index])
			if piece.level > 1:
				data.append(piece.level)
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
		if tower.aim != 0:
			data.append(tower.aim)
	for trap: SiegeTrap in siege.traps.values():
		data.append(
			[trap.section, trap.profile.id, trap.spent, trap.ready_at, trap.heat_until, trap.hp]
		)
	for building in siege.works.buildings:
		data.append(building.to_row())
	if not siege.works.is_empty() or not siege.works.towers.is_empty():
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
		if not squad.wall_modules.is_empty():
			data.append(squad.wall_modules)
		if squad.shares_wall_slots:
			data.append("shared_ranged_wall_slots")
		if not squad.wall_walk_path.is_empty():
			data.append([squad.wall_walk_path, squad.wall_walk_target, squad.wall_walk_end])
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
		var place := WallTowerWorks.section_for(siege.fortress, tower.site)
		if (
			tower.level < 1
			or tower.level > 3
			or tower.hp < 0
			or tower.hp > tower.max_hp(siege.catalog)
			or siege.towers.get(tower.site) != tower
			or place == null
			or place.index != tower.section
		):
			problems.append("invalid tower in section %d" % tower.section)
	for piece in siege.works.walls:
		if piece.hp <= 0 or piece.hp > piece.max_hp:
			problems.append("invalid field wall %d" % piece.id)
	for tower in siege.works.towers:
		if tower.hp < 0 or tower.hp > tower.max_hp(siege.catalog) or not tower.on_field():
			problems.append("invalid field tower")
	var positions: Dictionary[Vector2, bool] = {}
	var reserved: Dictionary[int, bool] = {}
	var shared: Dictionary[int, bool] = {}
	for squad in world.squads:
		var primary := wall.segment(squad.wall_section)
		if squad.wall_section < -1 or (squad.wall_section >= 0 and primary == null):
			problems.append("invalid wall assignment for squad %d" % squad.id)
			continue
		if primary != null and primary.hp == 0:
			problems.append("squad %d on a breached wall" % squad.id)
		if not _valid_reservation(wall, squad, reserved, shared):
			problems.append("invalid wall modules for squad %d" % squad.id)
		var height := wall.deck_height(squad.wall_section) if squad.wall_section >= 0 else 0.0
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


static func _valid_reservation(
	wall: SiegeFortress,
	squad: SimSquad,
	taken: Dictionary[int, bool],
	shared: Dictionary[int, bool]
) -> bool:
	var modules := squad.wall_modules
	if wall.ring == null or squad.wall_section < 0:
		return modules.is_empty()
	if (
		modules.size() < (1 if squad.shares_wall_slots else 2)
		or modules[0] != squad.wall_section
		or modules.size() * WallPlaces.MODULE_POSITIONS < squad.members.size()
	):
		return false
	var ordered := Array(modules)
	ordered.sort()
	var primary := wall.segment(squad.wall_section)
	for i in ordered.size():
		var id: int = ordered[i]
		var section := wall.segment(id)
		if (
			not wall.same_run(primary, section)
			or section.hp <= 0
			or section.gate
			or section.tower_profile != &""
			or taken.has(id)
			or (not squad.shares_wall_slots and shared.has(id))
			or (
				not squad.shares_wall_slots
				and i > 0
				and DataConvert.to_int(ordered[i - 1]) != id - 1
			)
		):
			return false
	if squad.shares_wall_slots and squad.wall_walk_path.is_empty():
		return _valid_shared_seats(wall, squad, shared)
	if squad.wall_walk_path.is_empty():
		for id in modules:
			taken[id] = true
		return true
	if not squad.wall_walk_path.has(squad.wall_walk_target) or not squad.wall_walk_end.is_finite():
		return false
	for i in squad.wall_walk_path.size():
		var id := squad.wall_walk_path[i]
		var section := wall.segment(id)
		if (
			not wall.same_run(primary, section)
			or not WallPlaces.eligible(section)
			or taken.has(id)
			or shared.has(id)
			or (i > 0 and squad.wall_walk_path[i - 1] != id - 1)
		):
			return false
		taken[id] = true
	return true


static func _valid_shared_seats(
	wall: SiegeFortress, squad: SimSquad, shared: Dictionary[int, bool]
) -> bool:
	if not RangedWallSlots.eligible(squad.def):
		return false
	var seats: Dictionary[Vector2, bool] = {}
	for id in squad.wall_modules:
		shared[id] = true
		for i in WallPlaces.MODULE_POSITIONS:
			seats[WallPlaces.module_slot(wall, wall.segment(id), i)] = true
	for member in squad.members:
		if not seats.has(member.rampart_slot):
			return false
	return true
