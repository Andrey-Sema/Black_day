class_name CitadelBuildings
extends RefCounted
## Courtyard modules share a straight front elevation and use ground-level anchors.
## The keep's outbuildings stand in two straight rows, one behind and one in front of the
## keep, on shared foundation lines and with even gaps (PLOTS, projected px from the keep's
## court). They used to be scattered through the yard between the keep and the wall, where
## the garrison forms up: soldiers stood inside the market.

const ROOT := "res://assets/art/fortress/citadel/"
## The painted keep is shared with the field (lit, with its own cast shadow).
const KEEP := StonewatchStructures.KEEP
const CAMP := preload(ROOT + "camp.png")
const STORE := preload(ROOT + "warehouse.png")
## Painted by the art pipeline (docs/art/TOWERS_AND_PROJECTILES.md); until the file exists the
## tenement borrows the market's picture.
const TENEMENT_PATH := ROOT + "tenement.png"
const BUILDINGS: Dictionary[String, Texture2D] = {
	"market": preload(ROOT + "market.png"),
	"smithy": preload(ROOT + "smithy.png"),
	"warehouse": STORE,
	"guild": preload(ROOT + "guild.png"),
	"infirmary": preload(ROOT + "infirmary.png"),
	"barracks": preload(ROOT + "barracks.png"),
}
const BACK_ROW: float = -215.0
const FRONT_ROW: float = 245.0
const PLOTS: Dictionary[String, Vector2] = {
	"guild": Vector2(-195.0, BACK_ROW),
	"barracks": Vector2(-52.0, BACK_ROW),
	"market": Vector2(90.0, BACK_ROW),
	"infirmary": Vector2(-120.0, FRONT_ROW),
	"smithy": Vector2(45.0, FRONT_ROW),
	"tenement": Vector2(210.0, FRONT_ROW),
}
## The second tenement stands beside the first.
const TENEMENT_STEP := Vector2(122.0, 0.0)
const KEEP_FOOT := Vector2(-30.0, 26.0)

static var _tenement: Texture2D
## How many tenements the courtyard being drawn has (set by courtyard()).
static var _count: int = 1


static func courtyard(
	canvas: Node2D, siege: SiegeBattle, buildings: Dictionary, tick: int, light := Color.WHITE
) -> void:
	var court := court_point(siege)
	var houses: Variant = buildings.get("tenement", 1)
	_count = DataConvert.to_int(houses) if houses is int or houses is float else 1
	for key: String in PLOTS:
		if buildings.has(key) and PLOTS[key].y < 0.0:
			_building(canvas, key, court, tick, light)
	StonewatchStructures.keep_at(canvas, court + KEEP_FOOT, light)
	for key: String in PLOTS:
		if buildings.has(key) and PLOTS[key].y > 0.0:
			_building(canvas, key, court, tick, light)


## The keep's court: where the road from the gate meets the keep (projected).
static func court_point(siege: SiegeBattle) -> Vector2:
	var wall := siege.fortress
	return BattleSpace.project(
		Vector2(siege.objective_x, wall.center(wall.segments[wall.gate_index]).y)
	)


static func plot_width(key: String) -> float:
	return 136.0 if key == "barracks" else 108.0


## Where [param key]'s picture is drawn around [param foot] (the keep for "keep").
static func footprint(key: String, foot: Vector2) -> Rect2:
	if key == "keep":
		return StonewatchStructures.keep_footprint(foot)
	var texture := picture(key)
	var size := texture.get_size() * (plot_width(key) / texture.get_width())
	return Rect2(foot - size * Vector2(0.5, 0.96), size)


## The picture of building [param key] (the tenement's own once painted).
static func picture(key: String) -> Texture2D:
	if key == "tenement":
		if _tenement == null:
			var own := ResourceLoader.exists(TENEMENT_PATH)
			_tenement = load(TENEMENT_PATH) if own else BUILDINGS["market"]
		return _tenement
	return BUILDINGS[key]


static func _building(canvas: Node2D, key: String, court: Vector2, tick: int, light: Color) -> void:
	var foot := court + PLOTS[key]
	if key == "tenement":
		for house in _count:
			paint(canvas, picture(key), foot + TENEMENT_STEP * house, 108.0, Color(light, 1.0))
		return
	paint(canvas, BUILDINGS[key], foot, plot_width(key), Color(light, 1.0))
	if key == "smithy":
		_forge(canvas, foot, tick)


static func paint(
	canvas: Node2D, texture: Texture2D, foot: Vector2, width: float, tint := Color.WHITE
) -> void:
	var size := texture.get_size() * (width / texture.get_width())
	canvas.draw_set_transform(foot + Vector2(width * 0.09, -3), 0, Vector2(1, 0.26))
	canvas.draw_circle(Vector2.ZERO, width * 0.59, Color(0.14, 0.16, 0.12, 0.18), true, -1, true)
	canvas.draw_circle(Vector2.ZERO, width * 0.47, Color(0.14, 0.16, 0.12, 0.22), true, -1, true)
	canvas.draw_set_transform(Vector2.ZERO)
	canvas.draw_texture_rect(texture, Rect2(foot - size * Vector2(0.5, 0.96), size), false, tint)


static func _forge(canvas: Node2D, foot: Vector2, tick: int) -> void:
	var hearth := foot + Vector2(19, -27)
	for i in 5:
		var time := fposmod(tick / 38.0 + i * 0.43, 1.0)
		var at := hearth + Vector2(cos(time * 3.5 + i) * time * 13.0, -time * 32.0)
		var spark := Color(1.0, 0.68, 0.29, 0.67 * sin(time * PI))
		canvas.draw_line(at, at + Vector2(-1.0, 2.0), spark, 1.25, true)
