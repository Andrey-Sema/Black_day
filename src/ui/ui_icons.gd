class_name UiIcons
extends RefCounted
## Small pictures for the command bar and the field guide, cut from the battle art: a soldier
## of every unit, every tower, trap and keep building, and the bar's sections. The player sees
## what a button hires or builds before reading a word. Cached; null where no art exists.

## Section pictures of the command bar (CommandBar groups and pages).
const SECTION_UNITS: Dictionary[StringName, StringName] = {
	&"orders": &"standard",
	&"army": &"pikeman",
	&"infantry": &"swordsman",
	&"ranged": &"archer",
	&"cavalry": &"gendarme",
	&"mages": &"fire_mage",
	&"heroes": &"captain",
	&"support": &"medic",
	&"mercenaries": &"routier",
	&"squads": &"militia",
}
const CITADEL := "res://assets/art/fortress/citadel/"
const BUILDING_ART: Dictionary[String, String] = {
	"market": "market.png",
	"tenement": "income_house.png",
	"house": "house.png",
	"quarry": "quarry.png",
	"tiltyard": "tiltyard.png",
	"school": "school.png",
	"war_school": "war_school.png",
	"smithy": "smithy.png",
	"warehouse": "warehouse.png",
	"guild": "guild.png",
	"infirmary": "infirmary.png",
	"barracks": "barracks.png",
	"chapel": "chapel.png",
	"cathedral": "cathedral.png",
	"armory": "armory.png",
	"mercenary_camp": "mercenary_camp.png",
	"powder": "supply_cart.png",
	"mana": "well.png",
}
## The intact wall and the gate with both barriers shut, from the battlefield atlases.
const CLOSED_GATE_CELL: int = 3
static var _cache: Dictionary[String, Texture2D] = {}
static var _copy_officer_pair: bool = OS.has_feature("android")


## A standing soldier of [param def] (the first idle frame, cropped to the figure).
static func unit(def: UnitDef) -> Texture2D:
	if def == null:
		return null
	return model(ArmySpriteCatalog.model(def))


## A standing soldier of sprite model [param kind] (ArmySpriteCatalog).
static func model(kind: StringName) -> Texture2D:
	var key := "unit:" + String(kind)
	if not _cache.has(key):
		var painted: StringName = ArmySpriteCatalog.STAND_INS.get(kind, kind)
		var sheet := ArmySpriteCatalog.texture(painted, false)
		_cache[key] = _unit_thumbnail(sheet)
	return _cache[key]


## An officer's portrait cropped to the figure ([param wounded]: lying).
static func officer(kind: StringName, episcopal: bool, wounded: bool) -> Texture2D:
	var key := _officer_key(kind, episcopal, wounded)
	if not _cache.has(key):
		if _copy_officer_pair:
			_officer_pair(kind, episcopal)
		else:
			var portrait := (
				ArmySpriteCatalog.officer_portrait(kind, episcopal, wounded) as AtlasTexture
			)
			_cache[key] = _unit_thumbnail(portrait.atlas, Vector2i(portrait.region.position))
	return _cache[key]


static func _officer_key(kind: StringName, episcopal: bool, wounded: bool) -> String:
	return "officer:%s/%s/%s" % [kind, episcopal, wounded]


## A standing and a resting officer are cut from the same sheet, then the sheet can be freed.
## Read it once; opening the roster later with an injury does not reload a battle atlas.
static func _officer_pair(kind: StringName, episcopal: bool) -> void:
	var portrait := ArmySpriteCatalog.officer_portrait(kind, episcopal, true, false) as AtlasTexture
	var sheet := portrait.atlas
	var image := sheet.get_image() if sheet != null else null
	_cache[_officer_key(kind, episcopal, false)] = _unit_thumbnail(sheet, Vector2i.ZERO, image)
	_cache[_officer_key(kind, episcopal, true)] = _unit_thumbnail(
		sheet, Vector2i(portrait.region.position), image
	)


## Keep only the icon's pixels; never pin a full standalone battle atlas through the menu.
static func _unit_thumbnail(
	sheet: Texture2D, at := Vector2i.ZERO, source: Image = null
) -> Texture2D:
	var image := source if source != null else (sheet.get_image() if sheet != null else null)
	if image == null or image.is_empty():
		return _crop(sheet, Rect2(Vector2(at), ArmySpriteCatalog.CELL))
	if image.is_compressed() and image.decompress() != OK:
		return _crop(sheet, Rect2(Vector2(at), ArmySpriteCatalog.CELL))
	var cell := image.get_region(Rect2i(at, Vector2i(ArmySpriteCatalog.CELL)))
	var used := cell.get_used_rect()
	return ImageTexture.create_from_image(cell.get_region(used) if used.has_area() else cell)


## A tower of kind [param profile] (its own painting, else its cell of the tower atlas).
static func tower(profile: StringName) -> Texture2D:
	var key := "tower:" + String(profile)
	if not _cache.has(key):
		if profile == ArquebusGallery.PROFILE:
			_cache[key] = _crop(ArquebusGallery.ICON, Rect2())
			return _cache[key]
		var artillery := FortressArtillery.icon(profile)
		if artillery != null:
			_cache[key] = artillery
			return artillery
		var dressed := DefenseTowerDress.cell_for(profile)
		if dressed >= 0:
			var cell := DefenseTowerDress.region(dressed, DefenseTowerDress.CELL)
			_cache[key] = _crop(DefenseTowerDress.STRUCTURES, cell)
			return _cache[key]
		var secondary := DefenseTowerDress.secondary_cell_for(profile)
		if secondary >= 0:
			var cell := DefenseTowerDress.region(secondary, TowerArt.CELL)
			_cache[key] = _crop(DefenseTowerDress.SECONDARY, cell)
			return _cache[key]
		var own := TowerArt.own_picture(profile)
		var region := TowerArt.region(TowerArt.kind_for(profile), TowerArt.CELL)
		_cache[key] = _crop(own, Rect2()) if own != null else _crop(TowerArt.STRUCTURES, region)
	return _cache[key]


## A trap of mode [param mode] (stakes, moat, tar, caltrops, mine, ward).
static func trap(mode: StringName) -> Texture2D:
	return MarchFieldworks.ART.get(mode)


## A keep building (or supply) of [param kind], see BUILDING_ART.
static func building(kind: String) -> Texture2D:
	var key := "building:" + kind
	if not _cache.has(key):
		var path: String = CITADEL + BUILDING_ART.get(kind, "")
		_cache[key] = load(path) as Texture2D if BUILDING_ART.has(kind) else null
		if kind == "castle":
			_cache[key] = StonewatchStructures.KEEP
	return _cache[key]


## The picture of a command bar section or page [param id].
static func section(id: StringName) -> Texture2D:
	match id:
		&"build", &"towers":
			return tower(&"arrow")
		&"walls":
			return _fortification(id, MarchFortress.GATEHOUSE, CLOSED_GATE_CELL)
		&"traps":
			return trap(&"stakes")
		&"keep":
			return building("castle")
		&"wall_piece":
			return _fortification(id, MarchFortress.ATLAS, 0)
	return model(SECTION_UNITS[id]) if SECTION_UNITS.has(id) else null


static func gate(wall: SiegeFortress, block: SiegeSegment) -> Texture2D:
	if block == null:
		return section(&"walls")
	var atlas := MarchFortress.gate_atlas(wall, block)
	return _fortification(StringName(atlas.resource_path), atlas, CLOSED_GATE_CELL)


static func dress_gate(button: Button, wall: SiegeFortress, block: SiegeSegment) -> void:
	var picture := gate(wall, block)
	if button.icon != picture:
		UiTiles.set_icon(button, picture)


static func _fortification(id: StringName, atlas: Texture2D, cell: int) -> Texture2D:
	var key := "fortification:" + String(id)
	if not _cache.has(key):
		_cache[key] = _crop(atlas, MarchFortress.cell_region(cell))
	return _cache[key]


## [param region] of [param sheet] (the whole sheet for an empty region), trimmed to the
## painted pixels when the image can be read (not under the headless dummy renderer).
static func _crop(sheet: Texture2D, region: Rect2) -> Texture2D:
	if sheet == null:
		return null
	var area := region if region.has_area() else Rect2(Vector2.ZERO, sheet.get_size())
	var image := sheet.get_image()
	if image != null and not image.is_empty():
		if image.is_compressed():
			image.decompress()
		var used := image.get_region(Rect2i(area)).get_used_rect()
		if used.has_area():
			area = Rect2(area.position + Vector2(used.position), Vector2(used.size))
	var atlas := AtlasTexture.new()
	atlas.atlas = sheet
	atlas.region = area
	return atlas
