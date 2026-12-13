class_name ArmySpriteCatalog
extends RefCounted
## References the original ground-unit atlases and their team color masks.

const ROOT: String = "res://assets/art/units/army/unit_"
const CELL := Vector2(192.0, 144.0)
const FOOT := Vector2(64.0, 121.0)
const SCALE: float = 0.49
const GALLOP_ROW: int = 7
const CAVALRY: Array[StringName] = [
	&"scout_rider", &"gendarme", &"winged_hussar", &"dragoon", &"reiter", &"captain_mounted"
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
	&"drill_captain": true,
	&"war_captain": true,
	&"shield_captain": true,
	&"faith_sword": true,
	&"badh_rodakh": true,
	&"patriarch": true,
}
## Mercenaries (0.17.0) wear the atlas of their counterpart of our own until their own are
## painted (docs/tasks/ART_TOWN_AND_MERCENARIES.md): a painted one moves to KINDS.
const STAND_INS: Dictionary[StringName, StringName] = {
	&"routier": &"militia",
	&"hobelar": &"scout_rider",
	&"longbowman": &"archer",
	&"gallowglass": &"billman",
	&"arbalester": &"crossbowman",
	&"stradiot": &"reiter",
	&"landsknecht": &"greatsword",
	&"janissary": &"arquebusier",
	&"cuirassier": &"gendarme",
}
## Alternate atlases for the mounted General and the enemy captains by faction.
const LOOKS: Dictionary[StringName, bool] = {
	&"captain_mounted": true,
	&"drill_captain_empire": true,
	&"drill_captain_horde": true,
	&"drill_captain_undead": true,
	&"drill_captain_beasts": true,
	&"war_captain_empire": true,
	&"war_captain_horde": true,
	&"war_captain_undead": true,
	&"war_captain_beasts": true,
	&"shield_captain_empire": true,
	&"shield_captain_horde": true,
	&"shield_captain_undead": true,
	&"shield_captain_beasts": true,
}
## Enemy captains wear the look of their faction (SimSquad.look, FactionCatalog.IDS order);
## the barons' look is the captain's own atlas.
const LOOK_SUFFIX: Array[String] = ["", "_empire", "_horde", "_undead", "_beasts"]
## Sheets made by sheet(), held weakly: a sheet lives while a batch draws with it.
static var _sheets: Dictionary[StringName, WeakRef] = {}


static func model(def: UnitDef) -> StringName:
	# Only the player General with the new combat rules rides. Legacy replays retain his foot art.
	if def.id == &"captain" and def.has_tag(&"cavalry"):
		return &"captain_mounted"
	if KINDS.has(def.id):
		return def.id
	if STAND_INS.has(def.id):
		return STAND_INS[def.id]
	return &"arquebusier" if def.is_ranged() else &"pikeman"


## The atlas of a captain of [param def] in [param look] (other units: model(def)).
static func captain_model(def: UnitDef, look: int) -> StringName:
	if look <= 0 or look >= LOOK_SUFFIX.size():
		return model(def)
	var kind := StringName(String(def.id) + LOOK_SUFFIX[look])
	return kind if LOOKS.has(kind) else model(def)


## Whether [param kind] is one of the painted atlases of this catalog (units and looks).
static func painted(kind: StringName) -> bool:
	return KINDS.has(kind) or LOOKS.has(kind)


static func row_count(kind: StringName) -> int:
	return GALLOP_ROW + 1 if kind in CAVALRY else SliceRig.Pose.size()


static func texture(kind: StringName, mask: bool) -> Texture2D:
	var path := (
		ROOT + kind + ("_mask.png" if mask else "_atlas.png")
		if painted(kind)
		else SliceRig.ROOT + kind + ("_atlas_mask.png" if mask else "_atlas.png")
	)
	return load(path) as Texture2D


## The atlas of [param kind] and its team mask side by side in one texture: the atlas on the
## left half, the mask on the right. The soldiers' shader reads both through TEXTURE. With the
## mask in a sampler of its own, some GPUs (Compatibility renderer) now and then sampled the
## mask in place of the atlas, and soldiers flickered into black silhouettes with red cloth.
static func sheet(kind: StringName) -> Texture2D:
	var held: WeakRef = _sheets.get(kind)
	var cached := held.get_ref() as Texture2D if held != null else null
	if cached != null:
		return cached
	var atlas := _rgba(texture(kind, false))
	var mask := _rgba(texture(kind, true))
	var size := atlas.get_size()
	if mask.get_size() != size:
		mask.resize(size.x, size.y, Image.INTERPOLATE_NEAREST)
	var both := Image.create_empty(size.x * 2, size.y, false, Image.FORMAT_RGBA8)
	both.blit_rect(atlas, Rect2i(Vector2i.ZERO, size), Vector2i.ZERO)
	both.blit_rect(mask, Rect2i(Vector2i.ZERO, size), Vector2i(size.x, 0))
	var made := ImageTexture.create_from_image(both)
	_sheets[kind] = weakref(made)
	return made


static func _rgba(source: Texture2D) -> Image:
	var image := source.get_image() if source != null else null
	if image == null or image.is_empty():
		var empty := Image.create_empty(CELL.x as int, CELL.y as int, false, Image.FORMAT_RGBA8)
		return empty
	if image.is_compressed():
		image.decompress()
	if image.get_format() != Image.FORMAT_RGBA8:
		image.convert(Image.FORMAT_RGBA8)
	return image
