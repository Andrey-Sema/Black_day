class_name SiegeRing
extends RefCounted
## Return and rear runs with the same module length as the front.

const TOP: int = 0
## A walker this near a salient's outer line has rounded the corner behind it.
const SALIENT_REACHED: float = 4.0
const REAR: int = 1
const BOTTOM: int = 2
const CLEARANCE: float = 0.02

var pieces: Array[SiegeSegment] = []
var corners := PackedVector2Array()
var courtyard: Rect2
var rear_x: float
var north_y: float
var south_y: float
var half_width: float
var opening: float
var side_pieces: int
var module_span: float
## Per rear module: how far the masonry stands out of the curtain towards the west (a bastion,
## CastleShape). The wall line of such a module is rear_x - reach; its inner face stays put.
var salient := PackedFloat32Array()
## Where the garrison of each ring module stands (four places a module, px outside the plain
## line of its run; CastleShape.seats). Empty: the plain curtain's two ranks.
var seats := PackedFloat32Array()
## Solid bastion bodies (field rects), for drawing and dressing.
var bastion_blocks: Array[Rect2] = []
## The act whose castle shape the ring wears (0: the default curtain).
var shape_id: int = 0
var _west_field: bool
var _rear_passages := WallPassageIndex.new()
var _deepest: float = 0.0

var _front_x: float
var _first: int
var _rear_count: int
var _first_gate: int


func _init(wall: SiegeFortress, catalog: SiegeCatalog) -> void:
	_west_field = wall.west_field
	_first = wall.segments.size()
	_rear_count = _first
	_first_gate = wall.gate_index
	_front_x = wall.x
	half_width = wall.half_width
	opening = wall.gate_half_opening
	module_span = wall.bounds.size.y / float(_first)
	var cap := roundi(catalog.number("march_side_modules"))
	side_pieces = clampi(floori((_front_x - wall.bounds.position.x) / module_span), 4, cap)
	rear_x = _front_x + 2.0 * half_width - float(side_pieces) * module_span
	north_y = wall.bounds.position.y + half_width
	south_y = wall.bounds.end.y - half_width
	courtyard = Rect2(
		Vector2(rear_x + half_width, north_y + half_width),
		Vector2(_front_x - rear_x - half_width * 2.0, south_y - north_y - half_width * 2.0)
	)
	corners = PackedVector2Array(
		[
			Vector2(_front_x, north_y),
			Vector2(rear_x, north_y),
			Vector2(rear_x, south_y),
			Vector2(_front_x, south_y),
		]
	)
	var side_band := Vector2(rear_x - half_width, _front_x + half_width)
	_add_run(side_band, side_pieces, catalog)
	_add_run(Vector2(wall.bounds.position.y, wall.bounds.end.y), _rear_count, catalog, true)
	_add_run(side_band, side_pieces, catalog)
	salient.resize(_rear_count)


## Gives the rear curtain the gates and bastions of [param shape] (null: the default two gates,
## no bastions). Call before the fort's saved state is applied: a module that changes between
## wall and gate starts whole, with the hit points of its new kind.
func reshape(shape: CastleShape, id: int, catalog: SiegeCatalog) -> void:
	var gates := PackedInt32Array([_first_gate, _rear_count - 1 - _first_gate])
	if shape != null:
		gates = shape.rear_gates
	shape_id = id if shape != null else 0
	_deepest = 0.0
	bastion_blocks.clear()
	seats = shape.seats(side_pieces, _rear_count) if shape != null else PackedFloat32Array()
	for local in pieces.size():
		pieces[local].closed = shape != null and seats[local * 4] == CastleShape.CLOSED
	for local in _rear_count:
		var piece := pieces[side_pieces + local]
		var gate := local in gates
		if piece.gate != gate:
			piece.reset_gate()
			piece.max_hp = roundi(catalog.number("gate_hp" if gate else "wall_hp"))
			piece.hp = piece.max_hp
			piece.gate = gate
		salient[local] = shape.reach(local) if shape != null else 0.0
		_deepest = maxf(_deepest, salient[local])
	if shape == null:
		return
	for local in _rear_count:
		if salient[local] <= 0.0:
			continue
		var band := pieces[side_pieces + local].band
		if local > 0 and is_equal_approx(salient[local], salient[local - 1]):
			bastion_blocks[-1].end = Vector2(bastion_blocks[-1].end.x, band.y)
			continue
		var width := salient[local] + half_width * 2.0
		bastion_blocks.append(
			Rect2(rear_x - salient[local] - half_width, band.x, width, band.y - band.x)
		)


## Place [param index] of [param section]'s garrison: on a round or a pointed work the places
## follow its parapet.
func seat(section: SiegeSegment, index: int) -> Vector2:
	var file := index % WallPlaces.MODULE_FILES
	var along := lerpf(
		section.band.x, section.band.y, (float(file) + 0.5) / float(WallPlaces.MODULE_FILES)
	)
	var out := seats[(section.index - _first) * 4 + index]
	match run_of(section):
		TOP:
			return Vector2(along, north_y - out)
		REAR:
			return Vector2(rear_x - out, along)
	return Vector2(along, south_y + out)


## The x of the wall walk of rear section [param section] (outer for a bastion).
func line_of(section: SiegeSegment) -> float:
	return rear_x - salient[section.index - _first - side_pieces]


func _add_run(span: Vector2, count: int, catalog: SiegeCatalog, has_gates: bool = false) -> void:
	var stride := (span.y - span.x) / float(count)
	for i in count:
		var gate := has_gates and i in [_first_gate, count - 1 - _first_gate]
		var band := Vector2(span.x + float(i) * stride, span.x + float(i + 1) * stride)
		var hp := roundi(catalog.number("gate_hp" if gate else "wall_hp"))
		var piece := SiegeSegment.new(_first + pieces.size(), band, hp, gate)
		pieces.append(piece)
		if has_gates:
			piece.track_passage(_rear_passages)


func segment(index: int) -> SiegeSegment:
	var local := index - _first
	return pieces[local] if local >= 0 and local < pieces.size() else null


func run_of(section: SiegeSegment) -> int:
	var local := section.index - _first
	if local < side_pieces:
		return TOP
	return REAR if local < side_pieces + _rear_count else BOTTOM


func rear_sections() -> Array[SiegeSegment]:
	return pieces.slice(side_pieces, side_pieces + _rear_count)


func rear_section_at(y: float) -> SiegeSegment:
	var first := pieces[side_pieces]
	var local := clampi(floori((y - first.band.x) / module_span), 0, _rear_count - 1)
	return pieces[side_pieces + local]


## The rear module whose masonry covers [param point] (a bastion's whole body included, out to
## its salient), widened by [param margin] px across the wall; null off the rear wall.
func rear_piece_at(point: Vector2, margin: float = 0.0) -> SiegeSegment:
	var piece := rear_section_at(point.y)
	var area := rect(piece).grow_individual(margin, 0.0, margin, 0.0)
	return piece if area.has_point(point) else null


## The outer line of the rear wall at field y [param y] (a bastion stands out of the curtain).
func rear_line_at(y: float) -> float:
	return line_of(rear_section_at(y))


func center(section: SiegeSegment) -> Vector2:
	var run := run_of(section)
	if run == REAR:
		return Vector2(line_of(section), section.center())
	return Vector2(section.center(), north_y if run == TOP else south_y)


func outward(section: SiegeSegment) -> Vector2:
	match run_of(section):
		TOP:
			return Vector2.UP
		REAR:
			return Vector2.LEFT
	return Vector2.DOWN


func position_on(section: SiegeSegment, along: float, offset: float = 0.0) -> Vector2:
	var delta := along - section.center()
	var tangent := Vector2.DOWN if run_of(section) == REAR else Vector2.RIGHT
	return center(section) + tangent * delta + outward(section) * offset


func rect(section: SiegeSegment) -> Rect2:
	return _rect_for(section, section.band)


func _rect_for(section: SiegeSegment, band: Vector2) -> Rect2:
	var run := run_of(section)
	var size := band.y - band.x
	if run == REAR:
		var line := line_of(section)
		return Rect2(line - half_width, band.x, half_width * 2.0 + rear_x - line, size)
	var y := north_y if run == TOP else south_y
	return Rect2(band.x, y - half_width, size, half_width * 2.0)


## Original masonry is not a free build footprint, even if damaged.
func overlaps_foundation(area: Rect2) -> bool:
	var margin := half_width
	if (
		area.position.x > rear_x + margin
		and area.position.y > north_y + margin
		and area.end.y < south_y - margin
	):
		return false
	for piece in pieces:
		if rect(piece).intersects(area):
			return true
	return false


func blocks_line(a: Vector2, b: Vector2) -> bool:
	return crossing(a, b) < 1.0


func crossing(a: Vector2, b: Vector2) -> float:
	return _first_contact(a, b, 0.0)


## Held buildings/keep must not attract melee strikes through a closed rear wall.
func outside(point: Vector2) -> bool:
	return point.x < rear_x or point.y < north_y or point.y > south_y


func nearby_wall(point: Vector2, reach: float) -> SiegeSegment:
	var best := reach * reach
	var chosen: SiegeSegment
	if point.x > rear_x + reach and point.y > north_y + reach and point.y < south_y - reach:
		return null
	for piece in pieces:
		if piece.hp <= 0 or piece.captured:
			continue
		var face := closest_face(piece, point)
		if piece.gate and piece.passable():
			continue
		var distance := face.distance_squared_to(point)
		if distance <= best:
			best = distance
			chosen = piece
	return chosen


func closest_face(piece: SiegeSegment, point: Vector2) -> Vector2:
	var area := rect(piece)
	return point.clamp(area.position, area.end)


func ground_step(a: Vector2, b: Vector2, radius: float) -> Vector2:
	var time := _first_contact(a, b, radius)
	if time >= 1.0:
		return b
	return a.lerp(b, maxf(0.0, time - CLEARANCE / maxf(CLEARANCE, a.distance_to(b))))


## Rear traffic uses whichever of the two available gates is actually reachable. The front
## controller still owns the attack lanes, so adding a ring does not renumber siege objectives.
func ground_goal(a: Vector2, b: Vector2, radius: float) -> Vector2:
	if _west_field and absf(a.x - rear_x) < half_width + radius:
		var exit := _rear_exit(a, b, radius)
		if exit.is_finite():
			return exit
	if _first_contact(a, b, radius) >= 1.0:
		return b
	if (a.x < rear_x) == (b.x < rear_x):
		if a.x < rear_x - half_width and not bastion_blocks.is_empty():
			var around := _around_salient(a, b, radius)
			if around.is_finite():
				return around
		return _out_of_run(a, b, radius)
	var best := INF
	var waypoint := b
	var side := -1.0 if a.x < rear_x else 1.0
	var clearance := half_width + radius + 4.0
	for index in _rear_passages.indices:
		var gate := segment(index)
		if _west_field:
			if not _rear_passable(gate, radius):
				continue
		elif not gate.gate or not gate.passable() or opening <= radius:
			continue
		var entry := center(gate) + Vector2(side * clearance, 0.0)
		var exit := entry - Vector2(side * clearance * 2.0, 0.0)
		var gap := _half_gap(gate) if _west_field else opening
		if absf(a.x - rear_x) <= clearance + 6.0 and absf(a.y - gate.center()) < gap - radius:
			entry = exit
		var via := entry
		if _first_contact(a, entry, radius) < 1.0:
			if side > 0.0 or bastion_blocks.is_empty():
				continue
			via = _around_salient(a, entry, radius)
			if not via.is_finite():
				continue
		var score := a.distance_to(via) + via.distance_to(entry) + exit.distance_to(b)
		if score < best:
			best = score
			waypoint = via
	return waypoint


## The next corner of the taut line that leads from [param a] to [param b] round the outside
## of the salients: of the corners on the way, the one that turns the walker outwards most, so
## the line to it is always clear. INF when none stands in the way.
func _around_salient(a: Vector2, b: Vector2, radius: float) -> Vector2:
	var margin := radius + 8.0
	var way := 1.0 if b.y >= a.y else -1.0
	var best := (a.x - b.x) / maxf(absf(b.y - a.y), 0.01)
	var chosen := Vector2.INF
	for block in bastion_blocks:
		var x := block.position.x - margin
		for y: float in [block.position.y - margin, block.end.y + margin]:
			var ahead := (y - a.y) * way
			var out := a.x - x
			if ahead <= 0.0 and (ahead < -margin or out <= SALIENT_REACHED):
				continue  # behind, and not the face this body stands against
			if Vector2(x, y).distance_squared_to(a) <= 1.0:
				continue
			if (y - b.y) * way > (margin if x < b.x else 0.0):
				continue
			var turn := out / maxf(ahead, 0.01)
			if turn > best:
				best = turn
				chosen = Vector2(x, y)
	return chosen


## Keep units in the current opening until their bodies clear the masonry. Without
## this, rear files tried to re-form laterally while still within the gate's shoulders.
func _rear_exit(a: Vector2, b: Vector2, radius: float) -> Vector2:
	var piece := rear_section_at(a.y)
	if not _rear_passable(piece, radius):
		return Vector2.INF
	var extent := half_width + radius
	var room := _half_gap(piece) - radius
	if absf(a.y - piece.center()) > room:
		return Vector2.INF
	if absf(b.x - rear_x) <= extent and absf(b.y - piece.center()) <= room:
		return b
	var side := -1.0 if b.x < rear_x else 1.0
	return Vector2(rear_x + side * (extent + 4.0), piece.center())


func rear_passage(a: Vector2, b: Vector2, radius: float) -> SiegeSegment:
	var best: SiegeSegment
	var score := INF
	for index in _rear_passages.indices:
		var section := segment(index)
		if not _rear_passable(section, radius):
			continue
		var point := center(section)
		var cost := a.distance_to(point) + point.distance_to(b)
		if cost < score:
			score = cost
			best = section
	return best


func _rear_passable(section: SiegeSegment, radius: float) -> bool:
	return run_of(section) == REAR and section.passable() and _half_gap(section) > radius


func _half_gap(section: SiegeSegment) -> float:
	var half := (section.band.y - section.band.x) * 0.5
	return minf(opening, half) if section.gate and section.hp > 0 else half


## A way from inside the band of the north or south run that runs into it (a breach in the
## corner section of the front wall opens onto the run's masonry) first steps out of the band,
## along the front wall, towards [param b]. 0.21.0, the double-wall audit: attackers stood in
## that breach for minutes, the straight way to the keep blocked at every step.
func _out_of_run(a: Vector2, b: Vector2, radius: float) -> Vector2:
	var margin := half_width + radius + CLEARANCE + 2.0
	var out := b
	if a.y < north_y + margin and b.y > a.y:
		out = Vector2(a.x, north_y + margin)
	elif a.y > south_y - margin and b.y < a.y:
		out = Vector2(a.x, south_y - margin)
	if a.distance_to(out) <= 1.0 or _first_contact(a, out, radius) < 1.0:
		return b
	return out


func _first_contact(a: Vector2, b: Vector2, radius: float) -> float:
	var margin := half_width + radius
	if (
		minf(a.x, b.x) > rear_x + margin
		and minf(a.y, b.y) > north_y + margin
		and maxf(a.y, b.y) < south_y - margin
	):
		return 1.0
	var min_x := minf(a.x, b.x)
	var max_x := maxf(a.x, b.x)
	var min_y := minf(a.y, b.y)
	var max_y := maxf(a.y, b.y)
	var best := 1.0
	if min_y <= north_y + margin and max_y >= north_y - margin:
		best = minf(best, _run_contact(a, b, radius, 0, side_pieces, min_x, max_x))
	if min_x <= rear_x + margin and max_x >= rear_x - margin - _deepest:
		best = minf(best, _run_contact(a, b, radius, side_pieces, _rear_count, min_y, max_y))
	if min_y <= south_y + margin and max_y >= south_y - margin:
		best = minf(
			best, _run_contact(a, b, radius, side_pieces + _rear_count, side_pieces, min_x, max_x)
		)
	return best


## Broad phase: only check pieces whose expanded band overlaps the swept bounds. Keep a
## conservative neighbour at both edges for round-off and shared seams.
func _run_contact(
	a: Vector2, b: Vector2, radius: float, offset: int, count: int, low: float, high: float
) -> float:
	var start := pieces[offset].band.x
	var end := pieces[offset + count - 1].band.y
	if high < start - radius or low > end + radius:
		return 1.0
	var span := (end - start) / float(count)
	var first := maxi(0, floori((low - radius - start) / span) - 1)
	var last := mini(count - 1, floori((high + radius - start) / span) + 1)
	var best := 1.0
	for local in range(first, last + 1):
		var piece := pieces[offset + local]
		if piece.hp <= 0:
			continue
		if piece.gate and piece.passable():
			var gap := minf(opening, (piece.band.y - piece.band.x) * 0.5)
			var left := Vector2(piece.band.x, piece.center() - gap)
			var right := Vector2(piece.center() + gap, piece.band.y)
			best = minf(best, _contact(a, b, _rect_for(piece, left).grow(radius)))
			best = minf(best, _contact(a, b, _rect_for(piece, right).grow(radius)))
		else:
			best = minf(best, _contact(a, b, rect(piece).grow(radius)))
	return best


static func _contact(a: Vector2, b: Vector2, area: Rect2) -> float:
	# An already occupied band must not pin a soldier when the route exits it.
	if area.has_point(a):
		return 0.0 if area.grow(-CLEARANCE).has_point(b) else 1.0
	var near := 0.0
	var far := 1.0
	var delta := b - a
	for axis in 2:
		if is_zero_approx(delta[axis]):
			if a[axis] <= area.position[axis] or a[axis] >= area.end[axis]:
				return 1.0
			continue
		var first := (area.position[axis] - a[axis]) / delta[axis]
		var last := (area.end[axis] - a[axis]) / delta[axis]
		near = maxf(near, minf(first, last))
		far = minf(far, maxf(first, last))
		if near >= far:
			return 1.0
	return near
