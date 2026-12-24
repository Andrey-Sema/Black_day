class_name PostBlocks
extends RefCounted
## Squads posted on the ground as blocks (playtest 0.37.2: "let me set them side by side"):
## every squad takes the room its own ranks need and stands right beside its neighbours. The
## order (CampaignDeployment.post) and the preview (RangeRings.draw_posts) ask the same plan.

## Air between two blocks (px): their men's bodies must not touch.
const GAP: float = 2.0
## A block dropped this close to its neighbour (px) is drawn up to it.
const SNAP: float = 26.0
## Places tried for one block before it stays where it was asked for.
const TRIES: int = 400

static var _boxes: Dictionary[String, Rect2] = {}


## The ground [param fit] men of [param def] cover facing [param facing], about their anchor.
static func box(db: GameDB, def: UnitDef, fit: int, facing: Vector2) -> Rect2:
	var key := "%d/%s/%d/%s" % [db.get_instance_id(), def.id, fit, facing]
	if _boxes.has(key):
		return _boxes[key]
	var shape := shape_of(db, def, fit, facing)
	var area := Rect2()
	for index in shape.members.size():
		var body := Rect2(shape.slot_position(index), Vector2.ZERO).grow(def.radius)
		area = area.merge(body) if index > 0 else body
	_boxes[key] = area
	return area


## A squad in its morning ranks that belongs to no world, its anchor at the origin.
static func shape_of(db: GameDB, def: UnitDef, fit: int, facing: Vector2) -> SimSquad:
	var shape := SimSquad.new(-1, 0, def, Vector2.ZERO, facing)
	for index in maxi(1, fit):
		var member := SimUnit.new(-1, def, 0, Vector2.ZERO)
		member.slot_index = index
		shape.members.append(member)
	shape.set_formation(FormationDef.Kind.TIGHT, db.formations[FormationDef.Kind.TIGHT])
	return shape


## Anchors for the squads of [param rows] posted together at [param point]: files along the
## front they face, the next file behind when the ground is full, none on another squad.
static func plan(
	state: CampaignState, db: GameDB, siege: SiegeBattle, rows: Array[Dictionary], point: Vector2
) -> PackedVector2Array:
	var wall := siege.fortress
	var facing := CampaignDeployment.facing_at(wall, point)
	var boxes := _of(db, rows, facing)
	var field := GroundPosts.lane(_half(wall, point), point, GroundPosts.walls_of(siege.works))
	return arrange(field, boxes, _taken(state, db, siege, rows), point, facing)


## The same squads along the line drawn from [param from] to [param to].
static func plan_line(
	state: CampaignState,
	db: GameDB,
	siege: SiegeBattle,
	rows: Array[Dictionary],
	from: Vector2,
	to: Vector2
) -> PackedVector2Array:
	var wall := siege.fortress
	var middle := CampaignDeployment.facing_at(wall, (from + to) * 0.5)
	var along := from.direction_to(to) if not from.is_equal_approx(to) else _side(middle)
	var taken := _taken(state, db, siege, rows)
	var posts := PackedVector2Array()
	for index in rows.size():
		var share := float(index) / (rows.size() - 1) if rows.size() > 1 else 0.5
		var want := (from + to) * 0.5 + along * from.distance_to(to) * (share - 0.5)
		var facing := CampaignDeployment.facing_at(wall, want)
		var area := _of(db, [rows[index]], facing)[0]
		posts.append(settle(_half(wall, want), area, want, taken))
		taken.append(Rect2(area.position + posts[index], area.size))
	return posts


static func arrange(
	field: Rect2, boxes: Array[Rect2], taken: Array[Rect2], point: Vector2, facing: Vector2
) -> PackedVector2Array:
	var posts := PackedVector2Array()
	var side := _side(facing)
	var room := maxf(1.0, absf(field.size.dot(side)))
	var busy := taken.duplicate()
	var first := 0
	var behind := 0.0
	while first < boxes.size():
		# One file: as many blocks as the ground takes, its middle at the click.
		var last := first
		var length := 0.0
		var deep := 0.0
		while last < boxes.size():
			var wide := absf(boxes[last].size.dot(side)) + GAP
			if last > first and length + wide > room:
				break
			length += wide
			deep = maxf(deep, absf(boxes[last].size.dot(facing)) + GAP)
			last += 1
		var at := -length * 0.5
		for index in range(first, last):
			var block := boxes[index]
			var wide := absf(block.size.dot(side)) + GAP
			var middle := block.get_center().dot(side)
			var want := point - facing * behind + side * (at + wide * 0.5 - middle)
			var post := settle(field, block, want, busy)
			posts.append(post)
			busy.append(Rect2(block.position + post, block.size))
			at += wide
		behind += deep
		first = last
	return posts


## The ground round [param point] where squads look the way they do at the point: the ranks of
## a squad across the middle of the court would turn about and lie on its neighbour.
static func _half(wall: SiegeFortress, point: Vector2) -> Rect2:
	var field := CampaignDeployment.deployment_space(wall, point)
	if not wall.west_field or CampaignDeployment.outside(wall, point):
		return field
	var middle := wall.courtyard_bounds().get_center().x
	var from := field.position.x
	var to := field.end.x
	if point.x < middle:
		to = clampf(middle - 1.0, from, to)
	else:
		from = clampf(middle, from, to)
	return Rect2(from, field.position.y, to - from, field.size.y)


## The free anchor nearest to [param near] for the block [param area] on [param ground]: a block
## in the way is passed on the side that costs least, and a near neighbour is drawn up to.
static func settle(ground: Rect2, area: Rect2, near: Vector2, taken: Array[Rect2]) -> Vector2:
	var field := _anchors(ground, area)
	var want := near.clamp(field.position, field.end)
	var open: Array[Vector2] = [want]
	var seen: Dictionary[Vector2i, bool] = {Vector2i(want.round()): true}
	for _try in TRIES:
		if open.is_empty():
			break
		var best := 0
		for index in open.size():
			if open[index].distance_squared_to(want) < open[best].distance_squared_to(want):
				best = index
		var at := open[best]
		open.remove_at(best)
		var hit := _hit(area, at, taken)
		if hit < 0:
			return _drawn_up(field, area, at, taken)
		var other := taken[hit]
		var steps: Array[Vector2] = [
			Vector2(other.position.x - GAP - area.end.x, at.y),
			Vector2(other.end.x + GAP - area.position.x, at.y),
			Vector2(at.x, other.position.y - GAP - area.end.y),
			Vector2(at.x, other.end.y + GAP - area.position.y)
		]
		for step in steps:
			var cell := Vector2i(step.round())
			if not seen.has(cell) and step.clamp(field.position, field.end).is_equal_approx(step):
				seen[cell] = true
				open.append(step)
	return want


## Where the anchor may stand so that the whole block, its rear ranks too, is on the ground.
static func _anchors(ground: Rect2, area: Rect2) -> Rect2:
	var spare := CampaignDeployment.EDGE_MARGIN - GAP
	var from := ground.position.max(ground.position - Vector2.ONE * spare - area.position)
	var to := ground.end.min(ground.end + Vector2.ONE * spare - area.end)
	return Rect2(from, (to - from).max(Vector2.ZERO))


static func _hit(area: Rect2, at: Vector2, taken: Array[Rect2]) -> int:
	var here := Rect2(area.position + at, area.size).grow(GAP * 0.5 - 0.1)
	for index in taken.size():
		if taken[index].grow(GAP * 0.5 - 0.1).intersects(here):
			return index
	return -1


## Closes a gap of up to SNAP to the nearest neighbour, on one axis and then on the other.
static func _drawn_up(field: Rect2, area: Rect2, at: Vector2, taken: Array[Rect2]) -> Vector2:
	var post := at
	for axis: int in [Vector2.AXIS_Y, Vector2.AXIS_X]:
		var here := Rect2(area.position + post, area.size)
		var across := 1 - axis
		var shift := INF
		for other in taken:
			if (
				other.end[across] <= here.position[across]
				or other.position[across] >= here.end[across]
			):
				continue
			for gap: float in [
				other.end[axis] + GAP - here.position[axis],
				other.position[axis] - GAP - here.end[axis]
			]:
				if absf(gap) <= SNAP and absf(gap) < absf(shift):
					shift = gap
		if not is_finite(shift):
			continue
		var closer := post
		closer[axis] += shift
		if (
			closer.clamp(field.position, field.end).is_equal_approx(closer)
			and _hit(area, closer, taken) < 0
		):
			post = closer
	return post


## Ground nobody can be posted on: the other squads' posts, the works and the buildings.
static func _taken(
	state: CampaignState, db: GameDB, siege: SiegeBattle, rows: Array[Dictionary]
) -> Array[Rect2]:
	var taken: Array[Rect2] = []
	var wall := siege.fortress
	for row in state.roster:
		if row in rows or not row.has(CampaignDeployment.SPOT):
			continue
		var spot := CampaignDeployment.spot_of(row, wall)
		var def := _def(db, row)
		var fit := DataConvert.to_int(row.get("fit"))
		if def == null or fit <= 0 or not spot.is_finite():
			continue
		var area := box(db, def, fit, CampaignDeployment.facing_at(wall, spot))
		taken.append(Rect2(area.position + spot, area.size))
	taken.append_array(siege.works.solids())
	for building in siege.works.buildings:
		if building.hp > 0:
			taken.append(SiegeBuilding.footprint(building.point))
	return taken


static func _of(db: GameDB, rows: Array[Dictionary], facing: Vector2) -> Array[Rect2]:
	var boxes: Array[Rect2] = []
	for row in rows:
		var def := _def(db, row)
		var fit := maxi(1, DataConvert.to_int(row.get("fit")))
		boxes.append(box(db, def, fit, facing) if def != null else Rect2(-16, -16, 32, 32))
	return boxes


static func _def(db: GameDB, row: Dictionary) -> UnitDef:
	var kind := StringName(str(row.get("kind")))
	return db.get_unit(kind) if db.has_unit(kind) else null


static func _side(facing: Vector2) -> Vector2:
	return Vector2(absf(facing.y), absf(facing.x))
