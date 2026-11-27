class_name ArmySpriteCatalog
extends RefCounted
## References the original ground-unit atlases and their team color masks.

const ROOT: String = "res://assets/art/units/army/unit_"
const CELL := Vector2(192.0, 144.0)
const FOOT := Vector2(64.0, 121.0)
const SCALE: float = 0.49
const GALLOP_ROW: int = 7
const CAVALRY: Array[StringName] = [
	&"scout_rider", &"gendarme", &"winged_hussar", &"dragoon", &"reiter"
]
const KINDS: Dictionary[StringName, bool] = {
	&"militia": true,
	&"swordsman": true,
	&"halberdier": true,
	&"archer": true,
	&"crossbowman": true,
	&"scout_rider": true,
	&"gendarme": true,
	&"rondashier": true,
	&"sapper": true,
	&"pavise": true,
	&"medic": true,
	&"standard": true,
	&"drummer": true,
	&"captain": true,
	&"fire_mage": true,
	&"frost_mage": true,
	&"life_mage": true,
	&"curse_mage": true,
	&"musketeer": true,
	&"winged_hussar": true,
	&"grenadier": true,
	&"witch_hunter": true,
	&"imperial_guard": true,
	&"orc_raider": true,
	&"goblin_sapper": true,
	&"tunneler": true,
	&"bone_guard": true,
	&"necromancer": true,
	&"troll": true,
	&"hill_giant": true,
	&"wight": true,
	&"saboteur": true,
	&"greatsword": true,
	&"swordmaster": true,
	&"spearman": true,
	&"billman": true,
	&"guard_pike": true,
	&"slinger": true,
	&"dragoon": true,
	&"reiter": true,
	&"marshal": true,
	&"warden": true,
	&"baron_general": true,
	&"imperial_marshal": true,
	&"grave_pike": true,
	&"grave_lord": true,
	&"risen": true,
	&"refugees": true,
	&"pikeman": true,
	&"arquebusier": true,
}


static func model(def: UnitDef) -> StringName:
	if KINDS.has(def.id):
		return def.id
	return &"arquebusier" if def.is_ranged() else &"pikeman"


static func row_count(kind: StringName) -> int:
	return GALLOP_ROW + 1 if kind in CAVALRY else SliceRig.Pose.size()


static func texture(kind: StringName, mask: bool) -> Texture2D:
	var path := (
		ROOT + kind + ("_mask.png" if mask else "_atlas.png")
		if KINDS.has(kind)
		else SliceRig.ROOT + kind + ("_atlas_mask.png" if mask else "_atlas.png")
	)
	return load(path) as Texture2D
