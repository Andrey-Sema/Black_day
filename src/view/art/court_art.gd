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
	if not entry.has("court") or not ResourceLoader.exists(path, "Texture2D"):
		return null
	var art := CourtArt.new()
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
func wall(
	canvas: Node2D, area: Rect2, across: bool, tint: Color, others: Array[Rect2]
) -> void:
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
	var foot := BattleSpace.project(area.get_center())
	var run := "across" if across else "along"
	_piece(canvas, run + ("_mid0" if before else "_start"), foot, tint)
	_piece(canvas, run + ("_mid1" if after else "_end"), foot, tint)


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


func tower(canvas: Node2D, row: int, foot: Vector2, tint: Color) -> void:
	_piece(canvas, _kinds[row], BattleSpace.project(foot), tint)


func _piece(canvas: Node2D, piece: String, foot: Vector2, tint: Color) -> void:
	var cell := _cells[piece]
	var at := foot + _offsets[_names.find(piece)]
	canvas.draw_texture_rect_region(_sheet, Rect2(at, cell.size / _density), cell, tint)
