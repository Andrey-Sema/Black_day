class_name CourtArt
extends RefCounted
## The walls within a castle's court (CastleShape.inner) and those the player raises, in the
## stone of the castle itself (tools/art/castles/plan.py, kit): a run along the screen and one
## down it are laid of half pieces, a parapet across them only where a run ends, and towers
## stand at the ends of the castle's own runs while a wall beside them does.

const SHEET: String = "%d_court.png"
## Two pieces this near each other (field px) are one run; a tower holds the walls it touches.
const TOUCH: float = 3.0

static var _castles: Dictionary[int, CourtArt] = {}

var _sheet: Texture2D
var _shape_id: int
var _density: float = 1.0
## The part of the sheet by the piece's name, and where it lies from the foot it is drawn at.
var _cells: Dictionary[String, Rect2] = {}
var _offsets := PackedVector2Array()
var _names: Array[String] = []
## Towers: field px from the middle of the court, and the piece's name.
var _drums := PackedVector2Array()
var _kinds: Array[String] = []


## The kit of [param wall]'s castle, or null: its field walls keep the plain masonry.
static func of(wall: SiegeFortress) -> CourtArt:
	if wall == null or wall.ring == null or wall.ring.shape_id == 0:
		return null
	var id := wall.ring.shape_id
	if not _castles.has(id):
		_castles[id] = _load(id)
	return _castles[id]


static func _load(id: int) -> CourtArt:
	var path := CastleArt.INDEX_PATH.get_base_dir().path_join(SHEET % id)
	var entry := CastleArt.entry(id)
	if not entry.has("court"):
		return null
	if not ResourceLoader.exists(path, "Texture2D"):
		var key := "walls/court_%d" % id
		if not StructureDamageArt.has_texture(key, StructureDamageArt.Stage.LIGHT):
			return null
		if not StructureDamageArt.has_texture(key, StructureDamageArt.Stage.HEAVY):
			return null
		for run: String in ["across", "along"]:
			if not StructureDamageArt.has_texture(key + "_" + run, StructureDamageArt.Stage.RUIN):
				return null
		path = path.get_basename() + ".webp"
		if not ResourceLoader.exists(path, "Texture2D"):
			return null
	var art := CourtArt.new()
	art._shape_id = id
	art._sheet = load(path) as Texture2D
	art._density = CastleArt.density()
	var court: Dictionary = entry["court"]
	for piece: String in court:
		var row: Array = court[piece]
		var numbers := PackedFloat32Array()
		for value: Variant in row:
			numbers.append(DataConvert.to_float(value))
		art._cells[piece] = Rect2(numbers[0], numbers[1], numbers[2], numbers[3])
		art._names.append(piece)
		art._offsets.append(Vector2(numbers[4], numbers[5]))
	for row: Array in entry["drums"]:
		art._drums.append(Vector2(DataConvert.to_float(row[0]), DataConvert.to_float(row[1])))
		art._kinds.append(str(row[2]))
	return art


## Draws the wall on [param area]; [param others] are the grounds of all the walls.
func paint(
	canvas: Node2D,
	area: Rect2,
	across: bool,
	tint: Color,
	others: Array[Rect2],
	damage := StructureDamageArt.Stage.INTACT
) -> bool:
	var run := "across" if across else "along"
	var foot := BattleSpace.project(area.get_center())
	if damage == StructureDamageArt.Stage.RUIN:
		var key := "walls/court_%d_%s" % [_shape_id, run]
		var size := MarchFortress.CELL * 2.0
		var rubble := StructureDamageArt.texture(key, damage, size)
		if rubble == null:
			return false
		canvas.draw_texture_rect(
			rubble, Rect2(foot - MarchFortress.FOOT, MarchFortress.CELL), false, tint
		)
		return true
	var before := false
	var after := false
	for other in others:
		var along := Vector2.RIGHT if across else Vector2.DOWN
		var step := other.get_center() - area.get_center()
		if absf(step.dot(along.orthogonal())) > TOUCH or other == area:
			continue
		var length := area.size.dot(along)
		before = before or absf(step.dot(along) + length) <= TOUCH
		after = after or absf(step.dot(along) - length) <= TOUCH
	var key := "walls/court_%d" % _shape_id
	var replacement := StructureDamageArt.texture(key, damage, _sheet.get_size())
	_piece(canvas, run + ("_mid0" if before else "_start"), foot, tint, replacement)
	_piece(canvas, run + ("_mid1" if after else "_end"), foot, tint, replacement)
	return replacement != null


## The feet of the towers that still stand, field px, with the row to pass to tower().
func standing(fortress: SiegeFortress, others: Array[Rect2]) -> Dictionary[int, Vector2]:
	var out: Dictionary[int, Vector2] = {}
	var middle := fortress.courtyard_bounds().get_center()
	for i in _drums.size():
		var foot := middle + _drums[i]
		for other in others:
			if other.grow(fortress.half_width + TOUCH).has_point(foot):
				out[i] = foot
				break
	return out


## The decorative drum is not a combat target. Its least damaged real supporting wall
## determines its visible stage. A ruin is only possible if this view actually saw a support
## collapse; a never-built, sold or unknown plot has no drum.
func drum_stage(works: FieldWorks, foot: Vector2, margin: float, ruins: FieldDamageRuins) -> int:
	var strongest := -1
	for support in works.walls:
		if not works.wall_rect(support).grow(margin).has_point(foot):
			continue
		var stage := int(StructureDamageArt.stage(support.hp, support.max_hp))
		strongest = stage if strongest < 0 else mini(strongest, stage)
	if strongest >= 0:
		return strongest
	if ruins != null:
		for support in ruins.walls:
			if works.wall_rect(support).grow(margin).has_point(foot):
				return StructureDamageArt.Stage.RUIN
	return -1


func drum_picture(row: int, damage: StructureDamageArt.Stage) -> Texture2D:
	var kind := _kinds[row]
	var key := "keeps/castle_%d_court_%s" % [_shape_id, kind]
	return StructureDamageArt.texture(key, damage, _cells[kind].size)


func tower(
	canvas: Node2D, row: int, foot: Vector2, tint: Color, damage := StructureDamageArt.Stage.INTACT
) -> void:
	var picture := drum_picture(row, damage)
	if picture == null:
		if damage != StructureDamageArt.Stage.RUIN:
			_piece(canvas, _kinds[row], BattleSpace.project(foot), tint)
		return
	var kind := _kinds[row]
	var at := BattleSpace.project(foot) + _offsets[_names.find(kind)]
	canvas.draw_texture_rect(picture, Rect2(at, _cells[kind].size / _density), false, tint)


func _piece(
	canvas: Node2D, piece: String, foot: Vector2, tint: Color, replacement: Texture2D = null
) -> void:
	var cell := _cells[piece]
	var at := foot + _offsets[_names.find(piece)]
	var paint_from := _sheet if replacement == null else replacement
	canvas.draw_texture_rect_region(paint_from, Rect2(at, cell.size / _density), cell, tint)
