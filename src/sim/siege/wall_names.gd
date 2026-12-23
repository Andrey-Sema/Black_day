class_name WallNames
extends RefCounted
## What the garrison calls the parts of its walls. Modules have no numbers for the player: a
## message names the wall and the part of it (English keys, translated where they are shown).

## A part this near the end of a wall (share of its length) is its corner.
const CORNER: float = 0.16
const MIDDLE: float = 0.4
const ALONG: Array[String] = ["%s wall, north corner", "%s wall, north part", "%s wall, middle"]
const ALONG_SOUTH: Array[String] = ["%s wall, south corner", "%s wall, south part"]


static func at(world: SimWorld, index: int) -> String:
	return of(world.siege.fortress, index)


static func of(wall: SiegeFortress, index: int) -> String:
	var section := wall.segment(index)
	if section == null:
		return "the walls"
	var run := wall.ring.run_of(section) if index >= wall.segments.size() else -1
	if run == SiegeRing.TOP or run == SiegeRing.BOTTOM:
		var across := "north" if run == SiegeRing.TOP else "south"
		return "%s gate" % across if section.gate else _across(wall, section, across)
	var side := "west" if run == SiegeRing.REAR else "east"
	var share := inverse_lerp(wall.bounds.position.y, wall.bounds.end.y, section.center())
	if section.gate:
		if absf(share - 0.5) < 0.05:
			return "%s gate" % side
		return "%s-%s gate" % ["north" if share < 0.5 else "south", side]
	var from_end := minf(share, 1.0 - share)
	var part := 0 if from_end < CORNER else (1 if from_end < MIDDLE else 2)
	if part < 2 and share > 0.5:
		return ALONG_SOUTH[part] % side
	return ALONG[part] % side


static func _across(wall: SiegeFortress, section: SiegeSegment, side: String) -> String:
	var share := inverse_lerp(wall.ring.rear_x, wall.x, section.center())
	if absf(share - 0.5) <= 0.5 - MIDDLE:
		return "%s wall, middle" % side
	return "%s wall, %s part" % [side, "west" if share < 0.5 else "east"]
