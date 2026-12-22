class_name CastleArt
extends RefCounted
## The castles drawn whole (tools/art/castles): curtains, bastions, towers and gatehouses are
## one piece of masonry baked in one picture, so nothing is stamped side by side and no joint
## can show. The battle still brings the walls down module by module: each module owns a piece
## of the screen and takes it from the picture of its state (standing, in ruins beside a
## standing neighbour, in ruins among ruins). Five sheets of one castle, one draw call a module.

const INDEX_PATH: String = "res://assets/art/fortress/keeps/keeps.json"
const SHEETS: Array[String] = ["intact", "even", "odd", "all", "fallen"]
const INTACT := 0
const EVEN := 1
const ODD := 2
const ALL := 3
const FALLEN := 4
const FRONT := -1
## Screen px from the middle of a side wall's passage down to the foot of its arch, and the
## size of the opening.
const DOOR_FOOT: float = 28.0
const DOOR := Vector2(17.0, 38.0)
## Screen px from a module's ground line up to its walk (BattleSpace.HEIGHT of its height).
const WALK_LIFT: float = 60.0
## The runs along the screen meet the front and the rear this far inside them (field px).
const CORNER: float = 32.0
## Where the side walls' part of the picture ends in the court (tools/art/castles/pack.py):
## screen px below its north edge and above its south one.
const INNER_NORTH: float = 72.0
const INNER_SOUTH: float = 232.0
## How far the works of the front and the rear reach into the court beyond their faces.
const WORKS: float = 160.0
const INK := Color(0.13, 0.1, 0.08, 0.85)
const EDGE := Color(0.95, 0.9, 0.78, 0.3)

static var _castles: Dictionary[int, CastleArt] = {}
static var _index: Dictionary = {}

var _sheets: Array[Texture2D] = []
## The parts of the castle's picture (screen px from origin()) and their places on a sheet.
var _cells: Array[Rect2] = []
var _at := PackedVector2Array()
## All the cells together.
var _whole := Rect2()
var _towers: Dictionary[String, Rect2] = {}
var _density: float = 1.0


## The picture of [param wall]'s castle, or null: a fort of another shape is stamped from
## the module atlases (MarchFortress).
static func of(wall: SiegeFortress) -> CastleArt:
	if wall == null or wall.ring == null or wall.ring.shape_id == 0:
		return null
	var id := wall.ring.shape_id
	if not _castles.has(id):
		_castles[id] = _load(id)
	return _castles[id]


## Castle [param id]'s row of keeps.json; empty when it has no picture.
static func entry(id: int) -> Dictionary:
	if _index.is_empty():
		var raw: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(INDEX_PATH))
		_index = raw if raw is Dictionary else {"": {}}
	var row: Variant = _index.get(str(id))
	return row if row is Dictionary else {}


## Sheet px in one screen px.
static func density() -> float:
	return DataConvert.to_float(_index.get("density"), 1.0)


static func _load(id: int) -> CastleArt:
	var row := entry(id)
	if not row.has("cells"):
		return null
	var art := CastleArt.new()
	art._density = density()
	for sheet in SHEETS:
		var path := INDEX_PATH.get_base_dir().path_join("%d_%s.webp" % [id, sheet])
		if not ResourceLoader.exists(path, "Texture2D"):
			return null
		art._sheets.append(load(path) as Texture2D)
	for cell: Array in row["cells"]:
		var area := _rect(cell)
		art._whole = art._whole.merge(area) if not art._cells.is_empty() else area
		art._cells.append(area)
		art._at.append(Vector2(DataConvert.to_float(cell[4]), DataConvert.to_float(cell[5])))
	var towers: Dictionary = row["towers"]
	for key: String in towers:
		art._towers[key] = _rect(towers[key])
	return art


static func _rect(raw: Variant) -> Rect2:
	var cells: Array = raw
	return Rect2(
		DataConvert.to_float(cells[0]),
		DataConvert.to_float(cells[1]),
		DataConvert.to_float(cells[2]),
		DataConvert.to_float(cells[3])
	)


## The screen point the sheets count from: the north end of the front wall's line.
static func origin(wall: SiegeFortress) -> Vector2:
	return BattleSpace.project(Vector2(wall.x, wall.bounds.position.y))


## Draws [param block] in its state.
func module(canvas: Node2D, wall: SiegeFortress, block: SiegeSegment, light: Color) -> void:
	var tint := MarchFortress.stone_tint(light, block.captured)
	var sheet := _sheets[sheet_of(wall, block)]
	var start := origin(wall)
	for area in areas(wall, block):
		_draw(canvas, sheet, start, area, tint)
	if not ruined(block) and block.state() != SiegeSegment.State.INTACT:
		_cracks(canvas, wall, block)


## The picture [param block] is cut from.
static func sheet_of(wall: SiegeFortress, block: SiegeSegment) -> int:
	if not ruined(block):
		return INTACT
	var run := _run(wall, block)
	var across := run == SiegeRing.TOP or run == SiegeRing.BOTTOM
	if ruined(_beside(wall, block, -1)) or (across and ruined(_beside(wall, block, 1))):
		return ALL
	return ODD if place(wall, block) % 2 == 1 else EVEN


## The run a module belongs to (SiegeRing.run_of knows only the ring's own).
static func _run(wall: SiegeFortress, block: SiegeSegment) -> int:
	return FRONT if block.index < wall.segments.size() else wall.ring.run_of(block)


static func ruined(block: SiegeSegment) -> bool:
	return block != null and (block.hp <= 0 or block.dismantled)


## The module's place along its run, from the north or from the west.
static func place(wall: SiegeFortress, block: SiegeSegment) -> int:
	var run := _run(wall, block)
	var across := run == SiegeRing.TOP or run == SiegeRing.BOTTOM
	var from := wall.ring.rear_x - wall.half_width if across else wall.bounds.position.y
	return floori((block.center() - from) / (block.band.y - block.band.x))


static func _beside(wall: SiegeFortress, block: SiegeSegment, step: int) -> SiegeSegment:
	var other := wall.segment(block.index + step)
	if other == null or _run(wall, other) != _run(wall, block):
		return null
	return other


## The pieces of the picture that are [param block]'s, in screen px from origin(). A module of a
## side wall owns its column of the northern or of the southern half, one of the front or the
## rear its band beyond their faces and its works within the court.
func areas(wall: SiegeFortress, block: SiegeSegment) -> Array[Rect2]:
	var run := _run(wall, block)
	var inner_west := wall.ring.rear_x + CORNER - wall.x
	var inner_east := -CORNER
	var span := wall.bounds.size.y * BattleSpace.DEPTH
	var north := INNER_NORTH
	var south := span - INNER_SOUTH
	if run == SiegeRing.TOP or run == SiegeRing.BOTTOM:
		var left := maxf(block.band.x - wall.x, inner_west)
		var right := minf(block.band.y - wall.x, inner_east)
		var from := _whole.position.y if run == SiegeRing.TOP else south
		var to := north if run == SiegeRing.TOP else _whole.end.y
		return [Rect2(left, from, right - left, to - from)] if right > left else []
	var top := (block.band.x - wall.bounds.position.y) * BattleSpace.DEPTH - WALK_LIFT
	var bottom := (block.band.y - wall.bounds.position.y) * BattleSpace.DEPTH - WALK_LIFT
	if block.band.x <= wall.bounds.position.y + 1.0:
		top = _whole.position.y
	if block.band.y >= wall.bounds.end.y - 1.0:
		bottom = _whole.end.y
	var rear := run == SiegeRing.REAR
	var outer := _whole.position.x if rear else inner_east
	var width := inner_west - outer if rear else _whole.end.x - inner_east
	var out: Array[Rect2] = [Rect2(outer, top, width, bottom - top)]
	var low := maxf(top, north)
	var high := minf(bottom, south)
	if high > low:
		out.append(Rect2(inner_west if rear else inner_east - WORKS, low, WORKS, high - low))
	return out


func _draw(canvas: Node2D, sheet: Texture2D, start: Vector2, area: Rect2, tint: Color) -> void:
	for i in _cells.size():
		var piece := area.intersection(_cells[i])
		if not piece.has_area():
			continue
		var from := _at[i] + (piece.position - _cells[i].position) * _density
		canvas.draw_texture_rect_region(
			sheet,
			Rect2(start + piece.position, piece.size),
			Rect2(from, piece.size * _density),
			tint
		)


## The open passage of a long wall at [param ground] (WallDoors): the dark way through.
static func open_door(canvas: Node2D, ground: Vector2, light: Color) -> void:
	var foot := BattleSpace.project(ground) + Vector2(0.0, DOOR_FOOT)
	var way := PackedVector2Array([foot + Vector2(DOOR.x, 0.0), foot - Vector2(DOOR.x, 0.0)])
	var spring := foot - Vector2(0.0, DOOR.y - DOOR.x)
	for k in 9:
		way.append(spring + Vector2.LEFT.rotated(PI * k / 8.0) * DOOR.x)
	canvas.draw_colored_polygon(way, Color(0.05, 0.045, 0.04) * Color(light, 1.0))


## What a module's picture depends on beside its own state: its neighbours in ruins.
static func neighbours(wall: SiegeFortress, block: SiegeSegment) -> int:
	return int(ruined(_beside(wall, block, -1))) | int(ruined(_beside(wall, block, 1))) << 1


## Draws the towers brought down (RingTurrets) as the stumps they left.
func fallen(canvas: Node2D, siege: SiegeBattle, light: Color) -> void:
	if siege.ring_turrets == null:
		return
	var start := origin(siege.fortress)
	for row in siege.ring_turrets.plan:
		var tower := siege.ring_turrets.towers[row.phase]
		var key := tower_key(siege.fortress, row)
		if tower.hp <= 0 and _towers.has(key):
			var area := _towers[key]
			_draw(canvas, _sheets[FALLEN], start, area, MarchFortress.stone_tint(light))


static func tower_key(wall: SiegeFortress, row: RingTurretLayout.Placed) -> String:
	if row.pennon:
		return row.cell
	var gate := wall.segment(row.section)
	return ("rear%d" if row.outward.x < 0.0 else "front%d") % place(wall, gate)


## The silhouette of the turret at [param row], on the canvas (picking and the health bar).
func tower_area(wall: SiegeFortress, row: RingTurretLayout.Placed) -> Rect2:
	var area: Rect2 = _towers.get(tower_key(wall, row), Rect2())
	area.position += origin(wall)
	if row.pennon:
		return area.expand(BattleSpace.project(row.ground) + Vector2(0.0, 2.0))
	# The two towers of a gatehouse are one stamp: each has its own part, the farther one above.
	var apart := BattleSpace.project(row.ground - wall.center(wall.segment(row.section))).y
	area.size.y -= absf(apart) * 2.0
	if apart > 0.0:
		area.position.y += apart * 2.0
	return area


## Cracks across the walk and the faces of a damaged module: the lower its health, the more.
static func _cracks(canvas: Node2D, wall: SiegeFortress, block: SiegeSegment) -> void:
	var count := 2 if block.state() == SiegeSegment.State.DAMAGED else 5
	var area := wall.ring.rect(block) if block.index >= wall.segments.size() else Rect2()
	if not area.has_area():
		area = Rect2(
			wall.x - wall.half_width,
			block.band.x,
			wall.half_width * 2.0,
			block.band.y - block.band.x
		)
	crack(canvas, area, wall.height, block.index, count)


## [param count] cracks across the walk on [param area], the same ones for the same seed.
static func crack(canvas: Node2D, area: Rect2, height: float, roll_of: int, count: int) -> void:
	for k in count:
		var roll := hash([roll_of, k])
		var at := BattleSpace.project(
			(
				area.position
				+ area.size * Vector2(0.2 + roll % 61 / 100.0, 0.15 + (roll / 61) % 71 / 100.0)
			),
			height
		)
		var line := PackedVector2Array([at])
		var turn := float((roll / 7919) % 628) / 100.0
		for step in 4:
			roll = hash(roll)
			turn += (roll % 100 - 50) / 60.0
			line.append(line[-1] + Vector2.from_angle(turn) * Vector2(9.0, 6.0))
		canvas.draw_polyline(line, INK, 2.2, true)
		line = Transform2D(0.0, Vector2(1.0, 1.4)) * line
		canvas.draw_polyline(line, EDGE, 0.8, true)
