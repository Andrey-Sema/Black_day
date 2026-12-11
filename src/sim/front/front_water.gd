class_name FrontWater
extends RefCounted
## Static water geometry shared by the simulation and minimap. A water band has two
## blocked banks around its existing crossing. The coast is a blocked corner.

const CLEARANCE := 0.25

var areas: Array[Rect2] = []
var _field: Rect2


func _init(field: Rect2) -> void:
	_field = field


## Some scenarios deploy the initial army before installing terrain.
func install(world: SimWorld) -> void:
	world.water = self
	for squad in world.squads:
		if not squad.def.flyer and squad.wall_section < 0:
			squad.anchor = dry(squad.anchor, squad.def.radius)
			squad.prev_anchor = squad.anchor
	for unit in world.units:
		if unit.def.flyer or unit.z > 0.0 or not wet(unit.pos, unit.def.radius):
			continue
		unit.pos = dry(unit.pos, unit.def.radius)
		unit.prev_pos = unit.pos
		world.grid.move(unit)


func add_band(left: float, right: float, crossing: float, half_width: float) -> void:
	add_area(
		Rect2(left, _field.position.y, right - left, crossing - half_width - _field.position.y)
	)
	var bottom := crossing + half_width
	add_area(Rect2(left, bottom, right - left, _field.end.y - bottom))


func add_area(area: Rect2) -> void:
	if area.has_area():
		var clipped := area.intersection(_field)
		if clipped.has_area():
			areas.append(clipped)


func wet(point: Vector2, radius: float) -> bool:
	for area in areas:
		var bank := area.grow(radius)
		if (
			point.x >= bank.position.x
			and point.x <= bank.end.x
			and point.y >= bank.position.y
			and point.y <= bank.end.y
		):
			return true
	return false


## Project a spawn or an order out of the water. Try bank edges before combinations of
## edges: two shores can overlap (a river fort in a coastal scenario).
func dry(point: Vector2, radius: float) -> Vector2:
	if not wet(point, radius):
		return point
	var xs := PackedFloat32Array([point.x])
	var ys := PackedFloat32Array([point.y])
	for area in areas:
		var bank := area.grow(radius + CLEARANCE)
		xs.append_array(PackedFloat32Array([bank.position.x, bank.end.x]))
		ys.append_array(PackedFloat32Array([bank.position.y, bank.end.y]))
	var best := point
	var cost := INF
	for x in xs:
		for y in ys:
			var candidate := Vector2(x, y)
			var distance := point.distance_squared_to(candidate)
			if distance >= cost or not _inside(candidate) or wet(candidate, radius):
				continue
			best = candidate
			cost = distance
	return best


## Swept collision: a large step or shove cannot hop over a thin stream.
func step(origin: Vector2, requested: Vector2, radius: float) -> Vector2:
	var start := dry(origin, radius) if wet(origin, radius) else origin
	var entry := _entry(start, requested, radius)
	if entry < 0.0:
		return requested
	var length := start.distance_to(requested)
	return (
		start
		if length <= CLEARANCE
		else start.lerp(requested, maxf(0.0, entry - CLEARANCE / length))
	)


func blocked(origin: Vector2, destination: Vector2, radius: float) -> bool:
	return _entry(origin, destination, radius) >= 0.0


## A shortest path between visible bank corners. Most goals miss water and use the
## single direct test; the tiny visibility graph is only walked for an obstructed leg.
func goal(origin: Vector2, destination: Vector2, radius: float) -> Vector2:
	if not blocked(origin, destination, radius):
		return destination
	if wet(origin, radius):
		return dry(origin, radius)
	var end := dry(destination, radius)
	if not blocked(origin, end, radius):
		return end
	var nodes: Array[Vector2] = [origin, end]
	for area in areas:
		var bank := area.grow(radius + CLEARANCE * 4.0)
		for corner: Vector2 in [
			bank.position,
			Vector2(bank.end.x, bank.position.y),
			Vector2(bank.position.x, bank.end.y),
			bank.end,
		]:
			if _inside(corner) and not wet(corner, radius):
				nodes.append(corner)
	return _first_leg(nodes, radius)


func _first_leg(nodes: Array[Vector2], radius: float) -> Vector2:
	var distance := PackedFloat64Array()
	var first := PackedInt32Array()
	var seen := PackedByteArray()
	distance.resize(nodes.size())
	distance.fill(INF)
	first.resize(nodes.size())
	seen.resize(nodes.size())
	distance[0] = 0.0
	for unused in nodes.size():
		var current := -1
		var lowest := INF
		for index in nodes.size():
			if not seen[index] and distance[index] < lowest:
				current = index
				lowest = distance[index]
		if current < 0:
			break
		if current == 1:
			return nodes[first[1]]
		seen[current] = 1
		for index in range(1, nodes.size()):
			if seen[index]:
				continue
			var candidate := lowest + nodes[current].distance_to(nodes[index])
			if candidate >= distance[index] or blocked(nodes[current], nodes[index], radius):
				continue
			distance[index] = candidate
			first[index] = index if current == 0 else first[current]
	return nodes[0]


func _inside(point: Vector2) -> bool:
	return (
		point.x >= _field.position.x
		and point.x <= _field.end.x
		and point.y >= _field.position.y
		and point.y <= _field.end.y
	)


func _entry(origin: Vector2, destination: Vector2, radius: float) -> float:
	var low := origin.min(destination) - Vector2(radius, radius)
	var high := origin.max(destination) + Vector2(radius, radius)
	var nearest := INF
	for area in areas:
		if (
			high.x < area.position.x
			or low.x > area.end.x
			or high.y < area.position.y
			or low.y > area.end.y
		):
			continue
		var entry := FieldWorks._entry(area.grow(radius), origin, destination)
		if entry >= 0.0:
			nearest = minf(nearest, entry)
	return -1.0 if nearest == INF else nearest
