class_name FieldWorks
extends RefCounted
## Walls, towers and traps built anywhere on the field instead of on the keep's wall
## (SiegeBattle.works). Walls and towers are solid: soldiers walk round them (detour()),
## slide along them (step()), and attackers who cannot get past hack at them (strike()).

const WALL := &"wall"
const TOWER := &"tower"
const TRAP := &"trap"
const BUILDING := &"building"
## Waypoints round a solid keep this far off its corners (px), past the body radius.
const DETOUR_MARGIN: float = 12.0
## Nothing but towers is built this close to the keep's wall line (CourtyardTowers).
const WALL_CLEARANCE_INSIDE: float = 110.0
const WALL_CLEARANCE_OUTSIDE: float = 60.0
## Wall pieces placed this close to the end of a piece of the same direction join it.
const SNAP: float = 34.0
## Attackers break through a work instead of going round it once the way round costs this
## many px more than the straight way (its length plus DangerMap danger).
const BREAK_THROUGH: float = 420.0
## Works closer than this (px) are one block to go round: no soldier (radius 9 and up) fits
## through, and the snapped pieces of a wall stand 8 px apart.
const SEALED_GAP: float = 16.0

const RAMPART_ROWS: int = 2
const SOLDIERS_PER_ROW: int = 8
## An attacker hacks at a work only once it has stood blocked this long (ticks).
const STRIKE_STILL: int = SimWorld.TICK_RATE / 2
## A trap's footprint for spacing (px across).
const TRAP_SIZE: float = 44.0

var catalog: SiegeCatalog
var fortress: SiegeFortress
var restoring_saved: bool = false
var walls: Array[FieldWall] = []
var towers: Array[SiegeTower] = []
## Standing original turrets are solid but are never bought, upgraded, moved or sold.
var ring_towers: Array[SiegeTower] = []
var standing_ring: int = 0
## Field towers' extra health in percent (a doctrine, DoctrineDrill.fortify).
var tower_health: int = 0
var traps: Array[SiegeTrap] = []
var buildings: Array[SiegeBuilding] = []
## The traps in front of the keep's wall (SiegeBattle.traps, shared): a field work may not stand
## on them (0.18.0: a tower showed green over a pit and was built into it).
var wall_traps: Dictionary[int, SiegeTrap] = {}
## The keep's wall towers by site (SiegeBattle.towers, shared): free towers keep off their ground.
var wall_towers: Dictionary[int, SiegeTower] = {}
var revision: int = 0
var shot_index := FieldShotIndex.new()
var _next_id: int = 1
var _solids: Array[Rect2] = []
## Solids that touch merged into one box each: a line of wall pieces is planned round as a
## whole, not through the joins between its pieces.
var _blocks: Array[Rect2] = []
var _solids_revision: int = -1


func _init(p_catalog: SiegeCatalog, p_fortress: SiegeFortress) -> void:
	catalog = p_catalog
	fortress = p_fortress


func is_empty() -> bool:
	return walls.is_empty() and towers.is_empty() and traps.is_empty() and standing_ring == 0


func wall_rect(wall: FieldWall) -> Rect2:
	return _wall_area(wall.center, wall.across)


func _wall_area(point: Vector2, across: bool) -> Rect2:
	var attached := attached_section(point, across)
	if attached != null:
		var size := Vector2(fortress.half_width * 2.0, attached.band.y - attached.band.x)
		return Rect2(point - size * 0.5, size)
	var length := catalog.number("field_wall_length")
	var width := catalog.number("field_wall_thickness")
	var size := Vector2(length, width) if across else Vector2(width, length)
	return Rect2(point - size * 0.5, size)


func attached_center(section: SiegeSegment, row: int) -> Vector2:
	return fortress.center(section) - Vector2(row * fortress.half_width * 2.0, 0.0)


func attached_section(point: Vector2, across: bool) -> SiegeSegment:
	var section := fortress.section_at(point.y)
	if across or section.gate or fortress.ring != null:
		return null  # a ring's wall stands in modules of four places: rows add none (0.26.0)
	for row in range(1, RAMPART_ROWS + 1):
		if point.is_equal_approx(attached_center(section, row)):
			return section
	return null


func wall_at(point: Vector2) -> FieldWall:
	for wall in walls:
		if wall_rect(wall).has_point(point):
			return wall
	return null


func rampart_rows(section: SiegeSegment) -> int:
	for row in range(1, RAMPART_ROWS + 1):
		var at := attached_center(section, row)
		var wall := wall_at(at)
		if wall == null or attached_section(wall.center, wall.across) != section:
			return row
	return RAMPART_ROWS + 1


func rampart_capacity(section: SiegeSegment) -> int:
	if fortress.ring != null:
		return WallPlaces.MODULE_POSITIONS if WallPlaces.eligible(section) else 0
	return 0 if section.tower_profile != &"" else SOLDIERS_PER_ROW * rampart_rows(section)


## Number of positions the defenders already occupy on [param section].
func defenders_on(world: SimWorld, section: int) -> int:
	var soldiers := 0
	for squad in world.squads:
		var walking := squad.wall_walk_path.has(section)
		if squad.team != 0 or (not squad.occupies_wall(section) and not walking):
			continue
		if squad.wall_modules.is_empty():
			soldiers += squad.members.size()
			continue
		var module := fortress.segment(section)
		for member in squad.members:
			if walking:
				soldiers += int(WallPlaces.within_module(fortress, module, member.pos))
				continue
			for slot in WallPlaces.MODULE_POSITIONS:
				if member.rampart_slot == WallPlaces.module_slot(fortress, module, slot):
					soldiers += 1
					break
	return soldiers


## Two files of four positions on each band of masonry.
func rampart_slot(section: SiegeSegment, index: int) -> Vector2:
	if fortress.ring != null:
		return WallPlaces.module_slot(fortress, section, index)
	var column := index / 4
	var span := (section.band.y - section.band.x) / 4.0
	return Vector2(
		fortress.x + fortress.half_width * (0.5 - column), section.band.x + span * (0.5 + index % 4)
	)


func free_rampart_slots(
	world: SimWorld, squad: SimSquad, section: SiegeSegment, place: int
) -> PackedVector2Array:
	var taken: Dictionary[Vector2, bool] = {}
	for other in world.squads:
		if other != squad and other.team == 0 and other.wall_section == section.index:
			for member in other.members:
				if member.is_alive():
					taken[member.rampart_slot] = true
	var preferred := PackedVector2Array()
	var remaining := PackedVector2Array()
	var band_size := (section.band.y - section.band.x) / WallPlaces.count(world.siege)
	for index in rampart_capacity(section):
		var position := rampart_slot(section, index)
		if not taken.has(position):
			if floori((position.y - section.band.x) / band_size) == place:
				preferred.append(position)
			else:
				remaining.append(position)
	preferred.append_array(remaining)
	return preferred


func tower_rect(tower: SiegeTower) -> Rect2:
	var size := tower.ring_width if tower.ring_turret else catalog.number("field_tower_size")
	return Rect2(tower.ground - Vector2(size, size) * 0.5, Vector2(size, size))


## Ground a new [param kind] at [param point] would cover ([param across] for walls).
func footprint(kind: StringName, point: Vector2, across: bool = false) -> Rect2:
	match kind:
		BUILDING:
			return SiegeBuilding.footprint(point)
		WALL:
			return _wall_area(point, across)
		TOWER:
			var size := catalog.number("field_tower_size")
			return Rect2(point - Vector2(size, size) * 0.5, Vector2(size, size))
	return Rect2(point - Vector2(TRAP_SIZE, TRAP_SIZE) * 0.5, Vector2(TRAP_SIZE, TRAP_SIZE))


## Why nothing of [param kind] can be built at [param point], or "" when it can. Walls may
## join other walls end to end; everything else keeps work_gap from its neighbours.
func blocker(kind: StringName, point: Vector2, across: bool = false) -> String:
	var area := footprint(kind, point, across)
	if not fortress.work_bounds().encloses(area):  # flush with the construction edge
		return "Too close to the field edge."
	var close_to_curtain := CourtyardTowers.strip(self, kind).intersects(area)
	if fortress.west_field and not close_to_curtain:
		close_to_curtain = CourtyardTowers.strip(self, kind, true).intersects(area)
	var joined := (
		kind == WALL
		and (
			attached_section(point, across) != null
			or FortificationJoints.touches(self, point, across)
		)
	)
	if (
		(close_to_curtain and not joined)
		or (
			not restoring_saved
			and fortress.ring != null
			and fortress.ring.overlaps_foundation(area)
		)
	):
		return "Too close to the keep's wall."
	var behind := CourtyardTowers.blocker(self, area) if kind == TOWER else ""
	if not behind.is_empty():
		return behind
	return "Too close to another work." if _crowded(kind, area) else ""


## True when [param area] (a work of [param kind]) comes within work_gap of another work: a
## field wall, tower or trap, a trap in front of the keep's wall, or a courtyard building.
func _crowded(kind: StringName, area: Rect2) -> bool:
	var gap := catalog.number("work_gap")
	var room := 0.0 if kind == WALL else gap
	for tower in ring_towers:
		if tower.hp > 0 and not tower.ring_masked and tower_rect(tower).grow(gap).intersects(area):
			return true
	for wall in walls:
		if wall_rect(wall).grow(room - 2.0).intersects(area):
			return true
	for tower in towers:
		var tower_gap := catalog.number("tower_gap") if kind == TOWER else gap
		if tower_rect(tower).grow(tower_gap).intersects(area):
			return true
	var trap_points: Array[Vector2] = []
	for trap in traps:
		trap_points.append(trap.position)
	for trap: SiegeTrap in wall_traps.values():
		if not trap.spent:
			trap_points.append(trap.position)
	for point in trap_points:
		if footprint(TRAP, point).grow(gap).intersects(area):
			return true
	return buildings.any(
		func(building: SiegeBuilding) -> bool:
			return (
				building.hp > 0
				and SiegeBuilding.footprint(building.point).grow(gap).intersects(area)
			)
	)


## [param point] moved so a wall piece there joins the end of a nearby piece running the same
## way; unchanged when none is near.
func snap(point: Vector2, across: bool) -> Vector2:
	if across:
		var joint := FortificationJoints.anchor(self, point)
		if joint.is_finite() and absf(point.x - joint.x) <= SNAP:
			return joint
	if not across and fortress.ring == null and fortress.bounds.has_point(point):
		var section := fortress.section_at(point.y)
		if not section.gate and section.hp > 0:
			var row := rampart_rows(section)
			if row <= RAMPART_ROWS:
				var at := attached_center(section, row)
				if (
					absf(point.x - at.x) <= SNAP
					or (row == 1 and point.x >= at.x and point.x <= fortress.x)
				):
					return at
	var length := catalog.number("field_wall_length")
	for wall in walls:
		if wall.across != across or attached_section(wall.center, wall.across) != null:
			continue
		var offset := point - wall.center
		var along := offset.x if across else offset.y
		var side := offset.y if across else offset.x
		if absf(side) > SNAP or absf(absf(along) - length) > SNAP:
			continue
		var shift := length * signf(along)
		return wall.center + (Vector2(shift, 0.0) if across else Vector2(0.0, shift))
	return point


func build_wall(point: Vector2, across: bool) -> FieldWall:
	if not blocker(WALL, point, across).is_empty():
		return null
	var wall := FieldWall.new(_next_id, point, across, roundi(catalog.number("field_wall_hp")))
	_next_id += 1
	walls.append(wall)
	revision += 1
	return wall


func build_tower(point: Vector2, kind: StringName) -> SiegeTower:
	if not catalog.towers.has(kind) or not blocker(TOWER, point).is_empty():
		return null
	var tower := SiegeTower.new(-1, catalog.towers[kind], -_next_id)
	tower.set_ground(point, fortress)
	tower.toughen(tower_health, catalog)
	_next_id += 1
	towers.append(tower)
	revision += 1
	return tower


func build_trap(point: Vector2, kind: StringName) -> SiegeTrap:
	if not catalog.traps.has(kind) or not blocker(TRAP, point).is_empty():
		return null
	var trap := SiegeTrap.new(fortress.section_at(point.y).index, catalog.traps[kind], point)
	traps.append(trap)
	revision += 1
	return trap


## The field tower whose footprint holds [param point] (or lies within reach of it), or null.
func tower_at(point: Vector2, reach: float = 20.0) -> SiegeTower:
	for tower in towers:
		if tower.hp > 0 and tower_rect(tower).grow(reach).has_point(point):
			return tower
	return null


## Ground of every standing wall and tower (cached until the next build or loss).
func solids() -> Array[Rect2]:
	if _solids_revision != revision:
		_solids.clear()
		for wall in walls:
			_solids.append(wall_rect(wall))
		for tower in towers:
			_solids.append(tower_rect(tower))
		for tower in ring_towers:
			if tower.hp > 0 and not tower.ring_masked:
				_solids.append(tower_rect(tower))
		_blocks = FortificationJoints.merge_obstructions(_solids)
		_solids_revision = revision
	return _solids


## [param requested] kept out of every solid for a body of [param radius] coming from
## [param origin]: it stops at the face it walked into and slides along it.
func step(origin: Vector2, requested: Vector2, radius: float) -> Vector2:
	var result := requested
	for solid in solids():
		var area := solid.grow(radius)
		if not area.has_point(result):
			continue
		if origin.x <= area.position.x:
			result.x = area.position.x - 0.01
		elif origin.x >= area.end.x:
			result.x = area.end.x + 0.01
		elif origin.y <= area.position.y:
			result.y = area.position.y - 0.01
		elif origin.y >= area.end.y:
			result.y = area.end.y + 0.01
		else:
			result = _push_out(area, result)
	return result


## Where to head for [param destination] from [param origin]: straight there, round the
## nearest solid in the way by its best free corner, or nowhere ([param origin]) when the
## works close the way. With [param danger] (attackers) a corner costs its way's danger too,
## and when every way round costs BREAK_THROUGH px more than the straight way the attackers
## walk up to the work and break through it (0.19.0: a whole wave filed through one gap
## lined with traps and towers and died there).
func detour(
	origin: Vector2,
	destination: Vector2,
	radius: float,
	danger: DangerMap = null,
	cut_through: bool = false
) -> Vector2:
	var nearest := INF
	var blocking := Rect2()
	solids()  # refreshes the merged blocks
	for block in _blocks:
		var area := block.grow(radius + 1.0)
		if area.has_point(origin):
			continue
		var entry := _entry(area, origin, destination)
		if entry >= 0.0 and entry < nearest:
			nearest = entry
			blocking = area
	if nearest == INF:
		return destination
	var straight := origin.distance_to(destination)
	if cut_through and straight > 1.0:
		return origin.lerp(destination, maxf(0.0, nearest - 2.0 / straight))  # hack through
	var best := origin  # walled in: stand (attackers then hack their way through)
	var best_cost := INF
	var ring := blocking.grow(DETOUR_MARGIN)
	var corners: Array[Vector2] = [
		ring.position,
		Vector2(ring.end.x, ring.position.y),
		ring.end,
		Vector2(ring.position.x, ring.end.y)
	]
	for corner in corners:
		if origin.distance_to(corner) < 6.0 or not fortress.bounds.has_point(corner):
			continue  # already there, or no way round on that side
		if _solid_at(corner, radius) or _entry(blocking, origin, corner) >= 0.0:
			continue
		if not fortress.ground_step(origin, corner, radius).is_equal_approx(corner):
			continue  # an attached piece's corner can lie in the keep's own masonry
		var cost := _leg_cost(origin, corner, danger)
		cost += _remaining_detour(corner, destination, radius, blocking, corners, danger)
		if cost < best_cost:
			best = corner
			best_cost = cost
	if danger != null and best_cost - straight > BREAK_THROUGH and straight > 1.0:
		# Up to the work's face, then FieldWorks.strike hacks at it (rams batter it).
		return origin.lerp(destination, maxf(0.0, nearest - 2.0 / straight))
	return best


## A route around a rectangle may need a second corner. Cost the legal continuation,
## not a diagonal that cuts through the obstacle and pulls the squad back to the first corner.
func _remaining_detour(
	corner: Vector2,
	destination: Vector2,
	radius: float,
	blocking: Rect2,
	corners: Array[Vector2],
	danger: DangerMap
) -> float:
	if _entry(blocking, corner, destination) < 0.0:
		return _leg_cost(corner, destination, danger)
	var best := INF
	for exit in corners:
		if exit == corner or not fortress.bounds.has_point(exit) or _solid_at(exit, radius):
			continue
		if _entry(blocking, corner, exit) >= 0.0 or _entry(blocking, exit, destination) >= 0.0:
			continue
		if not fortress.ground_step(corner, exit, radius).is_equal_approx(exit):
			continue
		best = minf(best, _leg_cost(corner, exit, danger) + _leg_cost(exit, destination, danger))
	return best


## Travel distance and observed danger on the legal legs, never along a diagonal
## through the very wall the squad is walking around.
static func _leg_cost(from: Vector2, to: Vector2, danger: DangerMap) -> float:
	var length := from.distance_to(to)
	if danger != null:
		length += danger.along(from, to) * DangerMap.POINT_COST
	return length


## An attacker on foot next to a wall or tower with nobody to fight hacks at it once its
## squad is held up (the formation no longer moves, or the soldier stands still). True when it
## did (or is getting ready for the next blow).
func strike(world: SimWorld, unit: SimUnit, squad: SimSquad) -> bool:
	if unit.team != 1 or unit.def.is_ranged() or unit.def.flyer or unit.z > 0.0:
		return false
	var held := squad.anchor.distance_squared_to(squad.prev_anchor) < 0.25
	if not held and unit.still_ticks < STRIKE_STILL and unit.state != SimUnit.State.ATTACKING:
		return false  # still walking round it
	var reach := unit.def.radius + unit.def.attack_range
	for wall in walls:
		if wall_rect(wall).grow(reach).has_point(unit.pos):
			_hit(world, unit, wall, null)
			return true
	for tower in towers:
		if tower.hp > 0 and tower_rect(tower).grow(reach).has_point(unit.pos):
			_hit(world, unit, null, tower)
			return true
	for tower in ring_towers:
		if (
			tower.hp > 0
			and not tower.ring_masked
			and tower_rect(tower).grow(reach).has_point(unit.pos)
		):
			_hit(world, unit, null, tower)
			return true
	return false


func checksum() -> int:
	var data := []
	for wall in walls:
		data.append([wall.id, wall.center, wall.across, wall.hp, wall.level])
	for tower in towers:
		data.append([tower.site, tower.ground, tower.profile.id, tower.level, tower.hp])
		if tower.aim != 0:
			data.append(tower.aim)
	for trap in traps:
		data.append(
			[trap.position, trap.profile.id, trap.spent, trap.ready_at, trap.heat_until, trap.hp]
		)
	return hash(data)


func _hit(world: SimWorld, unit: SimUnit, wall: FieldWall, tower: SiegeTower) -> void:
	unit.state = SimUnit.State.ATTACKING
	if unit.cooldown_ticks > 0:
		return
	unit.cooldown_ticks = unit.def.attack_interval_ticks
	var damage := SiegeOrders.troop_damage(world.siege, unit.def, unit.def.damage, false)
	if wall != null:
		var wall_damage := maxi(
			1, roundi(unit.def.damage * catalog.number("field_wall_strike_damage"))
		)
		damage_wall(world, wall, wall_damage)
	elif damage_tower(tower, damage):
		world.siege.message(tower_fall(tower))


## Takes [param amount] health off field wall [param wall]; at nothing it is torn down.
func damage_wall(world: SimWorld, wall: FieldWall, amount: int) -> void:
	wall.hp = maxi(0, wall.hp - amount)
	if wall.hp == 0:
		var section := attached_section(wall.center, wall.across)
		walls.erase(wall)
		revision += 1
		if section != null and fortress.ring == null:
			_evict_wall_slots(world, section)
		world.siege.message("A field wall was torn down")


## A destroyed attached piece invalidates its positions and every row behind it.
func _evict_wall_slots(world: SimWorld, section: SiegeSegment) -> void:
	var limit := rampart_slot(section, rampart_capacity(section) - 1).x
	for squad in world.squads:
		if squad.team != 0 or squad.wall_section != section.index:
			continue
		if squad.members.any(func(unit: SimUnit) -> bool: return unit.rampart_slot.x < limit):
			world.siege.dismount(world, squad, 0)


func damage_tower(tower: SiegeTower, amount: int) -> bool:
	if tower.hp <= 0:
		return false
	tower.hp = maxi(0, tower.hp - amount)
	if tower.hp > 0:
		return false
	if tower.ring_turret:
		standing_ring -= int(not tower.ring_masked)
	else:
		towers.erase(tower)
	revision += 1
	return true


static func tower_fall(tower: SiegeTower) -> String:
	return "A castle turret fell" if tower.ring_turret else "A field tower fell"


func _solid_at(point: Vector2, radius: float) -> bool:
	for solid in solids():
		if solid.grow(radius).has_point(point):
			return true
	return false


## Share of the way from [param a] to [param b] where it enters [param area], or -1 when it
## misses it (Liang-Barsky clipping).
static func _entry(area: Rect2, a: Vector2, b: Vector2) -> float:
	var direction := b - a
	# Preserve Vector2 rounding without allocating the former four checks.
	var from_min := a - area.position
	var from_max := area.end - a
	var low := 0.0
	var high := 1.0
	for axis in 2:
		var velocity := direction[axis]
		var to_min := from_min[axis]
		var to_max := from_max[axis]
		if is_zero_approx(velocity):
			if to_min < 0.0 or to_max < 0.0:
				return -1.0
			continue
		if velocity > 0.0:
			low = maxf(low, to_min / -velocity)
			high = minf(high, to_max / velocity)
		else:
			high = minf(high, to_min / -velocity)
			low = maxf(low, to_max / velocity)
		if low > high:
			return -1.0
	return low


static func _push_out(area: Rect2, point: Vector2) -> Vector2:
	var left := point.x - area.position.x
	var right := area.end.x - point.x
	var top := point.y - area.position.y
	var bottom := area.end.y - point.y
	var least := minf(minf(left, right), minf(top, bottom))
	if least == left:
		return Vector2(area.position.x - 0.01, point.y)
	if least == right:
		return Vector2(area.end.x + 0.01, point.y)
	if least == top:
		return Vector2(point.x, area.position.y - 0.01)
	return Vector2(point.x, area.end.y + 0.01)
