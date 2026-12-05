class_name ExpeditionCampArt
extends RefCounted
## Player-only Blender sprites. Width matches the prior field kit; the ground pivot is
## the renderer's existing centered 0.96H anchor. Unknown kinds still use old assets.

const WIDTH: float = 112.0
## First nontransparent body pixel in each 2x standing bake, so titles stay over the roof.
const BODY_TOP: Dictionary[StringName, float] = {
	&"barracks": 51.0, &"infirmary": 60.0, &"workshop": 55.0, &"warehouse": 68.0
}
const ROOT := "res://assets/art/fortress/camp/expedition_"
const BUILDINGS: Dictionary[StringName, Texture2D] = {
	&"barracks": preload(ROOT + "barracks.png"),
	&"infirmary": preload(ROOT + "infirmary.png"),
	&"workshop": preload(ROOT + "workshop.png"),
	&"warehouse": preload(ROOT + "warehouse.png"),
}
const RUINS: Dictionary[StringName, Texture2D] = {
	&"barracks": preload(ROOT + "barracks_ruined.png"),
	&"infirmary": preload(ROOT + "infirmary_ruined.png"),
	&"workshop": preload(ROOT + "workshop_ruined.png"),
	&"warehouse": preload(ROOT + "warehouse_ruined.png"),
}


static func texture(kind: StringName, intact: bool = true) -> Texture2D:
	return (BUILDINGS if intact else RUINS).get(kind)
