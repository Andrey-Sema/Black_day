class_name CampaignDeployment
extends RefCounted
## Where the player posts squads before a campaign battle. A roster row may carry a wall post
## ("wall": section index, infantry only, within the standing rampart capacity) or a field
## post ("spot":
## [x, y] behind the wall). CampaignBattle.install() honours both; rows without a post are
## placed as before (a few ranks behind the gate, shooters on free sections). Battles only
## start in the morning, so a post is all the player needs to arrange the keep: the world
## shown during preparations is rebuilt from the roster after every change.

const WALL := "wall"
const SPOT := "spot"
## A click this close to the wall's outer edge (px) still picks the wall walk.
const WALL_PICK: float = 30.0
## Field posts keep this far from the masonry (px) so a squad never stands inside it.
const WALL_CLEARANCE: float = 70.0
## Squads posted together on the field stand this far apart along the wall (px).
const SPACING: float = 118.0
const EDGE_MARGIN: float = 40.0


## Posts the roster squads [param ids] at [param point] (field coordinates). Returns a notice:
## empty when every squad was posted.
static func post(state: CampaignState, db: GameDB, ids: PackedInt32Array, point: Vector2) -> String:
	if not state.can_manage():
		return "Squads take their posts in the morning and at night."
	var rows := _rows(state, ids)
	if rows.is_empty():
		return "Select your squads, then right-click where they should stand."
	var wall := SiegeFortress.new(db.siege, CampaignFort.field_for(db, state.fort))
	if absf(point.x - wall.x) <= wall.half_width + WALL_PICK:
		return _post_on_wall(state, db, wall, rows, point.y)
	if point.x > wall.x:
		return "Post your squads behind the wall."
	for index in rows.size():
		var spot := field_post(wall, point, index, rows.size())
		rows[index].erase(WALL)
		rows[index][SPOT] = [spot.x, spot.y]
	return ""


## Position for one of several squads posted together behind the wall.
static func field_post(wall: SiegeFortress, point: Vector2, index: int, count: int) -> Vector2:
	var height := wall.bounds.size.y - EDGE_MARGIN * 2.0
	var rows := maxi(1, floori(height / SPACING) + 1)
	var columns := ceili(float(count) / rows)
	var lane := index / rows
	var row_size := mini(rows, count - lane * rows)
	var column_start := clampf(
		point.x,
		wall.bounds.position.x + EDGE_MARGIN + SPACING * (columns - 1),
		wall.x - wall.half_width - WALL_CLEARANCE
	)
	var half_span := (row_size - 1) * SPACING * 0.5
	var y := clampf(
		point.y,
		wall.bounds.position.y + EDGE_MARGIN + half_span,
		wall.bounds.end.y - EDGE_MARGIN - half_span
	)
	return Vector2(column_start - lane * SPACING, y - half_span + (index % rows) * SPACING)


## [param point] moved onto the defenders' ground: inside the field, clear of the wall.
static func clamp_spot(wall: SiegeFortress, point: Vector2) -> Vector2:
	var field := wall.bounds
	return Vector2(
		clampf(point.x, field.position.x + EDGE_MARGIN, wall.x - wall.half_width - WALL_CLEARANCE),
		clampf(point.y, field.position.y + EDGE_MARGIN, field.end.y - EDGE_MARGIN)
	)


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
static func wall_of(row: Dictionary, wall: SiegeFortress) -> int:
	if not row.has(WALL):
		return -1
	var index := DataConvert.to_int(row[WALL], -1)
	return index if index >= 0 and index < wall.segments.size() else -1


## A roster row read from a save: posts must be well formed (ranges are clamped on use).
static func valid(row: Dictionary) -> bool:
	if row.has(WALL):
		var value: Variant = row[WALL]
		if not (value is int or value is float) or DataConvert.to_int(value) < 0:
			return false
	if row.has(SPOT):
		var raw: Variant = row[SPOT]
		if not raw is Array or (raw as Array).size() != 2:
			return false
		for cell: Variant in raw as Array:
			if not (cell is int or cell is float):
				return false
	return true


static func _post_on_wall(
	state: CampaignState, db: GameDB, wall: SiegeFortress, rows: Array[Dictionary], y: float
) -> String:
	var standing: Array = state.fort.get("walls", [])
	var siege := SiegeBattle.new(db.siege, wall.bounds)
	CampaignFort.restore_works(siege, state.fort.get("works"))
	var taken: Dictionary[int, int] = {}
	for row in state.roster:
		if row not in rows and wall_of(row, wall) >= 0:
			var index := wall_of(row, wall)
			taken[index] = taken.get(index, 0) + DataConvert.to_int(row.get("fit"))
	var start := wall.section_at(y).index
	var notice := ""
	for row in rows:
		if not db.get_unit(StringName(str(row["kind"]))).has_tag(&"infantry"):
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
