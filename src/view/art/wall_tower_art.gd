class_name WallTowerArt
extends RefCounted
## The towers the player builds on the walls, in the stone and under the roof of their castle
## (tools/art/castles/wall_towers.py): one picture a castle, one cell a kind of tower.

const PATH: String = "res://assets/art/fortress/keeps/%d_wall_towers.webp"
const KINDS: Array[StringName] = [
	&"catapult",
	&"cannon",
	&"mortar",
	&"bombard",
	&"arrow",
	&"crossbow",
	&"watch",
	&"trapper",
	&"tar",
	&"flame",
	&"arcane",
	&"frost",
	&"healing",
]
## A cell and the foot of its tower, screen px.
const CELL := Vector2(176, 250)
const FOOT := Vector2(88, 206)

static var _sheets: Dictionary[int, Texture2D] = {}


static func sheet(wall: SiegeFortress) -> Texture2D:
	if wall.ring == null or wall.ring.shape_id == 0:
		return null
	var id := wall.ring.shape_id
	if not _sheets.has(id):
		var path := PATH % id
		_sheets[id] = load(path) if ResourceLoader.exists(path, "Texture2D") else null
	return _sheets[id]


## Whether [param entry] stands in the wall of a castle that has the picture of its kind.
static func shows(siege: SiegeBattle, entry: SiegeTower) -> bool:
	return (
		entry.hp > 0
		and entry.profile.id in KINDS
		and is_finite(TowerArt.module_width(siege, entry))
		and sheet(siege.fortress) != null
	)


static func paint(
	canvas: Node2D, foot: Vector2, entry: SiegeTower, siege: SiegeBattle, tint: Color
) -> void:
	var picture := sheet(siege.fortress)
	var slot := KINDS.find(entry.profile.id)
	var size := picture.get_size() / Vector2(KINDS.size(), 1.0)
	canvas.draw_texture_rect_region(
		picture, Rect2(foot - FOOT, CELL), Rect2(Vector2(slot * size.x, 0.0), size), tint
	)
