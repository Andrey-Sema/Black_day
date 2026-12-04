class_name WallPlaces
extends RefCounted
## Places on the wall (0.18.0): two squads stand side by side on one wall section, each on
## its half, several ranks deep (data/siege.json wall_places). Before, every squad took the
## whole section and a second one stood inside the first.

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
	return Vector2(siege.fortress.x, section.band.x + length(siege, section) * middle)


## Where [param squad] stands at place [param place] of [param section]: its front rank at the
## outer parapet (the side the enemy comes from), the ranks behind it across the wall walk.
static func stand(
	siege: SiegeBattle, squad: SimSquad, section: SiegeSegment, place: int
) -> Vector2:
	var outward := 1.0 if squad.team == 0 else -1.0
	var reach := maxf(0.0, siege.fortress.half_width - squad.def.radius)
	return point(siege, section, place) + Vector2(outward * reach, 0.0)


## Walk along the standing masonry, releasing the old positions in transit.
static func walk(world: SimWorld, squad: SimSquad, section: SiegeSegment, place: int) -> bool:
	var siege := world.siege
	var destination := stand(siege, squad, section, place)
	if squad.anchor.distance_to(destination) > WALK_REACH:
		for member in squad.members:
			member.rampart_slot = Vector2.INF
		SquadAI.move_for_siege(world, squad, destination, WALK_REACH * 0.5)
		squad.wall_section = siege.fortress.section_at(squad.anchor.y).index
		return false
	return siege.mount(world, squad, section, place)


## Where [param squad] sent to wall section [param wanted] stands: (section, place). The free
## place on that section nearest the squad; for a defender, when that section is full, a free
## place on the nearest standing section beside it (several squads sent to one section fill it
## and its neighbours instead of standing inside one another). No room returns (-1, -1).
static func pick(world: SimWorld, squad: SimSquad, wanted: int, nearby: bool = true) -> Vector2i:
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
		if section.hp == 0 or (section.captured and index != wanted):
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
