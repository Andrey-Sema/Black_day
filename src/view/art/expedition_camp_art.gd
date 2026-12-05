class_name ExpeditionCampArt
extends RefCounted
## The original painted field kit. Reuse its files for both sides: no duplicate bakes or
## runtime recolour. The two extra ruin poses are assembled from the same stock paintings.

const WIDTH: float = 112.0
const ROOT := "res://assets/art/fortress/camp/"
const FOOTING := preload(ROOT + "expedition_footing.png")
const FOOTING_CELL := Vector2(144.0, 56.0)
const FOOTING_COLUMNS: Dictionary[StringName, int] = {
	&"barracks": 0, &"infirmary": 1, &"workshop": 2, &"warehouse": 3
}
## First used pixel row of each original PNG, for the name's height over the cloth.
const BODY_TOP: Dictionary[StringName, float] = {
	&"barracks": 1.0, &"infirmary": 1.0, &"workshop": 0.0, &"warehouse": 1.0
}
const BUILDINGS: Dictionary[StringName, Texture2D] = {
	&"barracks": preload(ROOT + "works_barracks.png"),
	&"infirmary": preload(ROOT + "works_infirmary.png"),
	&"workshop": preload(ROOT + "camp_works.png"),
	&"warehouse": preload(ROOT + "works_warehouse.png"),
}
const RUINS: Dictionary[StringName, Texture2D] = {
	&"barracks": preload(ROOT + "barons_ruined.png"),
	&"infirmary": preload(ROOT + "expedition_infirmary_ruined.png"),
	&"workshop": preload(ROOT + "workshop_ruins.png"),
	&"warehouse": preload(ROOT + "expedition_warehouse_ruined.png"),
}


static func texture(kind: StringName, intact: bool = true) -> Texture2D:
	return (BUILDINGS if intact else RUINS).get(kind)


## Single baked layer: track, stance under the structure, and soft foot shadows.
## Painted before the buildings so adjacent footprints never cover their bodies.
static func paint_footing(canvas: Node2D, kind: StringName, foot: Vector2, light: Color) -> void:
	var column: int = FOOTING_COLUMNS.get(kind, -1)
	if column < 0:
		return
	var source := Rect2(Vector2(column * FOOTING_CELL.x, 0.0), FOOTING_CELL)
	var destination := Rect2(foot - FOOTING_CELL * 0.5, FOOTING_CELL)
	canvas.draw_texture_rect_region(FOOTING, destination, source, Color(light, 1.0))


static func paint_body(canvas: Node2D, sprite: Texture2D, foot: Vector2, light: Color) -> void:
	var size := sprite.get_size() * (WIDTH / sprite.get_width())
	canvas.draw_texture_rect(
		sprite, Rect2(foot - size * Vector2(0.5, 0.96), size), false, Color(light, 1.0)
	)
