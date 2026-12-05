class_name CourtyardTowers
extends RefCounted
## Free towers right behind the keep's wall (0.21.0, by request: the strip inside the wall was
## closed to them). Only what has to stay open is refused: a lane along the wall, so defenders
## reach their climb and a breach opens onto open ground, the gate road, and the ground the
## keep's own wall towers stand on (MarchFortress draws them there).

## Clear lane between the wall's inner face and a free tower (px). Defenders climb from
## half_width + radius + 4 inside the wall line.
const LANE: float = 40.0
## A free tower keeps this far along the wall from a gate's span (px).
const GATE_ROOM: float = 24.0
## Ground of a wall tower: its line's setback from the wall line and a square this wide (px).
const SETBACK: float = 92.0
const LINE_DEPTH: float = 56.0
const GROUND_SIZE: float = 80.0


## The strip along the keep's wall where no field work of [param kind] may stand: towers keep
## only the lane inside, the rest the old clearance.
static func strip(works: FieldWorks, kind: StringName) -> Rect2:
	var wall := works.fortress
	var inside := LANE if kind == FieldWorks.TOWER else FieldWorks.WALL_CLEARANCE_INSIDE
	var outside := FieldWorks.WALL_CLEARANCE_OUTSIDE
	var bounds := wall.bounds
	var left := wall.x - wall.half_width - inside
	return Rect2(left, bounds.position.y, wall.half_width * 2.0 + inside + outside, bounds.size.y)


## Why a free tower over [param area] cannot stand behind the wall, or "" when it can (or
## stands further in, where the usual rules apply).
static func blocker(works: FieldWorks, area: Rect2) -> String:
	var wall := works.fortress
	var deep := FieldWorks.WALL_CLEARANCE_INSIDE
	var bounds := wall.bounds
	var near := Rect2(wall.x - wall.half_width - deep, bounds.position.y, deep, bounds.size.y)
	if not near.intersects(area):
		return ""
	for section in wall.segments:
		if section.gate and _spans(section, area, GATE_ROOM):
			return "Keep the gate road clear."
	var sites: Array = works.wall_towers.keys()
	for site: int in sites:
		var tower: SiegeTower = works.wall_towers[site]
		var section := wall.segments[tower.section]
		if section.tower_profile != &"" and site == SiegeBattle.default_site(section):
			continue  # a bastion stands in the masonry itself
		if ground(wall, site, TowerLines.row(sites, site)).intersects(area):
			return "Too close to another work."
	return ""


## Ground the wall tower at [param site] in line [param line] stands on.
static func ground(wall: SiegeFortress, site: int, line: int) -> Rect2:
	var center := Vector2(wall.x - SETBACK - LINE_DEPTH * line, float(site))
	return Rect2(center - Vector2.ONE * GROUND_SIZE * 0.5, Vector2.ONE * GROUND_SIZE)


static func _spans(section: SiegeSegment, area: Rect2, room: float) -> bool:
	return area.end.y > section.band.x - room and area.position.y < section.band.y + room
