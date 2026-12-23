class_name WallPlaces
extends RefCounted
## Fixed rampart sites for the castle ring, and place reservations for legacy maps.

## Two files along the wall and two ranks across its thickness in each module.
const MODULE_FILES: int = 2
const MODULE_POSITIONS: int = MODULE_FILES * 2
const CORNER_CLEARANCE: float = 30.0

## A squad walking the wall walk stands at its new place this close (px).
const WALK_REACH: float = 8.0


## How many squads stand side by side on one wall section.
static func count(siege: SiegeBattle) -> int:
	return roundi(siege.catalog.number("wall_places"))


## Length of one place on [param section] (field y).
static func length(siege: SiegeBattle, section: SiegeSegment) -> float:
	return (section.band.y - section.band.x) / float(count(siege))


## The anchor of place [param place] on [param section]: the middle of its stretch of wall.
static func point(siege: SiegeBattle, section: SiegeSegment, place: int) -> Vector2:
	var places := count(siege)
	var middle := float(clampi(place, 0, places - 1)) + 0.5
	return siege.fortress.position_on(section, section.band.x + length(siege, section) * middle)


## Where [param squad] stands at place [param place] of [param section]: its front rank at the
## outer parapet (the side the enemy comes from), the ranks behind it across the wall walk.
static func stand(
	siege: SiegeBattle, squad: SimSquad, section: SiegeSegment, place: int
) -> Vector2:
	var outward := 1.0 if squad.team == 0 else -1.0
	var reach := maxf(0.0, siege.fortress.half_width - squad.def.radius)
	return point(siege, section, place) + siege.fortress.outward(section) * outward * reach


## Walk along the standing masonry, releasing the old positions in transit.
static func walk(world: SimWorld, squad: SimSquad, section: SiegeSegment, place: int) -> bool:
	var siege := world.siege
	if siege.fortress.ring != null:
		if squad.occupies_wall(section.index):
			return true
		if begin_walk(world, squad, section):
			advance_walk(world, squad)
			return true
		siege.dismount(world, squad, squad.team)
		return false
	var destination := stand(siege, squad, section, place)
	if squad.anchor.distance_to(destination) > WALK_REACH:
		for member in squad.members:
			member.rampart_slot = Vector2.INF
		SquadAI.move_for_siege(world, squad, destination, WALK_REACH * 0.5)
		squad.wall_section = siege.fortress.section_at(squad.anchor.y).index
		return false
	return siege.mount(world, squad, section, place)


## Move the whole formation on a single straight walk. Translating unchanged slot
## offsets preserves soldier separation even when the squad has lost members.
static func begin_walk(world: SimWorld, squad: SimSquad, target: SiegeSegment) -> bool:
	var wall := world.siege.fortress
	var source := wall.segment(squad.wall_section)
	if squad.wall_modules.is_empty() or not wall.same_run(source, target):
		return false
	var shift := target.index - source.index
	if shift == 0:
		return false
	var first := source.index
	var last := source.index
	for id in squad.wall_modules:
		first = mini(first, mini(id, id + shift))
		last = maxi(last, maxi(id, id + shift))
	var taken := reservations(world, squad)
	var corridor := PackedInt32Array()
	for id in range(first, last + 1):
		var piece := wall.segment(id)
		if (
			not wall.same_run(source, piece)
			or not eligible(piece)
			or taken.has(id)
			or _corner_overlaps(wall, piece, taken)
		):
			return false
		corridor.append(id)
	squad.wall_walk_path = corridor
	squad.wall_walk_target = target.index
	squad.wall_walk_end = squad.anchor + wall.center(target) - wall.center(source)
	return true


static func advance_walk(world: SimWorld, squad: SimSquad) -> bool:
	var distance := squad.def.speed * squad.pace() / float(SimWorld.TICK_RATE)
	squad.prev_anchor = squad.anchor
	squad.anchor = squad.anchor.move_toward(squad.wall_walk_end, distance)
	var step := squad.anchor - squad.prev_anchor
	var arrived := squad.anchor == squad.wall_walk_end
	var wall := world.siege.fortress
	for member in squad.members:
		var position := member.pos + step
		if arrived:
			position = _same_site(wall, squad, position)
		member.rampart_slot = position
		member.prev_pos = member.pos
		member.pos = position
		world.grid.move(member)
	if not arrived:
		return false
	var shift := squad.wall_walk_target - squad.wall_section
	for i in squad.wall_modules.size():
		squad.wall_modules[i] += shift
	squad.wall_section = squad.wall_walk_target
	cancel_walk(squad)
	return true


## The place of the new modules that a soldier who walked to [param position] held in the old
## ones: on a round work the nearest one could be another man's.
static func _same_site(wall: SiegeFortress, squad: SimSquad, position: Vector2) -> Vector2:
	var target := wall.segment(squad.wall_walk_target)
	var source := wall.segment(squad.wall_section)
	var old := position - (wall.center(target) - wall.center(source))
	var nearest := position
	var best := INF
	for id in squad.wall_modules:
		for i in MODULE_POSITIONS:
			var distance := module_slot(wall, wall.segment(id), i).distance_squared_to(old)
			if distance < best:
				best = distance
				nearest = module_slot(wall, wall.segment(id + target.index - source.index), i)
	return nearest


static func cancel_walk(squad: SimSquad) -> void:
	squad.wall_walk_path.clear()
	squad.wall_walk_target = -1
	squad.wall_walk_end = Vector2.ZERO


## Where [param squad] sent to wall section [param wanted] stands: (section, place). The free
## place on that section nearest the squad; for a defender, when that section is full, a free
## place on the nearest standing section beside it (several squads sent to one section fill it
## and its neighbours instead of standing inside one another). No room returns (-1, -1).
static func pick(world: SimWorld, squad: SimSquad, wanted: int, nearby: bool = true) -> Vector2i:
	var siege := world.siege
	if siege.fortress.ring != null:
		var modules := plan(world, squad, wanted, nearby)
		return Vector2i(modules[0], 0) if not modules.is_empty() else Vector2i(-1, -1)
	return _pick_legacy(world, squad, wanted, nearby)


static func _pick_legacy(world: SimWorld, squad: SimSquad, wanted: int, nearby: bool) -> Vector2i:
	var siege := world.siege
	var sections := siege.fortress.segments.size()
	var places := count(siege)
	var taken := _taken(world, squad, places)
	# An attacker climbs where its ladder stands; only defenders spread along the wall.
	var turns := sections * 2 if squad.team == 0 and nearby else 1
	for turn in turns:
		var index := wanted + (turn + 1) / 2 * (1 if turn % 2 == 1 else -1)
		if index < 0 or index >= sections:
			continue
		var section := siege.fortress.segments[index]
		if (
			section.hp == 0
			or section.tower_profile != &""
			or (section.captured and index != wanted)
		):
			continue
		if squad.team == 0 and not _fits(world, squad, section):
			continue
		var best := -1
		var best_gap := INF
		var fewest := world.squads.size() + 1
		for place in places:
			var occupants: int = taken.get(index * places + place, 0)
			var gap := absf(point(siege, section, place).y - squad.anchor.y)
			if occupants < fewest or (occupants == fewest and gap < best_gap):
				best = place
				best_gap = gap
				fewest = occupants
		if best >= 0:
			return Vector2i(index, best)
	return Vector2i(-1, -1)


static func _fits(world: SimWorld, squad: SimSquad, section: SiegeSegment) -> bool:
	var free := world.siege.works.rampart_capacity(section)
	for other in world.squads:
		if other != squad and other.wall_section == section.index and other.has_rampart_positions():
			free -= other.members.size()
	return free >= squad.members.size()


## Squads standing at each place (section * places + place), [param squad] left out.
static func _taken(world: SimWorld, squad: SimSquad, places: int) -> Dictionary[int, int]:
	var taken: Dictionary[int, int] = {}
	for other in world.squads:
		if other != squad and other.is_alive() and other.wall_section >= 0:
			var key := other.wall_section * places + clampi(other.wall_place, 0, places - 1)
			taken[key] = taken.get(key, 0) + 1
	return taken


## Mounted formations hold modules, not just their occupied dots, until they dismount.
static func reservations(world: SimWorld, except: SimSquad) -> Dictionary[int, bool]:
	var taken: Dictionary[int, bool] = {}
	for other in world.squads:
		if other != except and other.is_alive() and other.wall_section >= 0:
			taken[other.wall_section] = true
			for id in other.wall_modules:
				taken[id] = true
			for id in other.wall_walk_path:
				taken[id] = true
	return taken


static func plan(
	world: SimWorld, squad: SimSquad, wanted: int, nearby: bool = true
) -> PackedInt32Array:
	if not can_garrison(squad):
		return []
	return plan_modules(
		world.siege.fortress, wanted, squad.members.size(), reservations(world, squad), nearby
	)


static func can_garrison(squad: SimSquad) -> bool:
	return (
		squad.def.radius * 2.0 <= CORNER_CLEARANCE
		and (squad.def.has_tag(&"infantry") or squad.def.flyer)
	)


## Same stable solver for the campaign's deployment map and the live simulation.
## The first id is the chosen primary; the rest belong to one straight consecutive run.
static func plan_modules(
	wall: SiegeFortress,
	wanted: int,
	soldiers: int,
	taken: Dictionary[int, bool],
	nearby: bool = true
) -> PackedInt32Array:
	var requested := wall.segment(wanted)
	if wall.ring == null or requested == null or soldiers <= 0:
		return []
	var count_needed := _needed(soldiers)
	var total := wall.segments.size() + wall.ring.pieces.size()
	for turn in total * 2 if nearby else 1:
		var next := wanted + (turn + 1) / 2 * (1 if turn % 2 == 1 else -1)
		var primary := wall.segment(next)
		if not wall.same_run(requested, primary):
			continue
		for shift in count_needed:
			var start := next - shift
			var found := PackedInt32Array([next])
			for id in range(start, start + count_needed):
				if id != next:
					found.append(id)
			if valid_modules(wall, found, soldiers, taken, requested.captured):
				return found
	return []


static func valid_modules(
	wall: SiegeFortress,
	modules: PackedInt32Array,
	soldiers: int,
	taken: Dictionary[int, bool],
	allow_retake: bool = false
) -> bool:
	if wall.ring == null or soldiers <= 0 or modules.size() != _needed(soldiers):
		return false
	var ordered := Array(modules)
	ordered.sort()
	var first := wall.segment(modules[0])
	for i in ordered.size():
		var id: int = ordered[i]
		var piece := wall.segment(id)
		if i > 0 and id != DataConvert.to_int(ordered[i - 1]) + 1:
			return false
		if not wall.same_run(first, piece) or not eligible(piece, allow_retake) or taken.has(id):
			return false
		if _corner_overlaps(wall, piece, taken):
			return false
	return true


static func eligible(section: SiegeSegment, allow_retake: bool = false) -> bool:
	return (
		section != null
		and section.hp > 0
		and not section.gate
		and section.tower_profile == &""
		and not section.bare
		and (not section.captured or allow_retake)
	)


static func _needed(soldiers: int) -> int:
	return maxi(2, ceili(float(soldiers) / MODULE_POSITIONS))


static func _corner_overlaps(
	wall: SiegeFortress, section: SiegeSegment, taken: Dictionary[int, bool]
) -> bool:
	var center := wall.center(section)
	var span := section.band.y - section.band.x
	for id in wall.corners.crowding(wall, section.index, taken):
		var other := wall.segment(id)
		if other == null or wall.same_run(section, other):
			continue
		var reach := (span + other.band.y - other.band.x) * 0.5 + CORNER_CLEARANCE
		if center.distance_squared_to(wall.center(other)) >= reach * reach:
			continue
		for a in MODULE_POSITIONS:
			for b in MODULE_POSITIONS:
				if (
					module_slot(wall, section, a).distance_squared_to(module_slot(wall, other, b))
					< CORNER_CLEARANCE * CORNER_CLEARANCE
				):
					return true
	return false


static func within_module(wall: SiegeFortress, module: SiegeSegment, position: Vector2) -> bool:
	var along := position.y if is_zero_approx(wall.outward(module).y) else position.x
	return along >= module.band.x and along < module.band.y


static func module_slot(wall: SiegeFortress, module: SiegeSegment, index: int) -> Vector2:
	var ring := wall.ring
	if ring != null and not ring.seats.is_empty() and ring.segment(module.index) != null:
		return ring.seat(module, index)
	var file := index % MODULE_FILES
	var row := index / MODULE_FILES
	var along := lerpf(module.band.x, module.band.y, (float(file) + 0.5) / MODULE_FILES)
	var outward := wall.deck_half_width(module) * (0.5 - float(row))
	return wall.position_on(module, along, outward)


static func positions(
	siege: SiegeBattle, modules: PackedInt32Array, soldiers: int
) -> PackedVector2Array:
	var result := PackedVector2Array()
	var ordered := Array(modules)
	ordered.sort()
	for index in ordered.size():
		var module := siege.fortress.segment(DataConvert.to_int(ordered[index]))
		var used := soldiers / ordered.size() + int(index < soldiers % ordered.size())
		for i in used:
			# A depleted pair holds both ranks instead of leaving a whole rank empty.
			var slot := 3 if used == 2 and i == 1 else i
			result.append(module_slot(siege.fortress, module, slot))
	return result
