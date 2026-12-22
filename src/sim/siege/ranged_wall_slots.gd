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


## The modules of [param seats], the one nearest to [param wanted] first: the squad's section.
static func modules_from(seats: PackedInt32Array, wanted: int) -> PackedInt32Array:
	var modules := modules_of(seats)
	if modules.is_empty():
		return modules
	var best := 0
	for i in modules.size():
		if absi(modules[i] - wanted) < absi(modules[best] - wanted):
			best = i
	var primary := modules[best]
	modules.remove_at(best)
	modules.insert(0, primary)
	return modules


## The section of a squad on [param seats], or -1 without any.
static func section_of(seats: PackedInt32Array, wanted: int) -> int:
	return -1 if seats.is_empty() else modules_from(seats, wanted)[0]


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


## The module mounted shooters walk to along the wall; -1 when they have to share places
## beside other shooters, which means coming down first.
static func walk_target(world: SimWorld, squad: SimSquad, wanted: int) -> int:
	if squad.wall_section < 0:
		return -1
	var target := WallPlaces.pick(world, squad, wanted).x
	if target < 0 or not squad.occupies_wall(target) or target == wanted:
		return target
	return target if world_reservations(world, squad).get(wanted, 0) == FULL else -1


static func live_plan(world: SimWorld, squad: SimSquad, wanted: int) -> PackedInt32Array:
	return plan(
		world.siege.fortress, wanted, squad.members.size(), world_reservations(world, squad)
	)


## A squad shares only the section it was sent to: a free frontage there comes first, then
## places beside the shooters already on it, then the nearest free frontage of the same side
## (as for any squad, also from a gate or a tower), and only on a full side other gaps.
static func plan(
	wall: SiegeFortress, wanted: int, count: int, mask: Dictionary[int, int], nearby := true
) -> PackedInt32Array:
	var requested := wall.segment(wanted)
	if wall.ring == null or requested == null or count <= 0:
		return []
	var held: int = mask.get(wanted, 0)
	var modules := WallPlaces.plan_modules(wall, wanted, count, blocked(mask), false)
	if modules.is_empty() and (not nearby or (held > 0 and held < FULL)):
		var seats := fill(wall, wanted, count, mask, nearby)
		if not seats.is_empty() or not nearby:
			return seats
	if modules.is_empty():
		modules = WallPlaces.plan_modules(wall, wanted, count, blocked(mask))
	if not modules.is_empty():
		return frontage(modules, count)
	for turn in 2 * (wall.segments.size() + wall.ring.pieces.size()):
		var id := wanted + (turn + 1) / 2 * (1 if turn % 2 == 1 else -1)
		if wall.same_run(requested, wall.segment(id)):
			var seats := fill(wall, id, count, mask)
			if not seats.is_empty():
				return seats
	return []


## Free places from [param wanted] outwards along one unbroken stretch, straight or round.
static func fill(
	wall: SiegeFortress, wanted: int, count: int, mask: Dictionary[int, int], nearby := true
) -> PackedInt32Array:
	var requested := wall.segment(wanted)
	if wall.ring == null or not WallPlaces.eligible(requested) or count <= 0:
		return []
	var origin := _run_start(wall, requested)
	var left := wanted
	var right := wanted
	while _joins(wall, requested, left - 1):
		left -= 1
	while _joins(wall, requested, right + 1):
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
				if id < left or id > right or wall.segment(id).closed:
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


## An empty frontage: the places any squad would take (WallPlaces.positions), so a battle
## where nobody shares stays as it was. Crowding a small squad at the parapet loses more men.
static func frontage(modules: PackedInt32Array, count: int) -> PackedInt32Array:
	var seats := PackedInt32Array()
	var ordered := modules.duplicate()
	ordered.sort()
	for index in ordered.size():
		var used := count / ordered.size() + int(index < count % ordered.size())
		for i in used:
			var place := 3 if used == 2 and i == 1 else i
			seats.append(ordered[index] * WallPlaces.MODULE_POSITIONS + place)
	return seats


## Modules with at least one held place.
static func blocked(mask: Dictionary[int, int]) -> Dictionary[int, bool]:
	var result: Dictionary[int, bool] = {}
	for id in mask:
		result[id] = true
	return result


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
		if not _joins(wall, first, id):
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


## A stretch of the walk goes on past [param id]: a tower of the castle itself (closed) has no
## places on it, yet the squad stands on both its sides.
static func _joins(wall: SiegeFortress, from: SiegeSegment, id: int) -> bool:
	var to := wall.segment(id)
	if to == null or not to.closed:
		return _contiguous(wall, from, id)
	return to.hp > 0 and not to.captured and not to.gate and wall.same_run(from, to)


static func _contiguous(wall: SiegeFortress, from: SiegeSegment, id: int) -> bool:
	var to := wall.segment(id)
	return WallPlaces.eligible(to) and wall.same_run(from, to)


static func _run_start(wall: SiegeFortress, section: SiegeSegment) -> int:
	var front := wall.segments.size()
	if section.index < front:
		return 0
	var run := wall.ring.run_of(section)
	if run == SiegeRing.TOP:
		return front
	return front + wall.ring.side_pieces + (front if run == SiegeRing.BOTTOM else 0)
