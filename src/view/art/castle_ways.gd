class_name CastleWays
extends RefCounted
## The streets of a castle's town, in field px: the square round the keep, the street from the
## north passage to the south one, the roads of the front and the rear gates, and the lane
## under the walls. The ground shader paves them, the grass and the trees keep off them, and
## CampaignBuildings.DEFAULT_PLOTS were laid out between them.

## How many the ground shader takes (stonewatch_ground.gdshader, `ways`).
const MOST: int = 24
const STREET: float = 30.0
const LANE: float = 20.0
const SQUARE: float = 128.0
const OUTSIDE: float = 20.0
## The lane under the walls keeps this far from the masonry; the south one farther, as the
## wall's height hides the ground at its foot.
const VERGE: float = 76.0
const SOUTH_VERGE: float = 150.0
## How far the roads of the long walls' passages run out to the villages.
const VILLAGE_ROAD: float = 700.0
const WEST_ROAD: float = 1300.0


## One straight piece: from, to, half its width; laid stone inside, a cart track outside.
class Way:
	var from: Vector2
	var to: Vector2
	var half: float
	var paved: bool

	func _init(p_from: Vector2, p_to: Vector2, p_half: float, p_paved: bool = true) -> void:
		from = p_from
		to = p_to
		half = p_half
		paved = p_paved

	func distance(point: Vector2) -> float:
		return Geometry2D.get_closest_point_to_segment(point, from, to).distance_to(point) - half


static func of(wall: SiegeFortress, court: Vector2) -> Array[Way]:
	var ways: Array[Way] = []
	var ring := wall.ring
	if ring == null:
		return ways
	var yard := ring.courtyard
	var east := yard.end.x - VERGE
	var west := yard.position.x + VERGE
	var north := yard.position.y + VERGE
	var south := yard.end.y - SOUTH_VERGE
	var street := CampaignDeployment.north_postern(wall).x
	if not is_finite(street):
		street = court.x
	ways.append(Way.new(court - Vector2(70.0, -20.0), court + Vector2(70.0, 20.0), SQUARE))
	for lane: Array in [
		[Vector2(west, north), Vector2(east, north)],
		[Vector2(east, north), Vector2(east, south)],
		[Vector2(east, south), Vector2(west, south)],
		[Vector2(west, south), Vector2(west, north)],
	]:
		ways.append(Way.new(lane[0] as Vector2, lane[1] as Vector2, LANE))
	var top := ring.wall_line(ring.side_section_at(street, true))
	var bottom := ring.wall_line(ring.side_section_at(street, false))
	# The roads of the gates meet in the square; round a citadel they end at the lane, and one
	# street leads through its gates.
	var to_east := east if ring.ringed else court.x
	var to_west := west if ring.ringed else court.x
	if ring.ringed:
		ways.append(
			Way.new(Vector2(west, yard.get_center().y), Vector2(east, yard.get_center().y), STREET)
		)
	ways.append(Way.new(Vector2(street, top), Vector2(street, bottom), STREET))
	for x: float in [top - VILLAGE_ROAD, bottom + VILLAGE_ROAD]:
		var gate := top if x < top else bottom
		ways.append(Way.new(Vector2(street, gate), Vector2(street, x), OUTSIDE, false))
	for gate in wall.gates:
		var y := gate.center()
		if wall.west_section(gate.index):
			ways.append(Way.new(Vector2(ring.rear_x, y), Vector2(to_west, y), STREET))
			var out := Vector2(ring.rear_x - WEST_ROAD, y)
			ways.append(Way.new(Vector2(ring.rear_x, y), out, OUTSIDE, false))
		else:
			ways.append(Way.new(Vector2(wall.x, y), Vector2(to_east, y), STREET))
			ways.append(Way.new(Vector2(wall.x, y), Vector2(wall.x + 260.0, y), OUTSIDE, false))
	return ways


## How far [param point] lies from the nearest of [param ways] (negative: on it).
static func distance(ways: Array[Way], point: Vector2) -> float:
	var nearest := INF
	for way in ways:
		nearest = minf(nearest, way.distance(point))
	return nearest
