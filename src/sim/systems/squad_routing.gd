class_name SquadRouting
extends RefCounted
## Terrain constraints shared by the travelling squad anchor and its individual members.


static func checks_water(world: SimWorld, squad: SimSquad) -> bool:
	return world.water != null and not squad.def.flyer and squad.wall_section < 0


static func water_waypoint(world: SimWorld, squad: SimSquad, point: Vector2) -> Vector2:
	if not checks_water(world, squad):
		return point
	return world.water.goal(squad.anchor, world.clamp_to_field(point), squad.def.radius)


## Riders and infantry have to bunch up to pass a standing arch. The anchor must clear the
## opening, rather than asking the rear files to re-form their line against solid shoulders.
## Each member still follows the same swept collision and rejoins its own slot afterward.
static func uses_narrow_gate(world: SimWorld, squad: SimSquad, waypoint: Vector2) -> bool:
	if world.siege == null or squad.def.flyer or squad.tunnel_open or squad.wall_section >= 0:
		return false
	var wall := world.siege.fortress
	var clearance := wall.half_width + squad.def.radius + 10.0
	if wall.west_field and absf(squad.anchor.x - wall.ring.rear_x) <= clearance * 3.0:
		return _through_gate(squad, waypoint, wall, wall.ring.rear_x, true)
	if absf(squad.anchor.x - wall.x) > clearance * 3.0:
		return false
	return _through_gate(squad, waypoint, wall, wall.x, false)


static func _through_gate(
	squad: SimSquad, waypoint: Vector2, wall: SiegeFortress, x: float, rear: bool
) -> bool:
	var clearance := wall.half_width + squad.def.radius + 10.0
	var anchor_side := squad.anchor.x < x
	var crossing := anchor_side != (waypoint.x < x)
	var line := waypoint.y if absf(waypoint.x - x) <= clearance else squad.anchor.y
	if crossing:
		line = SiegeFortress._y_at_x(squad.anchor, waypoint, x)
	var gate := wall.ring.rear_section_at(line) if rear else wall.section_at(line)
	var narrow := gate.gate and gate.hp > 0
	if rear and not narrow:
		narrow = gate.hp == 0 and gate.band.y - gate.band.x < squad.width()
	if not narrow or not wall.passage_contains(gate, line, squad.def.radius):
		return false
	if crossing or absf(waypoint.x - x) <= clearance:
		return true
	for member in squad.members:
		if not member.withdrawing and (member.pos.x < x) != anchor_side:
			return true
	return false
