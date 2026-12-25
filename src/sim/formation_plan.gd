class_name FormationPlan
extends RefCounted
## Deterministic destinations shared by movement commands and the order preview.

enum Arrangement { LINE, COLUMN, WEDGE, SQUARE }

const GAP: float = 10.0


class Placement:
	extends RefCounted
	var squad: SimSquad
	var point: Vector2
	var facing: Vector2
	var files: int

	func _init(p_squad: SimSquad, p_point: Vector2, p_facing: Vector2, p_files: int = 0) -> void:
		squad = p_squad
		point = p_point
		facing = p_facing
		files = p_files

	func spacing() -> float:
		return squad.ground_front_spacing() if files > 0 else squad.spacing()

	func width() -> float:
		return spacing() * (files - 1) + squad.def.radius * 2.0 if files > 0 else squad.width()

	func depth() -> float:
		if files <= 0:
			return squad.back_extent()
		return ((squad.members.size() - 1) / files) * spacing() + squad.def.radius

	func slot(index: int) -> Vector2:
		var count := files if files > 0 else squad.files()
		var across := float(index % count) - float(count - 1) * 0.5
		var right := Vector2(-facing.y, facing.x)
		return point + (right * across - facing * (index / count)) * spacing()


static func collect(world: SimWorld, ids: PackedInt32Array) -> Array[SimSquad]:
	var squads: Array[SimSquad] = []
	for id in ids:
		var squad := world.get_squad(id)
		if squad != null and squad.is_alive() and not squads.has(squad):
			squads.append(squad)
	return squads


static func can_wedge(squads: Array[SimSquad]) -> bool:
	for squad in squads:
		if not squad.def.has_tag(&"cavalry"):
			return false
	return true


static func has_shields(squads: Array[SimSquad]) -> bool:
	for squad in squads:
		if not squad.def.has_tag(&"shield"):
			return false
	return true


static func center_of(squads: Array[SimSquad], queued: bool = false) -> Vector2:
	var center := Vector2.ZERO
	for squad in squads:
		center += squad.planning_position(queued)
	return center / float(squads.size()) if not squads.is_empty() else center


static func move(
	world: SimWorld, ids: PackedInt32Array, point: Vector2, arrangement: Arrangement, queued: bool
) -> Array[Placement]:
	var squads := collect(world, ids)
	if squads.is_empty():
		return []
	var center := world.clamp_to_field(point)
	var origin := center_of(squads, queued)
	var facing := (center - origin).normalized()
	if center.distance_squared_to(origin) <= 1.0:
		facing = _average_facing(squads, queued)
	var plan: Array[Placement] = []
	match arrangement:
		Arrangement.COLUMN:
			plan = _column(squads, center, facing, queued)
		Arrangement.WEDGE:
			plan = _wedge(squads, center, facing, queued)
		Arrangement.SQUARE:
			plan = _square(squads, center, facing, queued)
		_:
			plan = _battlefield_line(squads, center, facing, queued, 0.0, world.bounds.size)
	_fit_to_field(plan, world.bounds)
	return plan


static func drawn_line(
	world: SimWorld,
	ids: PackedInt32Array,
	start: Vector2,
	end: Vector2,
	queued: bool,
	resize: bool = false
) -> Array[Placement]:
	var squads := collect(world, ids)
	if squads.is_empty():
		return []
	var center := world.clamp_to_field(start * 0.5 + end * 0.5)
	var lateral := (end - start).normalized()
	if not lateral.is_finite() or lateral.is_zero_approx():
		return move(world, ids, center, Arrangement.LINE, queued)
	var facing := Vector2(lateral.y, -lateral.x)
	var direction := center - center_of(squads, queued)
	if facing.dot(direction) < -0.001:
		facing = -facing
	var span := start.distance_to(end)
	if resize:
		var resized := _resized_line(squads, center, facing, queued, span, world.bounds.size)
		if _fit_resized_to_field(resized, world.bounds):
			return resized
		return []
	var plan := _battlefield_line(squads, center, facing, queued, span, world.bounds.size)
	_fit_to_field(plan, world.bounds)
	return plan


static func _resized_line(
	squads: Array[SimSquad],
	center: Vector2,
	facing: Vector2,
	queued: bool,
	span: float,
	field_size: Vector2
) -> Array[Placement]:
	var right := Vector2(-facing.y, facing.x)
	_sort_along(squads, right, queued)
	var capacity := minf(
		field_size.x / maxf(absf(right.x), 0.001), field_size.y / maxf(absf(right.y), 0.001)
	)
	span = clampf(span, 1.0, capacity * 0.85)
	var bodies := 0
	for squad in squads:
		bodies += squad.members.size()
	var rows: Array[Array] = [[]]
	var used := 0.0
	var usable := maxf(0.0, span - GAP * (squads.size() - 1))
	for squad in squads:
		var spacing := squad.ground_front_spacing()
		var share := usable * squad.members.size() / maxi(1, bodies)
		var intervals := floori(maxf(0.0, share - 2.0 * squad.def.radius) / spacing)
		var files := mini(1 + intervals, squad.members.size())
		var place := Placement.new(squad, center, facing, files)
		if used > 0.0 and used + place.width() > span:
			rows.append([])
			used = 0.0
		var row: Array = rows.back()
		row.append(place)
		used += place.width() + GAP
	return _position_rows(rows, center, facing, right)


static func _position_rows(
	rows: Array[Array], center: Vector2, facing: Vector2, right: Vector2
) -> Array[Placement]:
	var plan: Array[Placement] = []
	var rear := 0.0
	for row in rows:
		var width := GAP * float(row.size() - 1)
		var front := 0.0
		var depth := 0.0
		for place: Placement in row:
			width += place.width()
			front = maxf(front, place.squad.def.radius)
			depth = maxf(depth, place.depth())
		var left := -width * 0.5
		var line := center - facing * (rear + front)
		for place: Placement in row:
			place.point = line + right * (left + place.width() * 0.5)
			left += place.width() + GAP
			plan.append(place)
		rear += front + depth + GAP
	return plan


## If the field cannot hold every squad on one front, deploy the excess behind it.
static func _battlefield_line(
	squads: Array[SimSquad],
	center: Vector2,
	facing: Vector2,
	queued: bool,
	span: float,
	field_size: Vector2
) -> Array[Placement]:
	var right := Vector2(-facing.y, facing.x)
	var depth := 0.0
	var front := 0.0
	for squad in squads:
		depth = maxf(depth, squad.back_extent())
		front = maxf(front, squad.def.radius)
	var available := field_size - facing.abs() * (depth + front)
	var horizontal := INF if is_zero_approx(right.x) else available.x / absf(right.x)
	var vertical := INF if is_zero_approx(right.y) else available.y / absf(right.y)
	var capacity := minf(horizontal, vertical)
	var frontage := minf(span, capacity)
	if _width_of(squads) + GAP * float(squads.size() - 1) <= capacity:
		return _line(squads, center, facing, queued, frontage)
	_sort_along(squads, right, queued)
	var plan: Array[Placement] = []
	var row: Array[SimSquad] = []
	var row_center := center
	var used := 0.0
	for squad in squads:
		if not row.is_empty() and used + squad.width() > capacity:
			plan.append_array(_line(row, row_center, facing, queued, frontage))
			row_center -= facing * (depth + front + GAP)
			row.clear()
			used = 0.0
		row.append(squad)
		used += squad.width() + GAP
	plan.append_array(_line(row, row_center, facing, queued, frontage))
	return plan


static func _line(
	squads: Array[SimSquad], center: Vector2, facing: Vector2, queued: bool, span: float = 0.0
) -> Array[Placement]:
	var right := Vector2(-facing.y, facing.x)
	_sort_along(squads, right, queued)
	var width := _width_of(squads)
	var gaps := GAP * float(squads.size() - 1)
	var scale := maxf(1.0, (span - gaps) / width)
	var offset := -(width * scale + gaps) * 0.5
	var plan: Array[Placement] = []
	for squad in squads:
		var half := squad.width() * scale * 0.5
		plan.append(Placement.new(squad, center + right * (offset + half), facing))
		offset += half * 2.0 + GAP
	return plan


static func _column(
	squads: Array[SimSquad], center: Vector2, facing: Vector2, queued: bool
) -> Array[Placement]:
	_sort_along(squads, -facing, queued)
	var plan: Array[Placement] = []
	var depth := 0.0
	for squad in squads:
		if not plan.is_empty():
			depth += squad.def.radius
		plan.append(Placement.new(squad, center - facing * depth, facing))
		depth += squad.back_extent() + GAP
	var shift := (plan[0].point - plan[plan.size() - 1].point) * 0.5
	for placement in plan:
		placement.point += shift
	return plan


static func _wedge(
	squads: Array[SimSquad], center: Vector2, facing: Vector2, queued: bool
) -> Array[Placement]:
	var right := Vector2(-facing.y, facing.x)
	_sort_along(squads, right, queued)
	var width := _width_of(squads) + GAP * float(squads.size() - 1)
	var offset := -width * 0.5
	var plan: Array[Placement] = []
	var middle := (squads.size() - 1) / 2
	for index in squads.size():
		var squad := squads[index]
		var lateral := offset + squad.width() * 0.5
		var depth := absf(lateral) * 0.65 if index != middle else 0.0
		plan.append(Placement.new(squad, center + right * lateral - facing * depth, facing))
		offset += squad.width() + GAP
	return plan


static func _square(
	squads: Array[SimSquad], center: Vector2, facing: Vector2, queued: bool
) -> Array[Placement]:
	if squads.size() == 1:
		return [Placement.new(squads[0], center, facing)]
	var origin := center_of(squads, queued)
	squads.sort_custom(
		func(a: SimSquad, b: SimSquad) -> bool:
			var angle_a := _square_angle(a.planning_position(queued) - origin, facing)
			var angle_b := _square_angle(b.planning_position(queued) - origin, facing)
			return angle_a < angle_b if angle_a != angle_b else a.id < b.id
	)
	var sides: Array[Array] = []
	var depth := 0.0
	for squad in squads:
		depth = maxf(depth, squad.back_extent())
	var start := 0
	var widest := 0.0
	for side in 4:
		var count := squads.size() / 4 + int(side < squads.size() % 4)
		var side_squads := squads.slice(start, start + count)
		sides.append(side_squads)
		widest = maxf(widest, _width_of(side_squads) + GAP * float(maxi(0, count - 1)))
		start += count
	var radius := widest * 0.5 + depth + GAP
	var plan: Array[Placement] = []
	for side in sides.size():
		var side_squads: Array[SimSquad] = sides[side]
		if side_squads.is_empty():
			continue
		var outward := SteadyAngle.rotated(facing, side * PI * 0.5)
		plan.append_array(_line(side_squads, center + outward * radius, outward, queued))
	return plan


static func _square_angle(offset: Vector2, facing: Vector2) -> float:
	return (
		fposmod(SteadyAngle.between(facing, offset) + PI * 0.25, TAU)
		if not offset.is_zero_approx()
		else 0.0
	)


static func _width_of(squads: Array[SimSquad]) -> float:
	var width := 0.0
	for squad in squads:
		width += squad.width()
	return width


static func _average_facing(squads: Array[SimSquad], queued: bool) -> Vector2:
	var direction := Vector2.ZERO
	for squad in squads:
		var tail: SquadOrder = (
			squad.order_queue.back() if queued and not squad.order_queue.is_empty() else null
		)
		if tail != null:
			direction += tail.facing
		elif queued and squad.order != SimSquad.Order.NONE:
			direction += squad.order_facing
		else:
			direction += squad.facing
	return squads[0].facing if direction.is_zero_approx() else direction.normalized()


static func _sort_along(squads: Array[SimSquad], axis: Vector2, queued: bool) -> void:
	squads.sort_custom(
		func(a: SimSquad, b: SimSquad) -> bool:
			var da := a.planning_position(queued).dot(axis)
			var db := b.planning_position(queued).dot(axis)
			return da < db if da != db else a.id < b.id
	)


## A resized frontage is atomic: translate the whole footprint or reject it rather
## than clamping several squad anchors onto the same edge. Check the first and last
## slots of the populated ranks; an incomplete rear rank has a shorter extent.
static func _fit_resized_to_field(plan: Array[Placement], field: Rect2) -> bool:
	var minimum := Vector2.INF
	var maximum := -Vector2.INF
	for place in plan:
		var last := place.squad.members.size() - 1
		var first_rear := last - last % place.files
		var radius := Vector2.ONE * place.squad.def.radius
		for index: int in [
			0,
			place.files - 1,
			maxi(0, first_rear - place.files),
			maxi(0, first_rear - 1),
			first_rear,
			last
		]:
			var point := place.slot(index)
			minimum = minimum.min(point - radius)
			maximum = maximum.max(point + radius)
	var size := maximum - minimum
	if size.x > field.size.x or size.y > field.size.y:
		return false
	var shift := Vector2(
		_fit_axis(minimum.x, maximum.x, field.position.x, field.end.x),
		_fit_axis(minimum.y, maximum.y, field.position.y, field.end.y)
	)
	for place in plan:
		place.point += shift
	return true


## Keep the layout intact at field edges whenever the whole group can fit.
static func _fit_to_field(plan: Array[Placement], field: Rect2) -> void:
	var minimum := Vector2.INF
	var maximum := -Vector2.INF
	for placement in plan:
		var squad := placement.squad
		var facing := placement.facing
		var right := Vector2(-facing.y, facing.x)
		var side := right.abs() * placement.width() * 0.5
		var front := placement.point + facing * squad.def.radius
		var back := placement.point - facing * placement.depth()
		minimum = minimum.min(front.min(back) - side)
		maximum = maximum.max(front.max(back) + side)
	var offset := Vector2(
		_fit_axis(minimum.x, maximum.x, field.position.x, field.end.x),
		_fit_axis(minimum.y, maximum.y, field.position.y, field.end.y)
	)
	for placement in plan:
		placement.point = (placement.point + offset).clamp(field.position, field.end)


static func _fit_axis(low: float, high: float, field_low: float, field_high: float) -> float:
	if high - low > field_high - field_low:
		return (field_low + field_high - low - high) * 0.5
	return clampf(0.0, field_low - low, field_high - high)
