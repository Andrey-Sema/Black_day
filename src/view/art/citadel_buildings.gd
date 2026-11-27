class_name CitadelBuildings
extends RefCounted
## Courtyard modules share a straight front elevation and use ground-level anchors.

const ROOT := "res://assets/art/fortress/citadel/"
const KEEP := preload(ROOT + "keep.png")
const TOWER := preload(ROOT + "watch.png")
const DAMAGED_TOWER := preload(ROOT + "watch_broken.png")
const CAMP := preload(ROOT + "camp.png")
const STORE := preload(ROOT + "warehouse.png")
const BUILDINGS: Dictionary[String, Texture2D] = {
	"market": preload(ROOT + "market.png"),
	"smithy": preload(ROOT + "smithy.png"),
	"warehouse": STORE,
	"guild": preload(ROOT + "guild.png"),
	"infirmary": preload(ROOT + "infirmary.png"),
	"barracks": preload(ROOT + "barracks.png"),
}
const PLOTS: Dictionary[String, Vector2] = {
	"guild": Vector2(0.33, -0.29),
	"barracks": Vector2(0.59, -0.21),
	"market": Vector2(0.40, -0.05),
	"smithy": Vector2(0.58, 0.24),
	"infirmary": Vector2(0.22, 0.31),
}


static func courtyard(canvas: Node2D, siege: SiegeBattle, buildings: Dictionary, tick: int) -> void:
	var wall := siege.fortress
	var span := wall.x - siege.objective_x
	var gate := wall.segments[wall.gate_index]
	var court := BattleSpace.project(Vector2(siege.objective_x, gate.center()))
	var depth := BattleSpace.DEPTH * wall.bounds.size.y
	for key: String in PLOTS:
		if not buildings.has(key):
			continue
		var foot := court + PLOTS[key] * Vector2(span, depth)
		paint(canvas, BUILDINGS[key], foot, 108 if key != "barracks" else 136)
		if key == "smithy":
			_forge(canvas, foot, tick)
	paint(canvas, KEEP, court + Vector2(-35, 15), 214)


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
