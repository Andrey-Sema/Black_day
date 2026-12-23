class_name WallDoors
extends RefCounted
## The doors in the keep's north and south walls (0.26.0): small posterns the townsfolk use
## to go out to the village and the hamlets and back, open while the town is at peace and
## shut when the enemy comes. In a castle
## with side gates (CastleShape.side_gate) they are those gates; elsewhere pictures only, and the
## masonry stays solid. The north one is also the relief convoy's postern (CastleSiegeEvents).

## Set around a draw by LandscapeLayer: whether the doors stand open (the town at peace).
static var open: bool = false


## The doors' ground points (the middle of their wall modules): the north postern and the
## south door in line with it. None on a single wall; a door whose module is gone, dismantled
## or carries a tower is left out.
static func points(wall: SiegeFortress) -> PackedVector2Array:
	var doors := PackedVector2Array()
	if wall == null or wall.ring == null:
		return doors
	var north := CampaignDeployment.north_postern(wall)
	if not north.is_finite():
		return doors
	doors.append(north)
	var ring := wall.ring
	for piece in ring.pieces:
		if ring.run_of(piece) == SiegeRing.BOTTOM and piece.contains(north.x):
			if not piece.dismantled and piece.tower_profile == &"":
				doors.append(ring.center(piece))
			break
	return doors


## The way through the door at [param door] (a ground point): the ground point just inside
## the courtyard and the one just outside, [param clearance] px off the masonry.
static func passage(
	wall: SiegeFortress, door: Vector2, clearance: float = 14.0
) -> PackedVector2Array:
	var ring := wall.ring
	var inward := 1.0 if door.y < ring.courtyard.get_center().y else -1.0
	var depth := ring.half_width + clearance
	return PackedVector2Array(
		[door + Vector2(0.0, inward * depth), door - Vector2(0.0, inward * depth)]
	)
