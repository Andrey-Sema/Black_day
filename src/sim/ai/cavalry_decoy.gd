class_name CavalryDecoy
extends RefCounted
## Attacking riders draw the defenders' fire (0.19.0, a playtest asked the enemy to "kite the
## archers with cavalry"). With no way in for them, riders do not stand idle out of range:
## they ride back and forth across their lane at director.decoy_distance from the wall, inside
## the reach of the bows on the wall, turning every director.decoy_ticks, so the wall's
## shooters waste volleys on fast targets (a moving target is missed more often, see
## Combat.miss_offset) while the foot comes on.


## Rides [param squad] along its decoy beat. False when it is not a rider of the attackers.
static func ride(world: SimWorld, squad: SimSquad) -> bool:
	if squad.team != 1 or not squad.def.has_tag(&"cavalry") or squad.def.flyer:
		return false
	var rules := world.db.rules.director
	var wall := world.siege.fortress
	var lane := clampi(squad.assault_lane, 0, wall.segments.size() - 1)
	var middle := wall.segments[lane].center() + squad.lane_offset.y
	var beat := (world.tick / rules.decoy_ticks + squad.id) % 2
	var y := middle + (rules.decoy_sweep if beat == 0 else -rules.decoy_sweep)
	var point := world.clamp_to_field(Vector2(wall.x + rules.decoy_distance, y))
	squad.mode = SimSquad.Mode.ADVANCE
	SquadAI.move_for_siege(world, squad, point, 12.0)
	return true
