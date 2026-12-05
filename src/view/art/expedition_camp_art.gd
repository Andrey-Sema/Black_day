class_name ExpeditionCampArt
extends RefCounted
## The original painted field kit. Reuse its files for both sides: no duplicate bakes or
## runtime recolour. The two extra ruin poses are assembled from the same stock paintings.

const WIDTH: float = 112.0
const ROOT := "res://assets/art/fortress/camp/"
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
