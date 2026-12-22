class_name RangedWallSlots
extends RefCounted
## Defender shooters reserve soldier places, not whole pieces of masonry.
## A frontage is two consecutive two-file modules; its four forward sites fill first.

const FULL: int = (1 << WallPlaces.MODULE_POSITIONS) - 1


static func eligible(def: UnitDef) -> bool:
	return def != null and def.is_ranged() and def.has_tag(&"infantry") and not def.flyer


static func applies(world: SimWorld, squad: SimSquad) -> bool:
	return (
		world.siege.shared_ranged_wall_slots
		and squad.team == 0
		and world.siege.fortress.ring != null
		and eligible(squad.def)
		and WallPlaces.can_garrison(squad)
	)


## Whether [param task] sends shooters to shared places instead of whole modules.
static func takes(world: SimWorld, squad: SimSquad, task: SiegeTask) -> bool:
	return task.operation == SiegeCommand.Action.MOUNT and applies(world, squad)


static func reserve(mask: Dictionary[int, int], seats: PackedInt32Array) -> void:
	for seat in seats:
		var module := module_of(seat)
		mask[module] = mask.get(module, 0) | (1 << (seat % WallPlaces.MODULE_POSITIONS))


static func release(mask: Dictionary[int, int], seats: PackedInt32Array) -> void:
	for seat in seats:
		var module := module_of(seat)
		var held: int = mask.get(module, 0)
		var left := held & ~(1 << (seat % WallPlaces.MODULE_POSITIONS))
		if left == 0:
			mask.erase(module)
		else:
			mask[module] = left


static func module_of(seat: int) -> int:
	return seat / WallPlaces.MODULE_POSITIONS


static func modules_of(seats: PackedInt32Array) -> PackedInt32Array:
	var modules := PackedInt32Array()
	for seat in seats:
		var id := module_of(seat)
		if not modules.has(id):
			modules.append(id)
	return modules


static func position(wall: SiegeFortress, seat: int) -> Vector2:
	return WallPlaces.module_slot(
		wall, wall.segment(module_of(seat)), seat % WallPlaces.MODULE_POSITIONS
	)


static func world_reservations(world: SimWorld, squad: SimSquad) -> Dictionary[int, int]:
	var mask: Dictionary[int, int] = {}
	var wall := world.siege.fortress
	for other in world.squads:
		if other == squad or not other.is_alive() or other.wall_section < 0:
			continue
		if other.shares_wall_slots and other.wall_walk_path.is_empty():
			for id in other.wall_modules:
				for i in WallPlaces.MODULE_POSITIONS:
					var seat := id * WallPlaces.MODULE_POSITIONS + i
					var point := position(wall, seat)
					if other.members.any(func(u: SimUnit) -> bool: return u.rampart_slot == point):
						mask[id] = mask.get(id, 0) | (1 << i)
			continue
		mask[other.wall_section] = FULL
		for id in other.wall_modules:
			mask[id] = FULL
		for id in other.wall_walk_path:
			mask[id] = FULL
	return mask


static func live_plan(world: SimWorld, squad: SimSquad, wanted: int) -> PackedInt32Array:
	return plan(
		world.siege.fortress, wanted, squad.members.size(), world_reservations(world, squad)
	)


static func plan(
	wall: SiegeFortress, wanted: int, count: int, mask: Dictionary[int, int], nearby := true
) -> PackedInt32Array:
	var requested := wall.segment(wanted)
	if wall.ring == null or not WallPlaces.eligible(requested) or count <= 0:
		return []
	var origin := _run_start(wall, requested)
	var left := wanted
	var right := wanted
	while _contiguous(wall, requested, left - 1):
		left -= 1
	while _contiguous(wall, requested, right + 1):
		right += 1
	var home := (wanted - origin) / 2
	var starts := (right - origin) / 2 - (left - origin) / 2 + 1
	var seats := PackedInt32Array()
	for turn in 2 * starts if nearby else 1:
		var group := home + (turn + 1) / 2 * (1 if turn % 2 == 1 else -1)
		var first := origin + group * 2
		var files: Array[int] = [first, first + 1]
		if turn == 0 and wanted == first + 1:
			files.reverse()
		for rank in 2:
			for id in files:
				if id < left or id > right:
					continue
				for file in WallPlaces.MODULE_FILES:
					var seat := (
						id * WallPlaces.MODULE_POSITIONS + rank * WallPlaces.MODULE_FILES + file
					)
					if _free(wall, seat, mask):
						seats.append(seat)
						if seats.size() == count:
							return seats
	return []


static func valid(wall: SiegeFortress, seats: PackedInt32Array, mask: Dictionary[int, int]) -> bool:
	if wall.ring == null or seats.is_empty():
		return false
	var first := wall.segment(module_of(seats[0]))
	var used: Dictionary[int, bool] = {}
	for seat in seats:
		if (
			seat < 0
			or used.has(seat)
			or not _contiguous(wall, first, module_of(seat))
			or not _free(wall, seat, mask)
		):
			return false
		used[seat] = true
	for id in range(seats_min(seats), seats_max(seats) + 1):
		if not _contiguous(wall, first, id):
			return false
	return true


static func seats_min(seats: PackedInt32Array) -> int:
	var id := module_of(seats[0])
	for seat in seats:
		id = mini(id, module_of(seat))
	return id


static func seats_max(seats: PackedInt32Array) -> int:
	var id := module_of(seats[0])
	for seat in seats:
		id = maxi(id, module_of(seat))
	return id


static func _free(wall: SiegeFortress, seat: int, mask: Dictionary[int, int]) -> bool:
	var id := module_of(seat)
	if mask.get(id, 0) & (1 << (seat % WallPlaces.MODULE_POSITIONS)):
		return false
	var piece := wall.segment(id)
	var point := position(wall, seat)
	for used in mask:
		var other := wall.segment(used)
		if other == null or wall.same_run(piece, other):
			continue
		for i in WallPlaces.MODULE_POSITIONS:
			if (
				mask[used] & (1 << i)
				and (
					point.distance_to(WallPlaces.module_slot(wall, other, i))
					< WallPlaces.CORNER_CLEARANCE
				)
			):
				return false
	return true


static func _contiguous(wall: SiegeFortress, from: SiegeSegment, id: int) -> bool:
	var to := wall.segment(id)
	if not WallPlaces.eligible(to) or not wall.same_run(from, to):
		return false
	return is_zero_approx((wall.center(from) - wall.center(to)).dot(wall.outward(from)))


static func _run_start(wall: SiegeFortress, section: SiegeSegment) -> int:
	var front := wall.segments.size()
	if section.index < front:
		return 0
	var run := wall.ring.run_of(section)
	if run == SiegeRing.TOP:
		return front
	return front + wall.ring.side_pieces + (front if run == SiegeRing.BOTTOM else 0)
