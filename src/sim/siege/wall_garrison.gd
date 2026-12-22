class_name WallGarrison
extends RefCounted
## Moves formations between the courtyard and reserved modules of the original ring.


static func mount(
	world: SimWorld,
	siege: SiegeBattle,
	squad: SimSquad,
	section: SiegeSegment,
	place: int,
	modules_hint: PackedInt32Array
) -> bool:
	if section == null or section.hp <= 0 or section.tower_profile != &"":
		return false
	var mounted := (
		_mount_legacy(world, siege, squad, section, place)
		if siege.fortress.ring == null
		else _mount_ring(world, siege, squad, section, modules_hint)
	)
	if mounted and world.army_balance:
		squad.rampart_reach = siege.catalog.number("wall_shooter_reach")
	return mounted


static func _mount_ring(
	world: SimWorld,
	siege: SiegeBattle,
	squad: SimSquad,
	section: SiegeSegment,
	modules_hint: PackedInt32Array
) -> bool:
	if not WallPlaces.can_garrison(squad):
		return false
	var chosen := modules_hint
	if chosen.is_empty():
		chosen = WallPlaces.plan(world, squad, section.index, false)
	if chosen.is_empty() or chosen[0] != section.index:
		return false
	if not WallPlaces.valid_modules(
		siege.fortress,
		chosen,
		squad.members.size(),
		WallPlaces.reservations(world, squad),
		section.captured
	):
		return false
	var slots := WallPlaces.positions(siege, chosen, squad.members.size())
	_deploy_ring(world, siege, squad, section, chosen, slots)
	return true


## Takes the planned shared [param seats], or an ordinary place when there are none.
static func mount_planned(
	world: SimWorld, squad: SimSquad, section: SiegeSegment, seats: PackedInt32Array, place: int
) -> bool:
	if seats.is_empty():
		return world.siege.mount(world, squad, section, place)
	return mount_shared(world, squad, section, seats)


static func mount_shared(
	world: SimWorld,
	squad: SimSquad,
	section: SiegeSegment,
	requested := PackedInt32Array(),
	compact := false
) -> bool:
	if not RangedWallSlots.applies(world, squad) or section == null:
		return false
	var siege := world.siege
	var wall := siege.fortress
	var occupied := RangedWallSlots.world_reservations(world, squad)
	var seats := requested.slice(0, squad.members.size())
	if seats.size() != squad.members.size() or not RangedWallSlots.valid(wall, seats, occupied):
		seats = RangedWallSlots.plan(
			wall, section.index, squad.members.size(), occupied, not compact
		)
	if seats.is_empty():
		return false
	var modules := RangedWallSlots.modules_from(seats, section.index)
	var positions := PackedVector2Array()
	for seat in seats:
		positions.append(RangedWallSlots.position(wall, seat))
	_deploy_ring(world, siege, squad, wall.segment(modules[0]), modules, positions)
	squad.shares_wall_slots = true
	if world.army_balance:
		squad.rampart_reach = siege.catalog.number("wall_shooter_reach")
	return true


static func _deploy_ring(
	world: SimWorld,
	siege: SiegeBattle,
	squad: SimSquad,
	section: SiegeSegment,
	chosen: PackedInt32Array,
	slots: PackedVector2Array
) -> void:
	WallPlaces.cancel_walk(squad)
	squad.shares_wall_slots = false
	squad.wall_modules = chosen.duplicate()
	squad.wall_section = section.index
	squad.wall_place = 0
	squad.wall_since = world.tick
	squad.finish_order()
	squad.order_queue.clear()
	var outward := siege.fortress.outward(section)
	squad.facing = outward if squad.team == 0 else -outward
	squad.file_cap = WallPlaces.MODULE_POSITIONS
	squad.spacing_cap = squad.def.radius * siege.catalog.number("wall_spacing")
	var middle := Vector2.ZERO
	for i in slots.size():
		middle += slots[i]
	squad.anchor = middle / slots.size()
	squad.prev_anchor = squad.anchor
	squad.refresh_formation()
	var deck := siege.fortress.deck_height(section.index)
	for member in squad.members:
		member.z = deck
		member.rampart_slot = slots[member.slot_index]
		siege._relocate(world, member, member.rampart_slot)


static func _mount_legacy(
	world: SimWorld, siege: SiegeBattle, squad: SimSquad, section: SiegeSegment, place: int
) -> bool:
	var fortress := siege.fortress
	if section.hp <= 0 or section.tower_profile != &"":
		return false
	if place < 0:
		place = WallPlaces.pick(world, squad, section.index, false).y
	if place < 0:
		return false
	var slots := PackedVector2Array()
	if squad.team == 0:
		slots = siege.works.free_rampart_slots(world, squad, section, place)
		if slots.size() < squad.members.size():
			return false
	squad.wall_section = section.index
	squad.wall_place = place
	squad.wall_since = world.tick
	squad.finish_order()
	squad.order_queue.clear()
	# Defenders look out over the wall, climbers in: the western curtain faces west.
	var outside := -1.0 if siege.fortress.outward(section).x < 0.0 else 1.0
	squad.facing = Vector2(outside if squad.team == 0 else -outside, 0.0)
	squad.spacing_cap = squad.def.radius * siege.catalog.number("wall_spacing")
	squad.file_cap = squad.files_along(WallPlaces.length(siege, section))
	squad.anchor = WallPlaces.stand(siege, squad, section, place)
	if not slots.is_empty():
		var center := Vector2.ZERO
		for index in squad.members.size():
			center += slots[index]
		squad.anchor = center / squad.members.size()
	squad.prev_anchor = squad.anchor
	squad.refresh_formation()
	for member in squad.members:
		member.z = fortress.height
		if not slots.is_empty():
			member.rampart_slot = slots[member.slot_index]
			siege._relocate(world, member, member.rampart_slot)
			continue
		siege._relocate(
			world,
			member,
			fortress.walk_step(
				section.index, squad.slot_position(member.slot_index), member.def.radius
			)
		)

	return true


## Where a squad climbs to [param section] from and lands coming down: at the wall's inner foot,
## and at a corner of the castle clear of the other wall that meets it there.
static func foot(wall: SiegeFortress, section: SiegeSegment, padding: float) -> Vector2:
	var at := wall.face(section, 0, padding)
	var ring := wall.ring
	if ring == null or section.index >= FieldRamparts.BASE:
		return at
	var margin := wall.half_width + padding
	at.x = clampf(at.x, ring.rear_x + margin, wall.x - margin)
	var ground := ring.ground_band(at.x)
	at.y = clampf(at.y, ground.x + padding, ground.y - padding)
	return at


static func dismount(world: SimWorld, siege: SiegeBattle, squad: SimSquad, side_team: int) -> void:
	var wall := siege.fortress
	var index := squad.wall_section
	var section := wall.segment(index)
	if section == null:
		return
	var previous := squad.wall_modules
	var shared := squad.shares_wall_slots
	var old_files := squad.file_cap
	var old_spacing := squad.spacing_cap
	squad.wall_section = -1
	squad.shares_wall_slots = false
	squad.wall_modules = PackedInt32Array()
	squad.file_cap = 0
	squad.spacing_cap = 0.0
	squad.refresh_formation()
	var padding := squad.back_extent() + 18.0
	if side_team == 0 and index < wall.segments.size():
		# Attached earthworks still occupy the landing even if the front has fallen.
		for row in range(1, FieldWorks.RAMPART_ROWS + 1):
			if siege.works.wall_at(siege.works.attached_center(section, row)) != null:
				padding = squad.back_extent() + 18.0 + row * wall.half_width * 2.0
	var preferred := (
		foot(wall, section, padding) if side_team == 0 else wall.face(section, side_team, padding)
	)
	if side_team == 0 and DefenderGround.place(world, squad, preferred):
		WallPlaces.cancel_walk(squad)
		return
	var held := previous if squad.wall_walk_path.is_empty() else squad.wall_walk_path
	if side_team == 0 and _holdable(wall, section, held):
		squad.wall_section = index
		squad.shares_wall_slots = shared
		squad.wall_modules = previous
		squad.file_cap = old_files
		squad.spacing_cap = old_spacing
		squad.refresh_formation()
		return
	WallPlaces.cancel_walk(squad)
	DefenderGround.land(world, squad, preferred)


static func _holdable(
	wall: SiegeFortress, primary: SiegeSegment, modules: PackedInt32Array
) -> bool:
	if primary.hp <= 0:
		return false
	for id in modules:
		var section := wall.segment(id)
		if section == null or section.hp <= 0:
			return false
	return true


## Field wall [param wall] falls and is cleared away. Its own garrison (FieldRamparts) falls
## with it; on a straight keep wall, a fallen attached piece takes the places of every row
## behind it.
static func tear_down(world: SimWorld, siege: SiegeBattle, wall: FieldWall) -> void:
	var works := siege.works
	var fortress := siege.fortress
	var section := works.attached_section(wall.center, wall.across)
	if fortress.field_walks != null:
		for k in FieldRamparts.MODULES:
			var module := fortress.segment(FieldRamparts.first_module(wall) + k)
			if module != null:
				drop_at_breach(world, siege, module)
	works.walls.erase(wall)
	works.revision += 1
	if section == null or fortress.ring != null:
		return
	var limit := works.rampart_slot(section, works.rampart_capacity(section) - 1).x
	for squad in world.squads:
		if squad.team != 0 or squad.wall_section != section.index:
			continue
		if squad.members.any(func(unit: SimUnit) -> bool: return unit.rampart_slot.x < limit):
			siege.dismount(world, squad, 0)


static func drop_at_breach(world: SimWorld, siege: SiegeBattle, section: SiegeSegment) -> void:
	for squad in world.squads:
		if not squad.occupies_wall(section.index) and not squad.wall_walk_path.has(section.index):
			continue
		var on_breach := squad.occupies_wall(section.index)
		if not squad.wall_walk_path.is_empty():
			on_breach = squad.members.any(
				func(member: SimUnit) -> bool:
					return WallPlaces.within_module(siege.fortress, section, member.pos)
			)
		siege.dismount(world, squad, squad.team)
		if not on_breach:
			continue
		for member in squad.members:
			Combat.apply_damage(
				world, member, maxi(1, member.max_hp / 6), siege.fortress.center(section)
			)


static func capture(world: SimWorld, siege: SiegeBattle) -> void:
	var wall := siege.fortress
	var total := wall.segments.size()
	if wall.ring != null:
		total += wall.ring.pieces.size()
	var occupied := PackedByteArray()
	occupied.resize(total)
	for squad in world.squads:
		if squad.wall_section < 0 or not squad.is_alive() or squad.team not in [0, 1]:
			continue
		if FieldRamparts.is_field(squad.wall_section):
			continue  # the defenders' own field walls are never taken
		if squad.wall_modules.is_empty():
			occupied[squad.wall_section] |= 1 << squad.team
		else:
			for id in squad.wall_modules:
				occupied[id] |= 1 << squad.team
	for id in total:
		var section := wall.segment(id)
		var status := occupied[id]
		if section.hp == 0 or status == 0 or status == 3:
			continue
		var red := status == 2
		if section.captured != red:
			section.captured = red
			siege.message(
				"%s: %s", [WallNames.of(siege.fortress, id), "captured" if red else "retaken"]
			)
