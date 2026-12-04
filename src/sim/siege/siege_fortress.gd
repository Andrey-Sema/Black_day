class_name SiegeFortress
extends RefCounted
## Wall geometry, entrances and ground collision. The field has a single continuous frontage.

var bounds: Rect2
var segments: Array[SiegeSegment] = []
var x: float
var half_width: float
var height: float
var gate_index: int


func _init(catalog: SiegeCatalog, field: Rect2) -> void:
	bounds = field
	x = catalog.number("wall_x")
	half_width = catalog.number("wall_half_width")
	height = catalog.number("wall_height")
	var count := roundi(
		catalog.number("march_sections" if field == catalog.march_field() else "segments")
	)
	gate_index = count / 2
	var span := field.size.y / float(count)
	for index in count:
		var gate := index == gate_index
		var start := field.position.y + float(index) * span
		var hp := roundi(catalog.number("gate_hp" if gate else "wall_hp"))
		segments.append(SiegeSegment.new(index, Vector2(start, start + span), hp, gate))


func section_at(y: float) -> SiegeSegment:
	var fraction := (y - bounds.position.y) / bounds.size.y
	return segments[clampi(floori(fraction * segments.size()), 0, segments.size() - 1)]


func center(section: SiegeSegment) -> Vector2:
	return Vector2(x, section.center())


func side(point: Vector2) -> float:
	return -1.0 if point.x < x else 1.0


func face(section: SiegeSegment, team: int, padding: float) -> Vector2:
	var direction := -1.0 if team == 0 else 1.0
	return center(section) + Vector2(direction * (half_width + padding), 0.0)


func occupied(section: SiegeSegment, units: Array[SimUnit]) -> bool:
	for unit in units:
		if unit.z == 0.0 and absf(unit.pos.x - x) < half_width + unit.def.radius:
			if (
				unit.pos.y + unit.def.radius > section.band.x
				and unit.pos.y - unit.def.radius < section.band.y
			):
				return true
	return false


## A ground move aimed inside closed masonry ends clear of it on the mover's side.
## Valid waypoints through an open gate and moves beyond the wall keep their exact target.
func ground_order_point(origin: Vector2, requested: Vector2, radius: float) -> Vector2:
	var extent := half_width + radius
	if absf(requested.x - x) > extent:
		return requested
	var section := section_at(requested.y)
	if section.passable() and section.contains(requested.y, radius):
		return requested
	return Vector2(x + side(origin) * (extent + 2.0), requested.y)


## Return a route around blocked masonry. An open segment always has priority over climbing.
func ground_goal(origin: Vector2, destination: Vector2, radius: float) -> Vector2:
	if side(origin) == side(destination):
		return destination
	var direct := section_at(crossing_y(origin, destination))
	if direct.passable() and direct.contains(crossing_y(origin, destination), radius):
		return destination
	var nearest := nearest_passage(origin, destination, radius)
	if nearest == null:
		return Vector2(x + side(origin) * (half_width + radius), destination.y)
	var edge := half_width + radius + 4.0
	var entry := Vector2(x + side(origin) * edge, nearest.center())
	if absf(origin.x - x) > edge + 6.0 or not nearest.contains(origin.y, radius + 4.0):
		return entry
	return Vector2(x - side(origin) * edge, nearest.center())


func nearest_passage(origin: Vector2, destination: Vector2, radius: float) -> SiegeSegment:
	var best: SiegeSegment
	var best_cost := INF
	for section in segments:
		if not section.passable() or section.band.y - section.band.x <= radius * 2.0:
			continue
		var point := center(section)
		var cost := origin.distance_to(point) + point.distance_to(destination)
		if cost < best_cost:
			best_cost = cost
			best = section
	return best


## Swept collision against the wall strip, also used for overlap pushes.
func ground_step(origin: Vector2, requested: Vector2, radius: float) -> Vector2:
	var extent := half_width + radius
	var inner := x - extent
	var outer := x + extent
	var from_inner := origin.x <= inner
	var from_outer := origin.x >= outer
	if (from_inner and requested.x <= inner) or (from_outer and requested.x >= outer):
		return requested
	if not from_inner and not from_outer:
		var current := section_at(origin.y)
		if not current.passable():
			return Vector2(x + side(origin) * extent, origin.y)
		var y := clampf(requested.y, current.band.x + radius, current.band.y - radius)
		return Vector2(requested.x, y)
	var edge := inner if from_inner else outer
	var entered := inverse_lerp(origin.x, requested.x, edge)
	var y_at_face := lerpf(origin.y, requested.y, entered)
	var section := section_at(y_at_face)
	if not section.passable() or not section.contains(y_at_face, radius):
		return Vector2(edge, requested.y)
	return Vector2(
		requested.x, clampf(requested.y, section.band.x + radius, section.band.y - radius)
	)


func walk_step(index: int, requested: Vector2, radius: float) -> Vector2:
	var band := walk_run(index)
	var width := maxf(0.0, half_width - radius)
	return Vector2(
		clampf(requested.x, x - width, x + width),
		clampf(requested.y, band.x + radius, band.y - radius)
	)


## The stretch of wall walk (field y from..to) that section [param index] joins: it and every
## standing neighbour in a row, so soldiers walk along the wall from section to section instead
## of climbing down and up again (0.18.0). A breach cuts the walk.
func walk_run(index: int) -> Vector2:
	var first := index
	var last := index
	while first > 0 and segments[first - 1].hp > 0:
		first -= 1
	while last < segments.size() - 1 and segments[last + 1].hp > 0:
		last += 1
	return Vector2(segments[first].band.x, segments[last].band.y)


## True when the wall walk leads from section [param from] to section [param to].
func walk_joins(from: int, to: int) -> bool:
	return segments[from].hp > 0 and walk_run(from) == walk_run(to)


func crossing_y(origin: Vector2, destination: Vector2) -> float:
	if is_equal_approx(destination.x, origin.x):
		return origin.y
	return lerpf(
		origin.y, destination.y, clampf(inverse_lerp(origin.x, destination.x, x), 0.0, 1.0)
	)


func blocks_line(origin: Vector2, destination: Vector2, elevation: float) -> bool:
	if side(origin) == side(destination):
		return false
	var section := section_at(crossing_y(origin, destination))
	return elevation < height and not section.passable()
