class_name SiegeFortress
extends RefCounted
## Wall geometry, entrances and ground collision. Two short modules share one authored map span.

const FRONT_MODULES_PER_LANE: int = SiegeCatalog.MODULES_PER_LANE

## The band of the field the front wall closes, from its first module to its last.
## The box round all the ground inside the walls (SiegeRing.yard).
var yard: Rect2:
	get:
		return ring.yard if ring != null else courtyard_bounds()
var bounds: Rect2
## The whole field: a castle's side walls may swell out of the band (CastleShape.runs).
var field: Rect2
var segments: Array[SiegeSegment] = []
## Gate iteration has stable section order and needs no array allocation per pulse.
## The gates of the front and of the rear, each between two towers that shoot (RingTurrets).
var gates: Array[SiegeSegment] = []
## The gates of the north and the south wall (CastleShape.side_gate).
var side_gates: Array[SiegeSegment] = []
## Every gate in the order of the sections.
var all_gates: Array[SiegeSegment]:
	get:
		var all := gates + side_gates
		all.sort_custom(func(a: SiegeSegment, b: SiegeSegment) -> bool: return a.index < b.index)
		return all
var x: float
var half_width: float
var height: float
var gate_index: int
## Modules no longer define the width of an authored deployment or construction lane.
var lane_stride: int = 1
var gate_half_opening: float
## How far before the walls squads may be posted before a battle (CampaignDeployment).
var outside_reach: float
var ring: SiegeRing
## Wall walks on the defenders' field walls (set by FieldWorks in a castle ring), else null.
var field_walks: FieldRamparts
var west_field: bool
var west_march: bool
## Modules in each other's way round a corner (made when first asked for: see WallCorners).
var corners: WallCorners:
	get:
		if _corners == null:
			_corners = WallCorners.new(self)
		return _corners
var _corners: WallCorners
var _front_passages := WallPassageIndex.new()


func _init(catalog: SiegeCatalog, p_field: Rect2) -> void:
	field = p_field
	var march := catalog.march_field()
	west_march = field == catalog.march_field(true, true)
	west_field = west_march or field == catalog.march_field(true)
	var enclosed := field == march or west_field
	var wings := catalog.number("march_wings") if enclosed else 0.0
	var band := Rect2(field.position + Vector2(0.0, wings), field.size - Vector2(0.0, wings * 2.0))
	bounds = Rect2(march.position.x, band.position.y, march.size.x, band.size.y)
	if not enclosed:
		bounds = field
	x = catalog.number("wall_x")
	half_width = catalog.number("wall_half_width")
	height = catalog.number("wall_height")
	gate_half_opening = catalog.number("gate_half_opening")
	outside_reach = catalog.number("outside_post_reach")
	var authored := roundi(catalog.number("march_sections" if enclosed else "segments"))
	lane_stride = FRONT_MODULES_PER_LANE if enclosed else 1
	var count := authored * lane_stride
	gate_index = authored / 2
	if enclosed:
		gate_index = _front_gate(authored)
	var span := band.size.y / float(count)
	for index in count:
		var gate := index == gate_index or (enclosed and index == count - 1 - gate_index)
		var start := band.position.y + float(index) * span
		var hp := roundi(catalog.number("gate_hp" if gate else "wall_hp"))
		var section := SiegeSegment.new(index, Vector2(start, start + span), hp, gate)
		section.track_passage(_front_passages)
		segments.append(section)
		if gate:
			gates.append(section)
	if enclosed:
		ring = SiegeRing.new(self, catalog)
		if west_field:
			for piece in ring.rear_sections():
				if piece.gate:
					gates.append(piece)
	bounds = band


## Wears act [param act]'s castle (data/siege.json "castles"): its rear gates and bastions.
## Act 0 or an act without a shape keeps the default curtain. Only the west field's rear
## curtain changes; call before the fort's saved state is restored.
func reshape(catalog: SiegeCatalog, act: int) -> void:
	if ring == null or not west_field:
		return
	var shape := catalog.castle(act) if act > 0 else null
	ring.reshape(shape, act, catalog)
	# The corner towers of a drawn castle stand on the ends of the front wall.
	segments[0].bare = shape != null
	segments[-1].bare = shape != null
	_corners = null
	gates.clear()
	side_gates.clear()
	for piece in ring.pieces:
		if piece.gate and ring.run_of(piece) != SiegeRing.REAR:
			side_gates.append(piece)
	for section in segments:
		if section.gate:
			gates.append(section)
	for piece in ring.rear_sections():
		if piece.gate:
			gates.append(piece)


## The west approach is open for movement, not for building on the reinforcement zone.
func work_bounds() -> Rect2:
	if not west_march:
		return field
	return Rect2(
		field.position + Vector2(SiegeCatalog.WEST_MARCH_EXTRA, 0.0),
		field.size - Vector2(SiegeCatalog.WEST_MARCH_EXTRA, 0.0)
	)


static func _front_gate(authored: int) -> int:
	return (authored / 2 - 2) * FRONT_MODULES_PER_LANE + 1


func segment(index: int) -> SiegeSegment:
	if index < 0:
		return null
	if index >= FieldRamparts.BASE:
		return field_walks.segment(index) if field_walks != null else null
	if index < segments.size():
		return segments[index]
	return ring.segment(index) if ring != null else null


func west_section(index: int) -> bool:
	if index >= FieldRamparts.BASE:
		return false
	var section := ring.segment(index) if ring != null else null
	return section != null and ring.run_of(section) == SiegeRing.REAR


func courtyard_bounds() -> Rect2:
	if ring != null:
		return ring.courtyard
	return Rect2(bounds.position, Vector2(x - half_width - bounds.position.x, bounds.size.y))


## Whether [param area] is ground inside the walls.
func holds(area: Rect2) -> bool:
	return ring.holds(area) if ring != null else courtyard_bounds().encloses(area)


func section_at(y: float) -> SiegeSegment:
	var fraction := (y - bounds.position.y) / bounds.size.y
	return segments[clampi(floori(fraction * segments.size()), 0, segments.size() - 1)]


## Height of the wall walk soldiers posted on section [param index] stand at.
func deck_height(index: int) -> float:
	return field_walks.height if index >= FieldRamparts.BASE and field_walks != null else height


## Half the thickness of the wall walk of [param section]: field walls are thinner.
func deck_half_width(section: SiegeSegment) -> float:
	return field_walks.half_width() if section.index >= FieldRamparts.BASE else half_width


func center(section: SiegeSegment) -> Vector2:
	if section.index >= FieldRamparts.BASE:
		return field_walks.center(section)
	if ring != null and section.index >= segments.size():
		return ring.center(section)
	return Vector2(x, section.center())


## Along is the field coordinate in the section's band. Positive offset is outward.
func position_on(section: SiegeSegment, along: float, offset: float = 0.0) -> Vector2:
	if section.index >= FieldRamparts.BASE:
		return field_walks.position_on(section, along, offset)
	if ring != null and section.index >= segments.size():
		return ring.position_on(section, along, offset)
	return Vector2(x + offset, along)


func outward(section: SiegeSegment) -> Vector2:
	if section.index >= FieldRamparts.BASE:
		return field_walks.outward(section)
	if ring != null and section.index >= segments.size():
		return ring.outward(section)
	return Vector2.RIGHT


func same_run(a: SiegeSegment, b: SiegeSegment) -> bool:
	if a == null or b == null:
		return false
	var a_field := a.index >= FieldRamparts.BASE
	if a_field or b.index >= FieldRamparts.BASE:
		return a_field and b.index >= FieldRamparts.BASE and field_walks.same_wall(a, b)
	var a_front := a.index < segments.size()
	var b_front := b.index < segments.size()
	if a_front or b_front:
		return a_front and b_front
	return ring != null and ring.run_of(a) == ring.run_of(b)


func adjacent(a: SiegeSegment, b: SiegeSegment) -> bool:
	return same_run(a, b) and absi(a.index - b.index) == 1


## Visible approach outside either active curtain, never the protected courtyard.
func open_approach(point: Vector2) -> bool:
	return point.x >= x or (west_field and point.x <= ring.rear_x)


func side(point: Vector2) -> float:
	return -1.0 if point.x < x else 1.0


func face(section: SiegeSegment, team: int, padding: float) -> Vector2:
	if section.index >= FieldRamparts.BASE:
		return field_walks.face(section, team, padding)
	var direction := -1.0 if team == 0 else 1.0
	if ring != null and section.index >= segments.size():
		var run := ring.run_of(section)
		if run == SiegeRing.REAR and direction < 0.0:
			return Vector2(ring.rear_x + half_width + padding, section.center())
		var offsets: Array[Vector2] = [Vector2.UP, Vector2.LEFT, Vector2.DOWN]
		var body := ring.depth_of(section) if direction < 0.0 else 0.0
		return center(section) + offsets[run] * direction * (half_width + body + padding)
	return center(section) + Vector2(direction * (half_width + padding), 0.0)


func occupied(section: SiegeSegment, units: Array[SimUnit]) -> bool:
	if ring != null and section.index >= segments.size():
		var area := (
			field_walks.area(section) if section.index >= FieldRamparts.BASE else ring.rect(section)
		)
		for unit in units:
			if unit.z == 0.0 and area.grow(unit.def.radius).has_point(unit.pos):
				return true
		return false
	for unit in units:
		if unit.z == 0.0 and absf(unit.pos.x - x) < half_width + unit.def.radius:
			if (
				unit.pos.y + unit.def.radius > section.band.x
				and unit.pos.y - unit.def.radius < section.band.y
			):
				return true
	return false


## The arch is narrower than the masonry section. Destroyed walls and gates open the full band.
func passage_band(section: SiegeSegment) -> Vector2:
	if section.gate and section.hp > 0:
		var middle := section.center()
		var width := minf(gate_half_opening, (section.band.y - section.band.x) * 0.5)
		return Vector2(middle - width, middle + width)
	return section.band


func passage_contains(section: SiegeSegment, y: float, radius: float = 0.0) -> bool:
	if not section.passable():
		return false
	var opening := passage_band(section)
	return y >= opening.x + radius and y <= opening.y - radius


## A ground move aimed inside closed masonry ends clear of it on the mover's side.
## Valid waypoints through an open gate and moves beyond the wall keep their exact target.
func ground_order_point(origin: Vector2, requested: Vector2, radius: float) -> Vector2:
	var extent := half_width + radius
	if ring != null and requested.x > ring.rear_x and requested.x < x:
		# Nobody walks the meadows behind the long walls: the post is inside, at their foot.
		var ground := ring.ground_band(requested.x)
		if requested.y < ground.x + radius or requested.y > ground.y - radius:
			requested.y = clampf(requested.y, ground.x + radius + 1.0, ground.y - radius - 1.0)
	var piece := ring.rear_section_at(requested.y) if west_field else null
	if piece != null and requested.x >= ring.line_of(piece) - extent:
		if requested.x <= ring.rear_x + extent:
			if passage_contains(piece, requested.y, radius):
				return requested
			if origin.x < ring.rear_x:
				return Vector2(ring.line_of(piece) - extent - 1.0, requested.y)
			return Vector2(ring.rear_x + extent + 1.0, requested.y)
	if absf(requested.x - x) > extent:
		return requested
	var section := section_at(requested.y)
	if passage_contains(section, requested.y, radius):
		return requested
	return Vector2(x + side(origin) * (extent + 2.0), requested.y)


## Return a route around blocked masonry. An open segment always has priority over climbing.
func ground_goal(origin: Vector2, destination: Vector2, radius: float) -> Vector2:
	var front_goal := _front_goal(origin, destination, radius)
	return front_goal if ring == null else ring.ground_goal(origin, front_goal, radius)


func _front_goal(origin: Vector2, destination: Vector2, radius: float) -> Vector2:
	var edge := half_width + radius + 4.0
	if absf(origin.x - x) < half_width + radius:
		var current := section_at(origin.y)
		if current.gate and current.hp > 0 and passage_contains(current, origin.y, radius):
			var stays_inside := (
				absf(destination.x - x) <= half_width + radius
				and passage_contains(current, destination.y, radius)
			)
			return (
				destination
				if stays_inside
				else Vector2(x + side(destination) * edge, current.center())
			)
	if side(origin) == side(destination):
		return destination
	var crossing := crossing_y(origin, destination)
	var direct := section_at(crossing)
	if passage_contains(direct, crossing, radius):
		if not direct.gate or direct.hp == 0:
			return destination
		var offset := side(origin) * (half_width + radius)
		var near_y := _y_at_x(origin, destination, x + offset)
		var far_y := _y_at_x(origin, destination, x - offset)
		if passage_contains(direct, near_y, radius) and passage_contains(direct, far_y, radius):
			return destination
	var nearest := nearest_passage(origin, destination, radius)
	if nearest == null:
		return Vector2(x + side(origin) * (half_width + radius), destination.y)
	var approach := absf(origin.x - x) > edge + 6.0
	approach = approach or not passage_contains(nearest, origin.y, radius + 4.0)
	var direction := side(origin) if approach else -side(origin)
	return Vector2(x + direction * edge, nearest.center())


func nearest_passage(origin: Vector2, destination: Vector2, radius: float) -> SiegeSegment:
	if west_field and (origin.x < ring.rear_x) != (destination.x < ring.rear_x):
		return ring.rear_passage(origin, destination, radius)
	var best: SiegeSegment
	var best_cost := INF
	for index in _front_passages.indices:
		var section := segments[index]
		var opening := passage_band(section)
		if opening.y - opening.x <= radius * 2.0:
			continue
		var point := center(section)
		var cost := origin.distance_to(point) + point.distance_to(destination)
		if cost < best_cost:
			best_cost = cost
			best = section
	return best


## Swept collision against the wall strip, also used for overlap pushes.
func ground_step(origin: Vector2, requested: Vector2, radius: float) -> Vector2:
	var front_step := _front_step(origin, requested, radius)
	return front_step if ring == null else ring.ground_step(origin, front_step, radius)


func _front_step(origin: Vector2, requested: Vector2, radius: float) -> Vector2:
	var extent := half_width + radius
	var inner := x - extent
	var outer := x + extent
	var from_inner := origin.x <= inner
	var from_outer := origin.x >= outer
	if (from_inner and requested.x <= inner) or (from_outer and requested.x >= outer):
		return requested
	if not from_inner and not from_outer:
		var current := section_at(origin.y)
		if not passage_contains(current, origin.y, radius):
			return Vector2(x + side(origin) * extent, origin.y)
		var opening := passage_band(current)
		var y := clampf(requested.y, opening.x + radius, opening.y - radius)
		return Vector2(requested.x, y)
	var edge := inner if from_inner else outer
	var entered := inverse_lerp(origin.x, requested.x, edge)
	var y_at_face := lerpf(origin.y, requested.y, entered)
	var section := section_at(y_at_face)
	if not passage_contains(section, y_at_face, radius):
		return Vector2(edge, requested.y)
	var opening := passage_band(section)
	return Vector2(requested.x, clampf(requested.y, opening.x + radius, opening.y - radius))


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
	return _y_at_x(origin, destination, x)


static func _y_at_x(origin: Vector2, destination: Vector2, at_x: float) -> float:
	if is_equal_approx(destination.x, origin.x):
		return origin.y
	return lerpf(
		origin.y, destination.y, clampf(inverse_lerp(origin.x, destination.x, at_x), 0.0, 1.0)
	)


func blocks_line(origin: Vector2, destination: Vector2, elevation: float) -> bool:
	if elevation >= height:
		return false
	if ring != null and ring.blocks_line(origin, destination):
		return true
	return blocks_front_line(origin, destination, elevation)


func blocks_front_line(origin: Vector2, destination: Vector2, elevation: float) -> bool:
	if elevation >= height or side(origin) == side(destination):
		return false
	var crossing := crossing_y(origin, destination)
	return not passage_contains(section_at(crossing), crossing)
