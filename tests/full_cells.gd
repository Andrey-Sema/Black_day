class_name FullCells
extends RefCounted
## The atlas a battle draws has its cells cut to ArmySpriteCatalog.trim(). This puts every cell
## back at its full size, so that tests compare it with the source pictures pixel by pixel.


static func atlas(kind: StringName) -> Image:
	var drawn := ArmySpriteCatalog.render_texture(kind).get_image()
	var part := ArmySpriteCatalog.trim(kind)
	var cell := Vector2i(ArmySpriteCatalog.CELL)
	var tiles := drawn.get_size() / part.size
	var out := Image.create_empty(tiles.x * cell.x, tiles.y * cell.y, false, drawn.get_format())
	for y in tiles.y:
		for x in tiles.x:
			var tile := Vector2i(x, y)
			out.blit_rect(drawn, Rect2i(tile * part.size, part.size), tile * cell + part.position)
	return out
