class_name WallTowerArt
extends RefCounted
## The towers the player builds into the walls, in the stone and under the roof of their castle
## (tools/art/castles/wall_towers.py): one picture a castle. The cannon and the ballista stand
## on an open deck and share one picture; its near parapet is drawn again over them.
## A cannon on open ground stands on the same tower.

const PATH: String = "res://assets/art/fortress/keeps/%d_wall_towers.webp"
const WEAPONS := preload("res://assets/art/fortress/keeps/wall_tower_weapons.webp")
const KINDS: Array[StringName] = [&"arrow", &"crossbow", &"cannon", &"ballista"]
## The open decks, in the order of the weapons' picture (each facing east, then west).
const ARMED: Array[StringName] = [&"cannon", &"ballista"]
## Cells of a castle's picture: the kinds, the same kinds worn, then these.
const RUIN: int = 8
const NEAR: int = 9
const GRID := Vector2(6, 2)
## A cell and the foot of its tower, screen px.
const CELL := Vector2(176, 250)
const FOOT := Vector2(88, 206)
## A cell of the weapons, the point of it that lies on the middle of the deck, and that point
## from the foot of the tower.
const WEAPON_CELL := Vector2(120, 100)
const WEAPON_PIVOT := Vector2(60, 60)
const DECK := Vector2(0, -83.25)
## Where a shot leaves an east-facing tower, from its foot. Bows shoot from the middle.
const EXITS: Dictionary[StringName, Vector2] = {
	&"crossbow": Vector2(30, -84), &"cannon": Vector2(48, -103.0), &"ballista": Vector2(40, -100.7)
}
## The ballista's string: the tips of the bow, and how far the nock comes back.
const TIPS: Array[Vector2] = [Vector2(15.7, -119.0), Vector2(15.7, -79.2)]
const LOOSED := Vector2(15.2, -100.6)
const DRAWN := Vector2(-18.4, -100.6)

static var _sheets: Dictionary[int, Texture2D] = {}


static func sheet(wall: SiegeFortress) -> Texture2D:
	if wall.ring == null or wall.ring.shape_id == 0:
		return null
	var id := wall.ring.shape_id
	if not _sheets.has(id):
		var path := PATH % id
		_sheets[id] = load(path) if ResourceLoader.exists(path, "Texture2D") else null
	return _sheets[id]


## Whether [param entry] is a cannon, or is built into the wall, of a castle that has the
## picture of its kind.
static func shows(siege: SiegeBattle, entry: SiegeTower) -> bool:
	return (
		entry.profile.id in KINDS
		and (entry.profile.id == &"cannon" or is_finite(TowerArt.module_width(siege, entry)))
		and sheet(siege.fortress) != null
	)


## The tower with its weapon. A fallen section buries what stood in it: its breach is the
## castle's own picture.
static func paint(
	canvas: Node2D, foot: Vector2, entry: SiegeTower, siege: SiegeBattle, light: Color
) -> void:
	var picture := sheet(siege.fortress)
	var tint := Color(light, 1.0)
	if entry.hp <= 0:
		var block := siege.fortress.segment(entry.section)
		if entry.on_field() or (block != null and block.hp > 0):
			_cell(canvas, foot, picture, RUIN, tint)
		return
	var worn := int(entry.hp * 2 < entry.max_hp(siege.catalog))
	_cell(canvas, foot, picture, KINDS.find(entry.profile.id) + worn * KINDS.size(), tint)
	var weapon := ARMED.find(entry.profile.id)
	if weapon < 0:
		return
	var west := int(TowerArt.bearing(siege.fortress, entry) < 0.0)
	var size := WEAPONS.get_size() / Vector2(ARMED.size() * 2.0, 1.0)
	canvas.draw_texture_rect_region(
		WEAPONS,
		Rect2(foot + DECK - WEAPON_PIVOT, WEAPON_CELL),
		Rect2(Vector2((weapon * 2 + west) * size.x, 0.0), size),
		tint
	)
	_cell(canvas, foot, picture, NEAR + worn, tint)


static func launch(foot: Vector2, kind: StringName, direction: float) -> Vector2:
	return foot + EXITS[kind] * Vector2(direction, 1.0)


## The moving part of a ballista: its string, and the bolt that lies on it.
static func paint_string(
	canvas: Node2D,
	foot: Vector2,
	entry: SiegeTower,
	direction: float,
	time: float,
	operable: bool,
	tint: Color
) -> void:
	var side := Vector2(direction, 1.0)
	var period := entry.profile.period
	var age := TowerWeaponArt.fire_age(entry, time) if operable else 0.0
	var pull := smoothstep(minf(3.0, period * 0.15), period * 0.85, age)
	var nock := foot + LOOSED.lerp(DRAWN, pull) * side
	var string := PackedVector2Array([foot + TIPS[0] * side, nock, foot + TIPS[1] * side])
	canvas.draw_polyline(string, Color("54402b") * tint, 1.8, true)
	canvas.draw_polyline(string, Color("d8c08c") * tint, 0.8, true)
	var stock := TowerWeaponArt.restock(age, period) if operable else 0.0
	if stock > 0.0:
		var tip := launch(foot, &"ballista", direction) - Vector2((1.0 - stock) * 20.0, 0) * side
		ProjectileArt.draw(
			canvas,
			&"ballista_bolt",
			tip,
			Vector2(direction, 0.0),
			Color(tint, minf(stock * 2.3, 1.0))
		)


static func _cell(
	canvas: Node2D, foot: Vector2, picture: Texture2D, index: int, tint: Color
) -> void:
	var size := picture.get_size() / GRID
	var across := int(GRID.x)
	var source := Rect2(Vector2(index % across, index / across) * size, size)
	canvas.draw_texture_rect_region(picture, Rect2(foot - FOOT, CELL), source, tint)
