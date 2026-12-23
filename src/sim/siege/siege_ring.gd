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
## The keep has a ring of walls of its own in the court, its ways out in the middle of each side.
var ringed: bool = false
## The box round all the ground inside the walls: the courtyard and the rooms of the side walls
## that swell out of it (see holds).
var yard: Rect2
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
## line of its run, then px along the module; CastleShape.seats). Empty: the curtain's two ranks.
var seats := PackedFloat32Array()
## Solid bastion bodies (field rects), for drawing and dressing.
var bastion_blocks: Array[Rect2] = []
## The act whose castle shape the ring wears (0: the default curtain).
var shape_id: int = 0
## Per module of the whole ring: x = how far its wall line stands out of the straight curtain,
## y = how much deeper than the curtain its masonry reaches back (CastleShape.swells; a rear
## bastion's depth is its salient). Only the side walls' lines move.
var swell := PackedVector2Array()
var _swollen: bool = false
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
	yard = courtyard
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
	swell.resize(pieces.size())


## Gives the rear curtain the gates and bastions of [param shape] (null: the default two gates,
## no bastions). Call before the fort's saved state is applied: a module that changes between
## wall and gate starts whole, with the hit points of its new kind.
func reshape(shape: CastleShape, id: int, catalog: SiegeCatalog) -> void:
	var plain := PackedInt32Array([_first_gate, _rear_count - 1 - _first_gate])
	var gates := plain if shape == null else shape.rear_gates
	shape_id = id if shape != null else 0
	ringed = shape != null and shape.inner.size() >= 16
	_deepest = 0.0
	yard = courtyard
	_swollen = false
	swell.fill(Vector2.ZERO)
	bastion_blocks.clear()
	seats = shape.seats(side_pieces, _rear_count) if shape != null else PackedFloat32Array()
	for local in pieces.size():
		pieces[local].bare = shape != null and seats[local * 4] == CastleShape.CLOSED
		pieces[local].closed = shape != null and CastleShape.behind_a_tower(seats, local)
	for local in side_pieces if shape == null else 0:
		pieces[local].make_gate(false, catalog)
		pieces[side_pieces + _rear_count + local].make_gate(false, catalog)
	for local in side_pieces if shape != null else 0:
		var south := side_pieces + _rear_count + local
		swell[local] = shape.swell("north", local)
		swell[south] = shape.swell("south", local)
		_swollen = _swollen or swell[local] != Vector2.ZERO or swell[south] != Vector2.ZERO
		pieces[local].make_gate(local == shape.side_gate, catalog)
		pieces[south].make_gate(local == shape.side_gate, catalog)
		var band := ground_band_of(local)
		yard = yard.merge(Rect2(yard.position.x, band.x, yard.size.x, band.y - band.x))
	for local in _rear_count:
		var piece := pieces[side_pieces + local]
		piece.make_gate(local in gates, catalog)
		salient[local] = shape.reach(local) if shape != null else 0.0
		swell[side_pieces + local].y = salient[local]
		_deepest = maxf(_deepest, salient[local])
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
	var place := (section.index - _first) * 4 + index
	var along := section.band.x + seats[pieces.size() * 4 + place]
	var out := seats[place]
	match run_of(section):
		TOP:
			return Vector2(along, north_y - out)
		REAR:
			return Vector2(rear_x - out, along)
	return Vector2(along, south_y + out)


## How much deeper than the curtain the masonry of [param section] reaches back.
func depth_of(section: SiegeSegment) -> float:
	return swell[section.index - _first].y


## The line of [param section]'s wall walk: x of a rear module, y of a side one.
func wall_line(section: SiegeSegment) -> float:
	match run_of(section):
		TOP:
			return north_y - swell[section.index - _first].x
		REAR:
			return line_of(section)
	return south_y + swell[section.index - _first].x


## The side module over field x [param x] of the [param north] (or the south) wall.
func side_section_at(x: float, north: bool) -> SiegeSegment:
	var local := clampi(floori((x - pieces[0].band.x) / module_span), 0, side_pieces - 1)
	return pieces[local if north else side_pieces + _rear_count + local]


## Where the ground of the castle begins behind the side walls at field x [param x]:
## x = the inner face of the north wall, y = of the south one.
func ground_band(x: float) -> Vector2:
	if not _swollen:
		return Vector2(north_y + half_width, south_y - half_width)
	return ground_band_of(clampi(floori((x - pieces[0].band.x) / module_span), 0, side_pieces - 1))


func ground_band_of(module: int) -> Vector2:
	var top := pieces[module]
	var low := pieces[side_pieces + _rear_count + module]
	return Vector2(
		wall_line(top) + half_width + depth_of(top), wall_line(low) - half_width - depth_of(low)
	)


## Whether all of [param area] is ground inside the walls: the straight courtyard and the
## rooms of the side walls that swell out of it.
func holds(area: Rect2) -> bool:
	if courtyard.encloses(area):
		return true
	if area.position.x < courtyard.position.x or area.end.x > courtyard.end.x:
		return false
	var x := area.position.x
	while true:
		var band := ground_band(x)
		if area.position.y < band.x or area.end.y > band.y:
			return false
		if x >= area.end.x:
			return true
		x = minf(area.end.x, x + module_span)
	return false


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
	return Vector2(section.center(), wall_line(section))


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
	var y := wall_line(section) - half_width
	var deep := depth_of(section)
	return Rect2(band.x, y if run == TOP else y - deep, size, half_width * 2.0 + deep)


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
	if point.x < rear_x:
		return true
	if not _swollen or (point.y >= north_y and point.y <= south_y):
		return point.y < north_y or point.y > south_y
	var section := side_section_at(point.x, point.y < north_y)
	return (point.y < wall_line(section)) == (point.y < north_y)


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
	var round := _around_swell(a, b, radius)
	if (a.x < rear_x) == (b.x < rear_x):
		if round.is_finite():
			return round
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
			if side > 0.0:
				via = _around_swell(a, entry, radius)
			elif bastion_blocks.is_empty():
				continue
			else:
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


## The next corner of the taut line from [param a] to [param b] within a room that a side wall
## makes by swelling out of the curtain (the same rule as _around_salient, seen from inside).
## INF when neither end is in such a room or nothing stands in the way.
func _around_swell(a: Vector2, b: Vector2, radius: float) -> Vector2:
	if not _swollen or a.x < rear_x:
		return Vector2.INF
	var line := half_width + radius
	for from: Vector2 in [a, b]:
		if from.y < north_y + line:
			return _around_side(a, b, radius, true)
		if from.y > south_y - line:
			return _around_side(a, b, radius, false)
	return Vector2.INF


func _around_side(a: Vector2, b: Vector2, radius: float, north: bool) -> Vector2:
	var margin := radius + 8.0
	var into := 1.0 if north else -1.0
	var way := 1.0 if b.x >= a.x else -1.0
	var best := (b.y - a.y) * into / maxf(absf(b.x - a.x), 0.01)
	var chosen := Vector2.INF
	var first := 0 if north else side_pieces + _rear_count
	for local in range(first, first + side_pieces):
		var piece := pieces[local]
		var y := wall_line(piece) + into * (half_width + swell[local].y + margin)
		for x: float in [piece.band.x - margin, piece.band.y + margin]:
			var ahead := (x - a.x) * way
			var out := (y - a.y) * into
			if ahead <= 0.0 and (ahead < -margin or out <= SALIENT_REACHED):
				continue
			if Vector2(x, y).distance_squared_to(a) <= 1.0:
				continue
			if (x - b.x) * way > (margin if (y - b.y) * into > 0.0 else 0.0):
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
	if min_y <= north_y + margin and (_swollen or max_y >= north_y - margin):
		best = minf(best, _run_contact(a, b, radius, 0, side_pieces, min_x, max_x))
	if min_x <= rear_x + margin and max_x >= rear_x - margin - _deepest:
		best = minf(best, _run_contact(a, b, radius, side_pieces, _rear_count, min_y, max_y))
	if (_swollen or min_y <= south_y + margin) and max_y >= south_y - margin:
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
