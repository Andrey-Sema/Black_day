class_name CampaignDeployment
extends RefCounted
## Where the player posts squads before a campaign battle. A roster row may carry a wall post
## ("wall": section index, infantry only, within the standing rampart capacity) or a field
## post ("spot": [x, y] in the courtyard or before the walls). CampaignBattle.install() honours
## both; rows without a post are placed as before (a few ranks behind the
## gate, shooters on free sections). Battles only
## start in the morning, so a post is all the player needs to arrange the keep: the world
## shown during preparations is rebuilt from the roster after every change.

const WALL := "wall"
const MODULES := "wall_modules"
const SEATS := "wall_seats"
const SHARED_RANGED_SLOTS := "shared_ranged_wall_slots_v1"
const SPOT := "spot"
## Version marker: old command replays keep the gate lanes and implicit archer placements.
const WELL_MUSTER := "well_muster_v1"
## Old replays posted every manual ground squad facing east.
const MANUAL_GROUND_FACING := "manual_ground_facing_v1"
## Decoration is placed in world coordinates too, so the spawn's well and the rendered
## one stay together. The Y offset projects to the existing artwork's 137 screen pixels.
const COURT_WELL_OFFSET := Vector2(0.0, 176.0)
const WELL_CLEARANCE: float = 30.0
const MUSTER_OFFSET: float = 76.0
## The painted keep on the field (px): half its width, and how far it reaches behind and before
## SiegeKeep.point (CitadelBuildings.KEEP_FOOT is painted a little before that point).
const KEEP_HALF_WIDTH: float = 115.0
const KEEP_COVER := Vector2(232.0, 60.0)
## A click this close to the wall's outer edge (px) still picks the wall walk.
const WALL_PICK: float = 30.0
## Field posts keep this far from the masonry (px) so a squad never stands inside it.
const WALL_CLEARANCE: float = 44.0
## Men posted behind the north wall keep clear of its picture, which hides the ground there (px).
const NORTH_COVER: float = 150.0
## A squad's front rank keeps this far from the other edges of its ground (px).
const EDGE_MARGIN: float = 20.0


## Physical centre of the north reinforcement-only passage. Its underlying solid module
## does not become a regular gate: pathing, doors and construction still see masonry.
static func north_postern(wall: SiegeFortress) -> Vector2:
	var piece := _postern_piece(wall)
	return Vector2.INF if piece == null else wall.ring.center(piece)


static func protected_postern(wall: SiegeFortress, rank: int, index: int) -> bool:
	if rank < 2:
		return false
	var piece := _postern_piece(wall)
	return piece != null and piece.index == index


static func _postern_piece(wall: SiegeFortress) -> SiegeSegment:
	if wall.ring == null or wall.ring.side_pieces < 4:
		return null
	var ring := wall.ring
	var preferred := ring.side_pieces / 2
	for distance in ring.side_pieces:
		for local: int in [preferred - distance, preferred + distance]:
			if local <= 0 or local >= ring.side_pieces - 1:
				continue  # keep the corner assemblies intact
			var piece := ring.pieces[local]
			if not piece.dismantled and piece.tower_profile == &"":
				return piece  # battle damage can expose a viable breach
	return null


static func well_point(world: SimWorld) -> Vector2:
	if world.front != null and world.front.objective == "well":
		return world.front.well_point(world)
	return world.siege.court + COURT_WELL_OFFSET


## First preference is the rim of the well's apron, never the point occupied by its basin.
## DefenderGround checks every member's footprint and walks the courtyard if these fill.
static func well_muster(world: SimWorld, ordinal: int = 0) -> Vector2:
	var well := well_point(world)
	var directions: Array[Vector2] = [
		Vector2.DOWN,
		Vector2.RIGHT,
		Vector2.UP,
		Vector2.LEFT,
		Vector2(1.0, 1.0),
		Vector2(1.0, -1.0),
		Vector2(-1.0, -1.0),
		Vector2(-1.0, 1.0)
	]
	return well + directions[posmod(ordinal, directions.size())].normalized() * MUSTER_OFFSET


static func well_footprint(world: SimWorld) -> Rect2:
	return Rect2(
		well_point(world) - Vector2.ONE * WELL_CLEARANCE, Vector2.ONE * WELL_CLEARANCE * 2.0
	)


## The ground the garrison leaves free when it musters: the well, the keep and what its picture
## covers behind it. Squads there stood on the castle's front (playtest 0.34.0).
static func muster_clearance(world: SimWorld) -> Rect2:
	var well := well_footprint(world)
	if well_point(world) != world.siege.court + COURT_WELL_OFFSET:
		return well  # a well at the front: the garrison musters there, away from the keep
	var foot := world.siege.keep.point
	var keep := Rect2(
		foot - Vector2(KEEP_HALF_WIDTH, KEEP_COVER.x),
		Vector2(KEEP_HALF_WIDTH * 2.0, KEEP_COVER.x + KEEP_COVER.y)
	)
	return keep.merge(well)


## Posts the roster squads [param ids] at [param point] (field coordinates). Returns a notice:
## empty when every squad was posted.
static func post(
	state: CampaignState,
	db: GameDB,
	ids: PackedInt32Array,
	point: Vector2,
	section_hint: int = -1,
	compact := false
) -> String:
	if not state.can_manage():
		return "Squads take their posts in the morning and at night."
	var rows := _rows(state, ids)
	if rows.is_empty():
		return "Select your squads, then right-click where they should stand."
	var siege := CampaignFort.saved_battle(db, state.fort)
	var wall := siege.fortress
	if state.story_assault:
		return StoryAssault.post(wall, rows, point)
	var section := section_hint if section_hint >= 0 else _post_section(wall, point)
	if section >= 0:
		return _post_on_wall(state, db, wall, rows, section, compact)
	CampaignFort.restore(siege, state.fort)
	var posts := PostBlocks.plan(state, db, siege, rows, point)
	for index in rows.size():
		_stand(rows[index], posts[index])
	return ""


## Posts the roster squads [param ids] along the line drawn on the ground.
static func post_line(
	state: CampaignState, db: GameDB, ids: PackedInt32Array, from: Vector2, to: Vector2
) -> String:
	if state.story_assault or not state.can_manage():
		return post(state, db, ids, to)
	var rows := _rows(state, ids)
	if rows.is_empty():
		return post(state, db, ids, to)
	var siege := CampaignFort.saved_battle(db, state.fort)
	CampaignFort.restore(siege, state.fort)
	var posts := PostBlocks.plan_line(state, db, siege, rows, from, to)
	for index in rows.size():
		_stand(rows[index], posts[index])
	return ""


static func _stand(row: Dictionary, spot: Vector2) -> void:
	row.erase(WALL)
	row.erase(MODULES)
	row.erase(SEATS)
	row[SPOT] = [spot.x, spot.y]


## [param point] moved onto the defenders' ground on its side of the walls, clear of them.
static func clamp_spot(wall: SiegeFortress, point: Vector2) -> Vector2:
	var field := deployment_space(wall, point)
	return point.clamp(field.position, field.end)


## Stands [param squad] on the ground at its post [param spot] (INF: none given), before the
## walls too; a crowded strip there sends it to [param home] in the courtyard.
static func muster(
	world: SimWorld, squad: SimSquad, anchor: Vector2, spot: Vector2, home: Vector2
) -> void:
	var wall := world.siege.fortress
	var sortie := Rect2()
	if spot.is_finite() and outside(wall, spot):
		sortie = deployment_space(wall, spot)
	if not DefenderGround.place(world, squad, anchor, Rect2(), sortie) and sortie.has_area():
		DefenderGround.place(world, squad, home)


## Whether [param point] lies beyond the front curtain or, with a west field, beyond any of the
## other three walls.
static func outside(wall: SiegeFortress, point: Vector2) -> bool:
	if point.x > wall.x:
		return true
	return wall.west_field and (point.x < wall.ring.rear_x or beside(wall, point))


## Whether [param point] lies on the meadow north or south of the castle's long walls.
static func beside(wall: SiegeFortress, point: Vector2) -> bool:
	return (
		wall.west_field
		and point.x >= wall.ring.rear_x
		and point.x <= wall.x
		and wall.ring.outside(point)
	)


## The ground squads may be posted on around [param point]: the courtyard, or the strip
## before the curtain it lies beyond (outside_post_reach deep).
static func deployment_space(wall: SiegeFortress, point: Vector2) -> Rect2:
	if beside(wall, point):
		return _meadow(wall, point)
	if outside(wall, point):
		var near := wall.half_width + WALL_CLEARANCE
		var ground := wall.field if wall.west_field else wall.bounds
		var top := ground.position.y + EDGE_MARGIN
		var size := Vector2(wall.outside_reach, ground.size.y - EDGE_MARGIN * 2.0)
		var left := wall.x + near
		if point.x <= wall.x:
			left = wall.ring.rear_x - near - size.x
		return Rect2(Vector2(left, top), size)
	var inside := _ground_round(wall, point)
	var minimum := inside.position + Vector2(EDGE_MARGIN, EDGE_MARGIN)
	var maximum := inside.end - Vector2(WALL_CLEARANCE, EDGE_MARGIN)
	return Rect2(minimum, maximum - minimum)


## The widest strip of the meadow round [param point] behind the north or the south wall, from
## the wall's foot (which steps with the castle's outline) to the edge of the field.
static func _meadow(wall: SiegeFortress, point: Vector2) -> Rect2:
	var ring := wall.ring
	var north := ring.side_section_at(point.x, true)
	var up := point.y < ring.wall_line(north)
	var first := north.index - ring.pieces[0].index
	var foot := _foot(ring, first, up)
	var reach := minf(point.y, foot) if up else maxf(point.y, foot)
	var last := first
	while first > 0 and _clears(ring, first - 1, reach, up):
		first -= 1
	while last < ring.side_pieces - 1 and _clears(ring, last + 1, reach, up):
		last += 1
	for module in range(first, last + 1):
		var other := _foot(ring, module, up)
		foot = minf(foot, other) if up else maxf(foot, other)
	var left := ring.pieces[first].band.x + EDGE_MARGIN
	var right := ring.pieces[last].band.y - EDGE_MARGIN
	var edge := wall.field.position.y + EDGE_MARGIN if up else wall.field.end.y - EDGE_MARGIN
	return Rect2(left, minf(edge, foot), right - left, absf(foot - edge))


## Where the ground outside side module [param module] begins for a squad's front rank.
static func _foot(ring: SiegeRing, module: int, up: bool) -> float:
	var x := (ring.pieces[module].band.x + ring.pieces[module].band.y) * 0.5
	var near := NORTH_COVER if up else ring.half_width + WALL_CLEARANCE
	var line := ring.wall_line(ring.side_section_at(x, up))
	return line - near if up else line + near


static func _clears(ring: SiegeRing, module: int, y: float, up: bool) -> bool:
	return y <= _foot(ring, module, up) if up else y >= _foot(ring, module, up)


## The widest upright strip of the castle's ground that holds [param point]: the courtyard, or
## a room of the side walls where they swell out of it, down to the opposite wall.
static func _ground_round(wall: SiegeFortress, point: Vector2) -> Rect2:
	var court := wall.courtyard_bounds()
	var ring := wall.ring
	if ring == null or (point.y >= court.position.y and point.y <= court.end.y):
		return court
	var north := point.y < court.position.y
	var local := ring.side_section_at(point.x, true).index - ring.pieces[0].index
	var first := local
	var last := local
	while first > 0 and _holds_y(ring, first - 1, point.y, north):
		first -= 1
	while last < ring.side_pieces - 1 and _holds_y(ring, last + 1, point.y, north):
		last += 1
	if not _holds_y(ring, local, point.y, north):
		return court
	var left := maxf(court.position.x, ring.pieces[first].band.x)
	var right := minf(court.end.x, ring.pieces[last].band.y)
	if right - left < EDGE_MARGIN * 2.0 + WALL_CLEARANCE:
		return court
	var top := -INF
	var bottom := INF
	for module in range(first, last + 1):
		var ground := ring.ground_band_of(module)
		top = maxf(top, ground.x)
		bottom = minf(bottom, ground.y)
	return Rect2(left, top, right - left, bottom - top)


static func _holds_y(ring: SiegeRing, module: int, y: float, north: bool) -> bool:
	var ground := ring.ground_band_of(module)
	return y >= ground.x if north else y <= ground.y


static func _post_section(wall: SiegeFortress, point: Vector2) -> int:
	if absf(point.x - wall.x) <= wall.half_width + WALL_PICK:
		return wall.section_at(point.y).index
	if wall.ring != null:
		for piece in wall.ring.pieces:
			if wall.ring.rect(piece).has_point(point):
				return piece.index
	return -1


## Manual ground posts cover the nearer active curtain. Mounted soldiers use wall.outward.
## Legacy replays keep their old orientation; automatic reserves keep their assigned front.
static func ground_facing(
	wall: SiegeFortress, spot: Vector2, west_reserve: bool, setup: Dictionary
) -> Vector2:
	if west_reserve:
		return Vector2.LEFT
	if spot.is_finite() and DataConvert.to_bool(setup.get(MANUAL_GROUND_FACING)):
		return facing_at(wall, spot)
	return Vector2.RIGHT


## The way a squad posted at [param spot] looks: out of the castle, over the nearer curtain.
static func facing_at(wall: SiegeFortress, spot: Vector2) -> Vector2:
	if not wall.west_field:
		return Vector2.RIGHT
	if beside(wall, spot):
		return Vector2.UP if spot.y < wall.courtyard_bounds().get_center().y else Vector2.DOWN
	return Vector2.LEFT if spot.x < wall.courtyard_bounds().get_center().x else Vector2.RIGHT


## Field post of [param row] on [param wall], or Vector2.INF without one.
static func spot_of(row: Dictionary, wall: SiegeFortress) -> Vector2:
	var raw: Variant = row.get(SPOT)
	if not raw is Array or (raw as Array).size() != 2:
		return Vector2.INF
	var cells: Array = raw
	var point := Vector2(DataConvert.to_float(cells[0]), DataConvert.to_float(cells[1]))
	if not point.is_finite():
		return Vector2.INF
	return clamp_spot(wall, point)


## Wall section of [param row] when it is a valid index on [param wall], else -1.
static func wall_of(row: Dictionary, wall: SiegeFortress, def: UnitDef = null) -> int:
	if not row.has(WALL) or (def != null and def.id == &"captain" and def.has_tag(&"cavalry")):
		return -1
	var index := DataConvert.to_int(row[WALL], -1)
	return index if wall.segment(index) != null else -1


## Clears every post on a field wall: field walls are numbered in the order they were built,
## so pulling one down renumbers the rest (FieldRamparts).
static func drop_field_posts(state: CampaignState) -> void:
	for row in state.roster:
		if row.has(WALL) and FieldRamparts.is_field(DataConvert.to_int(row[WALL], -1)):
			row.erase(WALL)
			row.erase(MODULES)
			row.erase(SEATS)


## Exact player-chosen run; legacy rows contain only the primary section.
static func modules_of(row: Dictionary) -> PackedInt32Array:
	var result := PackedInt32Array()
	var raw: Variant = row.get(MODULES)
	if raw is Array:
		for item: Variant in raw:
			result.append(DataConvert.to_int(item, -1))
	return result


## A roster row read from a save: posts must be well formed (ranges are clamped on use).
static func valid(row: Dictionary) -> bool:
	if row.has(WALL):
		var value: Variant = row[WALL]
		if not (value is int or value is float) or DataConvert.to_int(value) < 0:
			return false
	if row.has(SEATS) and not _valid_seats_in_row(row):
		return false
	if row.has(MODULES) and not _valid_modules_in_row(row):
		return false
	if row.has(SPOT):
		var raw: Variant = row[SPOT]
		if not raw is Array or (raw as Array).size() != 2:
			return false
		for cell: Variant in raw as Array:
			if not (cell is int or cell is float):
				return false
	return true


static func _valid_modules_in_row(row: Dictionary) -> bool:
	var raw: Variant = row[MODULES]
	if not raw is Array or not row.has(WALL) or row.has(SPOT):
		return false
	var ids := modules_of(row)
	var minimum := 1 if row.has(SEATS) else 2
	if ids.size() < minimum or ids.size() > 16 or ids[0] != DataConvert.to_int(row[WALL], -1):
		return false
	var used: Dictionary[int, bool] = {}
	for i in ids.size():
		var value: Variant = (raw as Array)[i]
		if not (value is int or value is float) or DataConvert.to_float(value) != ids[i]:
			return false
		if ids[i] < 0 or used.has(ids[i]):
			return false
		used[ids[i]] = true
	return true


static func seats_of(row: Dictionary) -> PackedInt32Array:
	var value: Variant = row.get(SEATS)
	var seats := PackedInt32Array()
	if value is Array:
		for seat: Variant in value:
			seats.append(DataConvert.to_int(seat, -1))
	return seats


static func _valid_seats_in_row(row: Dictionary) -> bool:
	var raw: Variant = row[SEATS]
	if not raw is Array or not row.has(MODULES):
		return false
	var seats := seats_of(row)
	if seats.is_empty() or seats.size() > 64:
		return false
	var used: Dictionary[int, bool] = {}
	for i in seats.size():
		var value: Variant = (raw as Array)[i]
		if (
			not (value is int or value is float)
			or DataConvert.to_float(value) != seats[i]
			or seats[i] < 0
			or seats[i] >= 4096
			or used.has(seats[i])
		):
			return false
		used[seats[i]] = true
	var held := RangedWallSlots.modules_of(seats)
	var modules := modules_of(row)
	held.sort()
	modules.sort()
	return held == modules


static func _post_on_wall(
	state: CampaignState,
	db: GameDB,
	wall: SiegeFortress,
	rows: Array[Dictionary],
	start: int,
	compact: bool
) -> String:
	var standing: Array = state.fort.get("walls", [])
	var siege := SiegeBattle.new(db.siege, wall.field)
	CampaignFort.restore(siege, CampaignBuildings.ready_fort(state, db))
	if siege.fortress.ring != null:
		return CampaignRangedPosts.post(state, db, siege.fortress, rows, start, compact)
	var taken: Dictionary[int, int] = {}
	for row in state.roster:
		if row not in rows and _can_post_on_wall(db, row) and wall_of(row, wall) >= 0:
			var index := wall_of(row, wall)
			taken[index] = taken.get(index, 0) + DataConvert.to_int(row.get("fit"))
	var notice := ""
	for row in rows:
		if not _can_post_on_wall(db, row):
			notice = "Only foot soldiers can man the wall."
			continue
		var fit := DataConvert.to_int(row.get("fit"))
		var section := _free_section(siege.works, standing, taken, start, fit)
		if section < 0:
			return "No free wall section is left."
		taken[section] = taken.get(section, 0) + fit
		row.erase(SPOT)
		row[WALL] = section
	return notice


static func assigned_modules(
	state: CampaignState, db: GameDB, wall: SiegeFortress
) -> Dictionary[int, PackedInt32Array]:
	return CampaignRangedPosts.assignments(state, db, wall)


## Restores reserved shooter seats before falling back to the original module-based order.
static func mount_post(
	world: SimWorld, squad: SimSquad, section: SiegeSegment, row: Dictionary
) -> bool:
	var seats := seats_of(row)
	if not seats.is_empty() and WallGarrison.mount_shared(world, squad, section, seats):
		return true
	var hint := modules_of(row)
	if not hint.is_empty() and world.siege.mount(world, squad, section, 0, hint):
		return true
	return world.siege.mount(world, squad, section)


## Replay installs use the versioned per-side definition, not today's roster.
static func can_replay_wall_post(world: SimWorld, kind: StringName) -> bool:
	return (
		world.db.has_unit(kind)
		and SideStats.def_for(world, world.db.get_unit(kind), 0).has_tag(&"infantry")
	)


## Live campaign preparation always uses the mounted General. Old replay installs do not
## use these authoring methods; CampaignBattle checks the actual historical unit definition.
static func _can_post_on_wall(db: GameDB, row: Dictionary) -> bool:
	var kind := StringName(str(row["kind"]))
	return kind != &"captain" and db.get_unit(kind).has_tag(&"infantry")


## Standing section nearest to [param start] with enough available positions, or -1.
static func _free_section(
	works: FieldWorks, standing: Array, taken: Dictionary[int, int], start: int, fit: int
) -> int:
	var wall := works.fortress
	for distance in wall.segments.size():
		for index: int in [start - distance, start + distance]:
			if index < 0 or index >= wall.segments.size():
				continue
			if index < standing.size() and DataConvert.to_int(standing[index]) <= 0:
				continue
			if works.rampart_capacity(wall.segments[index]) >= fit + taken.get(index, 0):
				return index
	return -1


static func _rows(state: CampaignState, ids: PackedInt32Array) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for id in ids:
		for row in state.roster:
			if DataConvert.to_int(row["id"]) == id:
				rows.append(row)
	return rows
