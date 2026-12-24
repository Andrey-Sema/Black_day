class_name DefenderGround
extends RefCounted
## Deterministic ground mustering and descent. A slot is checked with the soldier's body
## radius, not just the formation anchor, before the whole squad is moved together.

const STEP: float = 44.0
const LOCAL_RINGS: int = 5


## Quote a full-strength new squad without inserting it into the world or allocating ids.
static func muster(
	world: SimWorld, def: UnitDef, desired: Vector2, keep_clear := Rect2()
) -> Vector2:
	var shape := SimSquad.new(-1, 0, def, desired, Vector2.RIGHT)
	for i in def.squad_size:
		var member := SimUnit.new(-1, def, 0, desired)
		member.slot_index = i
		shape.members.append(member)
	shape.set_formation(FormationDef.Kind.TIGHT, world.db.formations[FormationDef.Kind.TIGHT])
	return find(world, shape, desired, keep_clear)


## [param area]: the ground to look on (absent: the courtyard).
static func find(
	world: SimWorld, squad: SimSquad, desired: Vector2, keep_clear := Rect2(), area := Rect2()
) -> Vector2:
	if world.siege_squads != null and not area.has_area():
		var answer := world.siege_squads.landing(world, squad, desired, keep_clear)
		if not answer.is_empty():
			return Vector2(answer[2], answer[3]) if answer[1] != 0 else Vector2.INF
	var wall := world.siege.fortress
	var near: Array[SimUnit] = []
	var solids := _obstacles(world.siege, squad.def.radius)
	var courtyard := area if area.has_area() else wall.yard
	var origin := desired.clamp(
		courtyard.position + Vector2.ONE * squad.def.radius,
		Vector2(
			courtyard.end.x - (0.0 if area.has_area() else STEP), courtyard.end.y - squad.def.radius
		)
	)
	if _fits(world, squad, origin, near, keep_clear, area, solids):
		return origin
	for ring in range(1, LOCAL_RINGS + 1):
		for dy in range(-ring, ring + 1):
			for dx in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dy)) != ring:
					continue
				var at := origin + Vector2(dx, dy) * STEP
				if _fits(world, squad, at, near, keep_clear, area, solids):
					return at
	# A crowded rampart still needs a safe landing. Try the whole courtyard in fixed order.
	# While an army musters the court only fills up: what was full for the last squad of this
	# kind is full for the next one, so its search goes on from there (3000 men in seconds).
	var mustering := world.tick == 0 and not area.has_area()
	var kind := [squad.def.id, squad.members.size(), squad.formation, squad.facing, keep_clear]
	var key := str(kind) if mustering else ""
	var full: int = world.siege.full_ground.get(key, 0)
	var spot := -1
	var inner := courtyard.end.x - STEP
	var rows := floori(courtyard.size.y / STEP)
	var columns := floori((inner - courtyard.position.x) / STEP)
	for x in columns:
		for y in rows:
			spot += 1
			if spot < full:
				continue
			var at := Vector2(inner - x * STEP, courtyard.position.y + (y + 0.5) * STEP)
			if _fits(world, squad, at, near, keep_clear, area, solids):
				if mustering:
					world.siege.full_ground[key] = spot
				return at
	if mustering:
		world.siege.full_ground[key] = spot + 1
	return Vector2.INF


static func _fits(
	world: SimWorld,
	squad: SimSquad,
	at: Vector2,
	near: Array[SimUnit],
	keep_clear: Rect2,
	area: Rect2,
	solids: Array[Rect2]
) -> bool:
	var siege := world.siege
	var wall := siege.fortress
	var radius := squad.def.radius
	var outside := area.has_area()
	# The formation may trail behind the strip, never into the masonry or off the field.
	var ground := wall.field if wall.west_field else wall.bounds
	var safe := (ground if outside else wall.yard).grow(-radius)
	for member in squad.members:
		var point := at + squad.slot_position(member.slot_index) - squad.anchor
		if (
			not safe.has_point(point)
			or (not outside and not wall.holds(Rect2(point, Vector2.ZERO).grow(radius)))
			or (keep_clear.has_area() and keep_clear.grow(radius).has_point(point))
			or _blocked(solids, point)
			or (outside and _in_masonry(wall, point, radius))
		):
			return false
		near.clear()
		world.grid.query_radius(point, radius + world.max_body_radius, near)
		for other in near:
			if other.squad_id == squad.id or other.z > 0.0 or not other.is_alive():
				continue
			var gap := radius + other.def.radius
			if other.pos.distance_squared_to(point) < gap * gap:
				return false
	return true


static func _in_masonry(wall: SiegeFortress, point: Vector2, radius: float) -> bool:
	if point.x < wall.x + wall.half_width + radius and not wall.west_field:
		return true
	if wall.ring == null:
		return false
	for block in wall.ring.bastion_blocks:
		if block.grow(radius).has_point(point):
			return true
	if (
		point.x <= wall.ring.rear_x - wall.half_width - radius
		or point.x >= wall.x + wall.half_width + radius
	):
		return false
	# Between the front and the rear only the meadows outside the long walls are open ground.
	var north := wall.ring.side_section_at(point.x, true)
	var up := point.y < wall.ring.wall_line(north)
	var foot := wall.ring.wall_line(wall.ring.side_section_at(point.x, up))
	return absf(point.y - foot) < wall.half_width + radius or not wall.ring.outside(point)


## Works and standing buildings, grown by the body that must not touch them: read once for a
## whole search, which asks about thousands of points in a crowded court.
static func _obstacles(siege: SiegeBattle, radius: float) -> Array[Rect2]:
	var solids: Array[Rect2] = []
	for solid in siege.works.solids():
		solids.append(solid.grow(radius))
	for building in siege.works.buildings:
		if building.hp > 0:
			solids.append(SiegeBuilding.footprint(building.point).grow(radius))
	return solids


static func _blocked(solids: Array[Rect2], point: Vector2) -> bool:
	for solid in solids:
		if solid.has_point(point):
			return true
	return false


static func place(
	world: SimWorld, squad: SimSquad, preferred: Vector2, keep_clear := Rect2(), area := Rect2()
) -> bool:
	var anchor := find(world, squad, preferred, keep_clear, area)
	if not anchor.is_finite():
		return false
	land(world, squad, anchor)
	return true


static func land(world: SimWorld, squad: SimSquad, at: Vector2) -> void:
	squad.anchor = at
	squad.prev_anchor = at
	squad.refresh_formation()
	for member in squad.members:
		member.z = 0.0
		member.rampart_slot = Vector2.INF
		world.siege._relocate(
			world, member, world.clamp_to_field(squad.slot_position(member.slot_index))
		)
