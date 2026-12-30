class_name CastleArt
extends RefCounted
## The castles drawn whole (tools/art/castles): curtains, bastions, towers and gatehouses are
## one piece of masonry baked in one picture, so nothing is stamped side by side and no joint
## can show. The battle still brings the walls down module by module: each module owns a piece
## of the screen and takes it from the picture of its state (standing, in ruins beside a
## standing neighbour, in ruins among ruins). Five sheets of one castle, one draw call a module.

const Breach = preload("res://src/view/art/castle_breach_art.gd")
const CornerDamage = preload("res://src/view/art/castle_corner_damage_art.gd")
const INDEX_PATH: String = "res://assets/art/fortress/keeps/keeps.json"
const ROOFS_PATH: String = "res://assets/art/fortress/keeps/roofs.json"
const SHEETS: Array[String] = ["intact", "even", "odd", "all", "fallen"]
const INTACT := 0
const EVEN := 1
const ODD := 2
const ALL := 3
const FALLEN := 4
const FRONT := -1
## Side door opening and foot offset in screen px.
const DOOR_FOOT: float = 28.0
const DOOR := Vector2(17.0, 38.0)
## Screen px from a module's ground line up to its walk (BattleSpace.HEIGHT of its height).
const WALK_LIFT: float = 60.0
## The runs along the screen meet the front and the rear this far inside them (field px).
const CORNER: float = 32.0
## The side walls' north/south screen boundaries (tools/art/castles/pack.py).
const INNER_NORTH: float = 72.0
const INNER_SOUTH: float = 232.0
## How far the works of the front and the rear reach into the court beyond their faces.
const WORKS: float = 160.0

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
var _shape_id: int = 0
var _gates: Dictionary[String, CastleGatePairArt.Pair] = {}
var _corner_ruins: Dictionary[String, Rect2] = {}
## The towers' tops (screen px from origin()) and whose they are: a corner's cell, a gate's
## key, or "" for a tower that stands or falls with its wall.
var _roofs: Array[PackedVector2Array] = []
var _roof_keys := PackedStringArray()
## While not empty, only what lies in these shapes (canvas px) is drawn.
var _clip: Array[PackedVector2Array] = []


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
	art._shape_id = id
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
	art._read_roofs(id)
	art._gates = CastleGatePairArt.read(id, art._density)
	art._corner_ruins = CornerDamage.read(id, art._density, art._whole, art._towers)
	art._whole = CornerDamage.with_ruins(art._whole, art._corner_ruins)
	return art


func _read_roofs(id: int) -> void:
	var raw: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(ROOFS_PATH))
	var rows: Array = (raw as Dictionary).get(str(id), []) if raw is Dictionary else []
	for row: Array in rows:
		var shape := PackedVector2Array()
		for i in range(1, row.size() - 1, 2):
			shape.append(Vector2(DataConvert.to_float(row[i]), DataConvert.to_float(row[i + 1])))
		_roof_keys.append(str(row[0]))
		_roofs.append(shape)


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
func module(canvas: Node2D, siege: SiegeBattle, block: SiegeSegment, light: Color) -> void:
	var wall := siege.fortress
	var tint := MarchFortress.stone_tint(light, block.captured)
	var sheet := _sheets[sheet_of(wall, block)]
	var start := origin(wall)
	var picture: Texture2D
	if not ruined(block):
		picture = StructureDamageArt.texture(
			wall_damage_key(), StructureDamageArt.stage(block.hp, block.max_hp), sheet.get_size()
		)
	if picture != null:
		sheet = picture
	var owned := areas(wall, block)
	var patches := _module_tower_patches(siege, block, owned)
	var paint := func(area: Rect2, trailing: bool) -> void:
		_draw_partition(canvas, _sheets[ALL] if trailing else sheet, start, area, tint, patches)
	Breach.paint(wall, block, owned, WALK_LIFT, paint)
	if (
		_clip.is_empty()
		and picture == null
		and not ruined(block)
		and block.state() != SiegeSegment.State.INTACT
	):
		CastleCracks.module(canvas, wall, block)


## Draws the tops of the standing towers once more, over the soldiers: whoever is behind a
## tower is hidden by it, whoever is before it is not (tools/art/castles/plan.py, roofs).
func tops(canvas: Node2D, siege: SiegeBattle, light: Color) -> void:
	var wall := siege.fortress
	var start := Transform2D(0.0, origin(wall))
	var gone := CastleRoofs.gone(siege)
	var blocks := wall.segments + wall.ring.pieces
	for i in _roofs.size():
		if gone.has(_roof_keys[i]):
			continue
		_clip = [start * _roofs[i]]
		var bounds := Rect2(_roofs[i][0], Vector2.ZERO)
		for point in _roofs[i]:
			bounds = bounds.expand(point)
		for block in blocks:
			if not ruined(block) and _paints(areas(wall, block), bounds):
				module(canvas, siege, block, light)
	_clip = []


func wall_damage_key() -> String:
	return "walls/castle_%d" % _shape_id


func wall_stages_used() -> bool:
	return not _gates.is_empty() or StructureDamageArt.has_stages(wall_damage_key())


class TowerPatch:
	var area: Rect2
	var sheet: Texture2D
	var source: Rect2


## Both stages must be present before a tower's footprint switches to independent composition.
## A silhouette removed in a texture's alpha is not erased by drawing it over another texture.
func _turret_key() -> String:
	return "keeps/castle_%d_turrets" % _shape_id


func _corner_key(cell: String) -> String:
	return "keeps/castle_%d_%s" % [_shape_id, cell]


func _both_stages(key: String) -> bool:
	return (
		StructureDamageArt.has_texture(key, StructureDamageArt.Stage.LIGHT)
		and StructureDamageArt.has_texture(key, StructureDamageArt.Stage.HEAVY)
	)


func _independent_corner(cell: String) -> bool:
	return _both_stages(_corner_key(cell)) or _both_stages(_turret_key())


func _tower_sheet(damage: StructureDamageArt.Stage) -> Texture2D:
	if damage == StructureDamageArt.Stage.RUIN:
		return _sheets[FALLEN]
	if damage == StructureDamageArt.Stage.INTACT:
		return _sheets[INTACT]
	return StructureDamageArt.texture(_turret_key(), damage, _sheets[INTACT].get_size())


## A local tower redraw may share pixels with the adjacent curtain. The authored breach
## must keep those pixels until it is repaired; never paint a solid edge back over a gap.
func _module_tower_patches(
	siege: SiegeBattle, block: SiegeSegment, owned: Array[Rect2]
) -> Array[TowerPatch]:
	var patches: Array[TowerPatch] = []
	if not ruined(block) and not _has_painted_wall_damage(block):
		patches = _tower_patches(siege, owned)
	return patches


## When a module has its own painted damage, do not replace those pixels with a corner
## crop containing healthy adjacent masonry. Procedural cracks still draw above the crop.
func _has_painted_wall_damage(block: SiegeSegment) -> bool:
	var damage := StructureDamageArt.stage(block.hp, block.max_hp)
	return (
		damage != StructureDamageArt.Stage.INTACT
		and StructureDamageArt.has_texture(wall_damage_key(), damage)
	)


func _corner_area(cell: String, damage: StructureDamageArt.Stage) -> Rect2:
	if damage == StructureDamageArt.Stage.RUIN and _corner_ruins.has(cell):
		return _corner_ruins[cell]
	return _towers[cell]


func _tower_patches(siege: SiegeBattle, owned: Array[Rect2]) -> Array[TowerPatch]:
	var result: Array[TowerPatch] = []
	if siege.ring_turrets == null:
		return result
	_corner_patches(siege, owned, result)
	_gate_patches(siege, owned, result)
	return result


func _corner_patches(siege: SiegeBattle, owned: Array[Rect2], result: Array[TowerPatch]) -> void:
	for row in siege.ring_turrets.plan:
		var tower := siege.ring_turrets.towers[row.phase]
		# A corner's art owns this rectangle. A paired gatehouse does not: its two
		# selecting envelopes overlap. Retain the legacy gate until its layers exist.
		if not row.pennon or tower.ring_masked or not _towers.has(row.cell):
			continue
		if not _independent_corner(row.cell):
			continue
		var patch := TowerPatch.new()
		var damage := StructureDamageArt.stage(tower.hp, tower.max_hp(siege.catalog))
		patch.area = _corner_area(row.cell, damage)
		if not _paints(owned, patch.area):
			continue
		patch.sheet = CornerDamage.picture(_corner_key(row.cell), damage, patch.area, _density)
		if patch.sheet == null:
			# Invalid or absent expanded art uses the original source rectangle, including
			# Crown's already accepted fallen sheet; never stretch a fallback to the new bounds.
			patch.area = _towers[row.cell]
			patch.sheet = _tower_sheet(damage)
		else:
			patch.source = Rect2(Vector2.ZERO, patch.sheet.get_size())
		if patch.sheet != null and _paints(owned, patch.area):
			result.append(patch)


func _gate_patches(siege: SiegeBattle, owned: Array[Rect2], result: Array[TowerPatch]) -> void:
	for id in _gates:
		var pair := _gates[id]
		if not _paints(owned, pair.area):
			continue
		var damage := _pair_damage(siege, id, pair)
		if damage <= 0:
			continue
		var sheet := CastleGatePairArt.sheet(_shape_id)
		if sheet == null or not pair.fits(sheet):
			continue
		var patch := TowerPatch.new()
		patch.area = pair.area
		patch.source = pair.cells[damage]
		patch.sheet = sheet
		result.append(patch)


## The wall and a tower can have different HP. Crop the original before painting the
## replacement so transparent pixels really remove missing stone or roof.
func _draw_partition(
	canvas: Node2D,
	wall_sheet: Texture2D,
	start: Vector2,
	area: Rect2,
	tint: Color,
	patches: Array[TowerPatch]
) -> void:
	var rest: Array[Rect2] = [area]
	for patch in patches:
		if patch.sheet == wall_sheet:
			continue
		var next: Array[Rect2] = []
		for box in rest:
			var inside := box.intersection(patch.area)
			if not inside.has_area():
				next.append(box)
				continue
			_draw_patch(canvas, patch, start, inside, tint)
			next.append_array(remainder(box, inside))
		rest = next
	for box in rest:
		_draw(canvas, wall_sheet, start, box, tint)


func _draw_patch(
	canvas: Node2D, patch: TowerPatch, start: Vector2, area: Rect2, tint: Color
) -> void:
	if not patch.source.has_area():
		_draw(canvas, patch.sheet, start, area, tint)
		return
	var scale := patch.source.size / patch.area.size
	var from := patch.source.position + (area.position - patch.area.position) * scale
	_blit(
		canvas,
		patch.sheet,
		Rect2(start + area.position, area.size),
		Rect2(from, area.size * scale),
		tint
	)


## The four disjoint strips around the inner rectangle. Never cover a damaged tower twice.
static func remainder(outer: Rect2, cut: Rect2) -> Array[Rect2]:
	var a := outer.position
	var b := outer.end
	var c := cut.position
	var d := cut.end
	var out: Array[Rect2] = []
	for box: Rect2 in [
		Rect2(a.x, a.y, outer.size.x, c.y - a.y),
		Rect2(a.x, d.y, outer.size.x, b.y - d.y),
		Rect2(a.x, c.y, c.x - a.x, cut.size.y),
		Rect2(d.x, c.y, b.x - d.x, cut.size.y),
	]:
		if box.has_area():
			out.append(box)
	return out


## Changes in a turret invalidate only the modules that paint its rectangle.
func turret_row(siege: SiegeBattle, block: SiegeSegment) -> int:
	if siege.ring_turrets == null or ruined(block) or _has_painted_wall_damage(block):
		return 0
	var owned := areas(siege.fortress, block)
	var key: int = 0
	for id in _gates:
		var pair := _gates[id]
		if _paints(owned, pair.area):
			key = key * 17 + (1 + _pair_damage(siege, id, pair))
	for row in siege.ring_turrets.plan:
		if not row.pennon or not _towers.has(row.cell):
			continue
		var tower := siege.ring_turrets.towers[row.phase]
		var damage := StructureDamageArt.stage(tower.hp, tower.max_hp(siege.catalog))
		var area := _corner_area(row.cell, damage)
		if not _paints(owned, area) or not _independent_corner(row.cell):
			continue
		key = key * 8 + (1 if tower.ring_masked else (2 + damage))
	return key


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
		var across: Array[Rect2] = []
		if right > left:
			across.append(Rect2(left, from, right - left, to - from))
		return across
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
		_blit(
			canvas,
			sheet,
			Rect2(start + piece.position, piece.size),
			Rect2(from, piece.size * _density),
			tint
		)


## Draws the texture's part, or only what of it lies in the shapes of _clip.
func _blit(canvas: Node2D, sheet: Texture2D, area: Rect2, source: Rect2, tint: Color) -> void:
	if _clip.is_empty():
		canvas.draw_texture_rect_region(sheet, area, source, tint)
		return
	var frame := PackedVector2Array(
		[
			area.position,
			Vector2(area.end.x, area.position.y),
			area.end,
			Vector2(area.position.x, area.end.y)
		]
	)
	var onto := Transform2D(0.0, source.size / area.size, 0.0, source.position)
	for shape in _clip:
		for part in Geometry2D.intersect_polygons(shape, frame):
			if Geometry2D.triangulate_polygon(part).is_empty():
				continue
			var uvs := PackedVector2Array()
			for point in part:
				uvs.append(onto * (point - area.position) / sheet.get_size())
			canvas.draw_colored_polygon(part, tint, uvs, sheet)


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
		if row.pennon and _independent_corner(row.cell):
			continue
		var tower := siege.ring_turrets.towers[row.phase]
		var key := tower_key(siege.fortress, row)
		if not row.pennon and _has_pair(siege, key):
			continue
		if tower.hp <= 0 and _towers.has(key):
			var area := _towers[key]
			_draw(canvas, _sheets[FALLEN], start, area, MarchFortress.stone_tint(light))


func _has_pair(siege: SiegeBattle, key: String) -> bool:
	var pair := _gates.get(key) as CastleGatePairArt.Pair
	return (
		pair != null
		and _pair_damage(siege, key, pair) > 0
		and pair.fits(CastleGatePairArt.sheet(_shape_id))
	)


## The baked pair also includes its immediate masonry. Until those layers are separated
## it may replace only whole wall pieces. Never conceal an actual break or wound in the wall.
func _pair_damage(siege: SiegeBattle, key: String, pair: CastleGatePairArt.Pair) -> int:
	var damage := _gate_damage(siege, key)
	if damage <= 0:
		return damage
	var wall := siege.fortress
	for block in wall.segments:
		if _covers_damaged_wall(wall, block, pair.area):
			return -1
	if wall.ring != null:
		for block in wall.ring.pieces:
			if _covers_damaged_wall(wall, block, pair.area):
				return -1
	return damage


func _covers_damaged_wall(wall: SiegeFortress, block: SiegeSegment, patch: Rect2) -> bool:
	return (block.dismantled or block.hp < block.max_hp) and _paints(areas(wall, block), patch)


## The nearer tower has greater field Y. Its condition occupies the major index.
static func _gate_damage(siege: SiegeBattle, key: String) -> int:
	var near := -1
	var far := -1
	var wall := siege.fortress
	for row in siege.ring_turrets.plan:
		if row.pennon or tower_key(wall, row) != key:
			continue
		var tower := siege.ring_turrets.towers[row.phase]
		if tower.ring_masked:
			return -1
		var grade := StructureDamageArt.stage(tower.hp, tower.max_hp(siege.catalog))
		if row.ground.y > wall.center(wall.segment(row.section)).y:
			near = grade
		else:
			far = grade
	return -1 if near < 0 or far < 0 else CastleGatePairArt.cell_index(near, far)


static func _paints(owned: Array[Rect2], area: Rect2) -> bool:
	return owned.any(func(box: Rect2) -> bool: return box.intersects(area))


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
