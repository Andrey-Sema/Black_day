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
## Where the passages of the long walls stand (screen px from origin(): the foot of the north
## and of the south arch) and the size of their opening.
const DOOR_FEET := Vector2(48.0, 1444.0)
const DOOR := Vector2(17.0, 38.0)
## Screen px from a module's ground line up to its walk (BattleSpace.HEIGHT of its height).
const WALK_LIFT: float = 60.0
## The runs along the screen meet the front and the rear this far inside them (field px).
const CORNER: float = 32.0
const INK := Color(0.13, 0.1, 0.08, 0.85)
const EDGE := Color(0.95, 0.9, 0.78, 0.3)

static var _castles: Dictionary[int, CastleArt] = {}
static var _index: Dictionary = {}

var _sheets: Array[Texture2D] = []
var _bands: Dictionary[String, Rect2] = {}
var _at: Dictionary[String, Vector2] = {}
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


static func _load(id: int) -> CastleArt:
	if _index.is_empty():
		var raw: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(INDEX_PATH))
		_index = raw if raw is Dictionary else {"": {}}
	if not _index.has(str(id)):
		return null
	var art := CastleArt.new()
	art._density = DataConvert.to_float(_index.get("density"), 1.0)
	for sheet in SHEETS:
		var path := INDEX_PATH.get_base_dir().path_join("%d_%s.png" % [id, sheet])
		if not ResourceLoader.exists(path, "Texture2D"):
			return null
		art._sheets.append(load(path) as Texture2D)
	var entry: Dictionary = _index[str(id)]
	var bands: Dictionary = entry["bands"]
	for band: String in bands:
		var row: Dictionary = bands[band]
		var at: Array = row["at"]
		art._bands[band] = _rect(row["area"])
		art._at[band] = Vector2(DataConvert.to_float(at[0]), DataConvert.to_float(at[1]))
	var towers: Dictionary = entry["towers"]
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


## The pieces of the picture that are [param block]'s, in screen px from origin().
func areas(wall: SiegeFortress, block: SiegeSegment) -> Array[Rect2]:
	var run := _run(wall, block)
	var inner_west := wall.ring.rear_x + CORNER - wall.x
	var inner_east := -CORNER
	var out: Array[Rect2] = []
	if run == SiegeRing.TOP or run == SiegeRing.BOTTOM:
		var left := maxf(block.band.x - wall.x, inner_west)
		var right := minf(block.band.y - wall.x, inner_east)
		if right > left:
			var band := _bands["north" if run == SiegeRing.TOP else "south"]
			out.append(Rect2(left, band.position.y, right - left, band.size.y))
		return out
	var top := (block.band.x - wall.bounds.position.y) * BattleSpace.DEPTH - WALK_LIFT
	var bottom := (block.band.y - wall.bounds.position.y) * BattleSpace.DEPTH - WALK_LIFT
	var north := _bands["north"]
	var south := _bands["south"]
	if block.band.x <= wall.bounds.position.y + 1.0:
		top = north.position.y
	if block.band.y >= wall.bounds.end.y - 1.0:
		bottom = south.end.y
	var rear := run == SiegeRing.REAR
	var middle := _bands["west" if rear else "east"]
	middle = middle.merge(_bands["west_low" if rear else "east_low"])
	var outer := north.position.x if rear else inner_east
	var width := inner_west - outer if rear else north.end.x - inner_east
	for band: Rect2 in [north, south]:
		out.append(Rect2(outer, top, width, bottom - top).intersection(band))
	out.append(Rect2(middle.position.x, top, middle.size.x, bottom - top).intersection(middle))
	return out.filter(func(area: Rect2) -> bool: return area.has_area())


func _draw(
	canvas: Node2D, sheet: Texture2D, start: Vector2, area: Rect2, tint: Color
) -> void:
	for band: String in _bands:
		var piece := area.intersection(_bands[band])
		if not piece.has_area():
			continue
		var source := Rect2(
			_at[band] + (piece.position - _bands[band].position) * _density, piece.size * _density
		)
		canvas.draw_texture_rect_region(
			sheet, Rect2(start + piece.position, piece.size), source, tint
		)


## The open passage of a long wall at [param ground] (WallDoors): the dark way through.
static func open_door(canvas: Node2D, wall: SiegeFortress, ground: Vector2, light: Color) -> void:
	var start := origin(wall)
	var south := ground.y > wall.bounds.get_center().y
	var foot := Vector2(ground.x, start.y + (DOOR_FEET.y if south else DOOR_FEET.x))
	var way := PackedVector2Array([foot + Vector2(DOOR.x, 0.0), foot - Vector2(DOOR.x, 0.0)])
	var spring := foot - Vector2(0.0, DOOR.y - DOOR.x)
	for k in 9:
		way.append(spring + Vector2.LEFT.rotated(PI * k / 8.0) * DOOR.x)
	canvas.draw_colored_polygon(way, Color(0.05, 0.045, 0.04) * Color(light, 1.0))


## What a module's picture depends on beside its own state: its neighbours in ruins.
static func neighbours(wall: SiegeFortress, block: SiegeSegment) -> int:
	return (
		int(ruined(_beside(wall, block, -1))) | int(ruined(_beside(wall, block, 1))) << 1
	)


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
	return Rect2(origin(wall) + area.position, area.size)


## Cracks across the walk and the faces of a damaged module: the lower its health, the more.
static func _cracks(canvas: Node2D, wall: SiegeFortress, block: SiegeSegment) -> void:
	var count := 2 if block.state() == SiegeSegment.State.DAMAGED else 5
	var area := wall.ring.rect(block) if block.index >= wall.segments.size() else Rect2()
	if not area.has_area():
		area = Rect2(
			wall.x - wall.half_width, block.band.x, wall.half_width * 2.0, block.band.y - block.band.x
		)
	for k in count:
		var roll := hash([block.index, k])
		var at := BattleSpace.project(
			(
				area.position
				+ area.size * Vector2(0.2 + roll % 61 / 100.0, 0.15 + (roll / 61) % 71 / 100.0)
			),
			wall.height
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
