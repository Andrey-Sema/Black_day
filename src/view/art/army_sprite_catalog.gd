class_name ArmySpriteCatalog
extends RefCounted
## References the original ground-unit atlases and their team color masks.

const ROOT: String = "res://assets/art/units/army/unit_"
const OFFICER_ROOT := "res://assets/art/units/army/captains/unit_"
const TROOP_ATTACK_ROOT := "res://assets/art/units/army/attack2/unit_"
const VIEW_ROOT := "res://assets/art/units/army/views/unit_"
const OFFICER_PREFIX := "player_"
const OFFICER_KINDS: Array[StringName] = [
	&"garrison",
	&"trade_house",
	&"militia_tutor",
	&"wall_watch",
	&"rider_sergeant",
	&"pike_captain",
	&"crossbow_master",
	&"outpost_captain",
	&"convoy_captain",
	&"battery_engineer",
	&"house_shield",
	&"falcon_marksman",
	&"siege_keeper",
	&"master_rider",
	&"last_line",
	&"bishop"
]
const CELL := Vector2(192.0, 144.0)
const FOOT := Vector2(64.0, 121.0)
const SCALE: float = 0.49
const GALLOP_ROW: int = 7
## A front or back view atlas (docs/art/SOLDIER_VIEWS_TRIAL.md): idle, walk, ready, attack,
## reload, climb and, in the newer ones, hit, in cells and with the foot point of the side atlas.
const VIEW_ROWS: int = 6
const VIEW_ROWS_HIT: int = 7
const VIEW_SUFFIXES: Array[String] = ["_front", "_back"]
## view_rows() of a type with neither view.
const NO_VIEWS := Vector2i(-1, -1)
## Types sculpted anew (tools/art/infantry_v4): their mask has a second dyed cloth in blue.
const TWO_CLOTHS: Array[StringName] = [
	&"swordsman",
	&"archer",
	&"sapper",
	&"militia",
	&"spearman",
	&"pikeman",
	&"halberdier",
	&"billman",
	&"rondashier",
	&"pavise",
	&"greatsword",
	&"swordmaster",
	&"crossbowman",
	&"arquebusier",
	&"slinger",
	&"standard",
	&"drummer",
	&"medic",
	&"drill_captain",
	&"war_captain"
]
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
## Units awaiting an approved atlas borrow a painted stand-in; their own move to KINDS.
const STAND_INS: Dictionary[StringName, StringName] = {
	&"field_officer": &"drill_captain",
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

## Around the art in a trimmed cell: the rim light samples up to 2.5 px beside a pixel.
const TRIM_PAD: int = 4
## What the ground shadow of soldiers.gdshader covers in a cell, on foot and mounted.
const SHADOW := Rect2i(38, 104, 82, 38)
const SHADOW_MOUNTED := Rect2i(14, 96, 130, 48)

static var _trims: Dictionary[StringName, Rect2i] = {}
static var _pairs: Dictionary[String, bool] = {}
static var _portraits: Dictionary[String, Texture2D] = {}
static var _troop_variants := -1
## Tests point this at generated atlases (set_view_root).
static var _view_root := VIEW_ROOT
## Rows of each view looked up, 0 for a view without art.
static var _view_found: Dictionary[String, int] = {}


static func officer_model(kind: StringName, episcopal: bool) -> StringName:
	var looks := &"bishop" if episcopal else kind
	var candidate := StringName(OFFICER_PREFIX + looks)
	return candidate if looks in OFFICER_KINDS and _officer_painted(candidate) else &"captain"


## A portrait cell, not a thumbnail. A caller retaining its own copied pixels can drop the
## full source sheet instead of keeping it cached through this AtlasTexture.
static func officer_portrait(
	kind: StringName, episcopal: bool, wounded: bool, retain_source: bool = true
) -> Texture2D:
	var model_id := officer_model(kind, episcopal)
	var key := "%s/%d" % [model_id, int(wounded)]
	if retain_source and _portraits.has(key):
		return _portraits[key]
	var portrait := AtlasTexture.new()
	portrait.atlas = texture(model_id, false)
	var injury := SliceRig.Pose.HIT if model_id == &"captain" else SliceRig.Pose.DEATH
	var y := CELL.y * injury if wounded else 0.0
	portrait.region = Rect2(Vector2(0.0, y), CELL)
	if retain_source:
		_portraits[key] = portrait
	return portrait


static func _officer_painted(kind: StringName) -> bool:
	if not String(kind).begins_with(OFFICER_PREFIX):
		return false
	return _pair(OFFICER_ROOT + kind, "", Vector2i(CELL) * Vector2i(SliceRig.FRAMES, 7))


static func _pair(root: String, suffix: String, size: Vector2i) -> bool:
	var key := root + suffix
	if not _pairs.has(key):
		var atlas := key + "_atlas.png"
		var textile := key + "_mask.png"
		var ok := ResourceLoader.exists(atlas) and ResourceLoader.exists(textile)
		if ok:
			ok = _image_size(atlas) == Vector2(size) and _image_size(textile) == Vector2(size)
		_pairs[key] = ok
	return _pairs[key]


static func _image_size(path: String) -> Vector2:
	var image := load(path) as Texture2D
	return image.get_size() if image != null else Vector2.ZERO


## What ArmyCells knows about [param kind]; empty for a type it does not have and for the
## generated views of tests.
static func _known(kind: StringName) -> PackedInt32Array:
	if _view_root != VIEW_ROOT or not ArmyCells.TABLE.has(kind):
		return PackedInt32Array()
	return PackedInt32Array(ArmyCells.TABLE[kind])


## ArmyCells.TABLE's row for [param kind], from its pictures: slow, it reads them all.
static func measure(kind: StringName) -> Array[int]:
	var bodies: Array[Image] = []
	for path in sheets(kind, false):
		bodies.append((load(path) as Texture2D).get_image())
	var part := _part(kind, bodies)
	return [
		part.position.x,
		part.position.y,
		part.size.x,
		part.size.y,
		int(_attack2_found(kind) >= 0),
		_view_found_height(kind, 0),
		_view_found_height(kind, 1)
	]


static func attack2_row(kind: StringName) -> int:
	var known := _known(kind)
	if not known.is_empty():
		return row_count(kind) if known[4] == 1 else -1
	return _attack2_found(kind)


static func _attack2_found(kind: StringName) -> int:
	if not painted(kind):
		return -1
	var prefix := OFFICER_ROOT if _officer_painted(kind) else TROOP_ATTACK_ROOT
	var width := int(CELL.x) * SliceRig.FRAMES
	var count := row_count(kind)
	if not _pair(prefix + kind, "_attack2", Vector2i(width, int(CELL.y))):
		return -1
	if (
		prefix == TROOP_ATTACK_ROOT
		and not _pair(ROOT + kind, "", Vector2i(width, int(CELL.y) * count))
	):
		return -1
	return count


static func troops_have_attack2() -> bool:
	if _troop_variants < 0:
		_troop_variants = 0
		for kind: StringName in KINDS.keys() + LOOKS.keys():
			if attack2_row(kind) >= 0:
				_troop_variants = 1
				break
	return _troop_variants == 1


static func model(def: UnitDef) -> StringName:
	if def.id == PlayerCaptainDeployment.UNIT:
		return &"captain"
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
	return KINDS.has(kind) or LOOKS.has(kind) or _officer_painted(kind)


## Where view atlases are looked for; "" restores the shipped place. Tests only.
static func set_view_root(root: String) -> void:
	_view_root = root if root != "" else VIEW_ROOT
	_view_found.clear()


## The first row of render_texture() holding the front (x) and back (y) view of [param kind],
## -1 for a view without both its atlas and mask of the right size.
static func view_rows(kind: StringName) -> Vector2i:
	var rows := NO_VIEWS
	if not painted(kind):
		return rows
	var next := render_row_count(kind)
	for view in VIEW_SUFFIXES.size():
		var height := view_height(kind, view)
		if height > 0:
			rows[view] = next
			next += height
	return rows


## All rows of render_texture(): render_row_count() and then the views.
static func atlas_row_count(kind: StringName) -> int:
	return render_row_count(kind) + view_height(kind, 0) + view_height(kind, 1)


## 1 where the front (x) or back (y) view of [param kind] has a hit row.
static func view_hits(kind: StringName) -> Vector2i:
	return Vector2i(
		int(view_height(kind, 0) == VIEW_ROWS_HIT), int(view_height(kind, 1) == VIEW_ROWS_HIT)
	)


## Rows of the front (0) or back (1) view of [param kind]; 0 without its art.
static func view_height(kind: StringName, view: int) -> int:
	var known := _known(kind)
	return known[5 + view] if not known.is_empty() else _view_found_height(kind, view)


static func _view_found_height(kind: StringName, view: int) -> int:
	if not painted(kind):
		return 0
	var view_name := kind + VIEW_SUFFIXES[view]
	if not _view_found.has(view_name):
		_view_found[view_name] = 0
		var path := _view_root + view_name
		var atlas := _view_image(path + "_atlas.png")
		var mask := _view_image(path + "_mask.png") if atlas != null else null
		for rows: int in [VIEW_ROWS, VIEW_ROWS_HIT]:
			var size := Vector2i(CELL) * Vector2i(SliceRig.FRAMES, rows)
			if mask != null and atlas.get_size() == size and mask.get_size() == size:
				_view_found[view_name] = rows
	return _view_found[view_name]


## The RGBA8 pixels of a view file, or null without it. Outside res:// (tests) it is a plain
## PNG, not an imported resource.
static func _view_image(path: String) -> Image:
	var image: Image = null
	if path.begins_with("res://"):
		if ResourceLoader.exists(path):
			image = (load(path) as Texture2D).get_image()
	elif FileAccess.file_exists(path):
		image = Image.load_from_file(path)
	if image != null:
		image.convert(Image.FORMAT_RGBA8)
	return image


## The base art remains unchanged, including the first strike and the mounted gallop.
static func row_count(kind: StringName) -> int:
	return GALLOP_ROW + 1 if kind in CAVALRY else SliceRig.Pose.size()


static func render_row_count(kind: StringName) -> int:
	var extra := attack2_row(kind)
	return extra + 1 if extra >= 0 else row_count(kind)


static func texture(kind: StringName, mask: bool) -> Texture2D:
	var base := OFFICER_ROOT if _officer_painted(kind) else ROOT
	var path := (
		base + kind + ("_mask.png" if mask else "_atlas.png")
		if painted(kind)
		else SliceRig.ROOT + kind + ("_atlas_mask.png" if mask else "_atlas.png")
	)
	return load(path) as Texture2D


## The part of the cell of [param kind] that some frame paints or its shadow covers. A type
## that ArmyCells does not have: known once render_texture() has built it, the whole cell before.
static func trim(kind: StringName) -> Rect2i:
	var known := _known(kind)
	if not known.is_empty():
		return Rect2i(known[0], known[1], known[2], known[3])
	return _trims.get(kind, Rect2i(Vector2i.ZERO, cell_of(kind)))


static func cell_of(kind: StringName) -> Vector2i:
	if painted(kind):
		return Vector2i(CELL)
	return Vector2i(320, 256 if kind == &"arquebusier" else 384)


## The battlefield samples both halves from one GPU texture. A frame can never draw with
## the body atlas of one draw and the textile coverage sampler of another. The cells are cut to
## trim(): more than half of a full cell is empty, and it would cost video memory and fill.
static func render_texture(kind: StringName) -> ImageTexture:
	var pictures: Array[Image] = []
	for path in sheets(kind, false) + sheets(kind, true):
		pictures.append(sheet_image(path))
	if _known(kind).is_empty():
		_trims[kind] = _part(kind, pictures.slice(0, pictures.size() / 2))
	return ImageTexture.create_from_image(
		joined(pictures, cell_of(kind), trim(kind), atlas_row_count(kind))
	)


## The files render_texture() is made of, in the order of its rows: the painted figures, or
## their dye [param mask]s.
static func sheets(kind: StringName, mask: bool) -> PackedStringArray:
	var end := "_mask.png" if mask else "_atlas.png"
	if not painted(kind):
		return [SliceRig.ROOT + kind + ("_atlas_mask.png" if mask else "_atlas.png")]
	var officer := _officer_painted(kind)
	var out := PackedStringArray([(OFFICER_ROOT if officer else ROOT) + kind + end])
	if attack2_row(kind) >= 0:
		out.append((OFFICER_ROOT if officer else TROOP_ATTACK_ROOT) + kind + "_attack2" + end)
	for view in VIEW_SUFFIXES.size():
		if view_height(kind, view) > 0:
			out.append(_view_root + kind + VIEW_SUFFIXES[view] + end)
	return out


## The pixels of one of sheets().
static func sheet_image(path: String) -> Image:
	return _view_image(path)


## The battle atlas of [param pictures] (the figures, then as many masks). Only pictures are
## touched here: SoldierAtlases runs it on the worker pool.
static func joined(pictures: Array[Image], cell: Vector2i, part: Rect2i, rows: int) -> Image:
	var size := part.size * Vector2i(SliceRig.FRAMES, rows)
	var out := Image.create_empty(size.x * 2, size.y, false, Image.FORMAT_RGBA8)
	var half := pictures.size() / 2
	_lay(out, pictures.slice(0, half), cell, part, 0)
	_lay(out, pictures.slice(half), cell, part, size.x)
	return out


static func _part(kind: StringName, bodies: Array[Image]) -> Rect2i:
	var whole := Rect2i(Vector2i.ZERO, cell_of(kind))
	if not painted(kind):
		return whole
	var part := _used(bodies, whole.size).grow(TRIM_PAD)
	return part.merge(SHADOW_MOUNTED if kind in CAVALRY else SHADOW).intersection(whole)


## The smallest part of a cell that holds the art of every frame of [param pages].
static func _used(pages: Array[Image], cell: Vector2i) -> Rect2i:
	var out := Rect2i()
	for sheet in pages:
		for y in range(0, sheet.get_height(), cell.y):
			for x in range(0, sheet.get_width(), cell.x):
				var used := sheet.get_region(Rect2i(Vector2i(x, y), cell)).get_used_rect()
				if used.has_area():
					out = out.merge(used) if out.has_area() else used
	return out


## Copies [param part] of every cell of [param pages], row after row, from column [param left].
static func _lay(onto: Image, pages: Array[Image], cell: Vector2i, part: Rect2i, left: int) -> void:
	var top := 0
	for sheet in pages:
		sheet.convert(Image.FORMAT_RGBA8)
		for y in range(0, sheet.get_height(), cell.y):
			for column in SliceRig.FRAMES:
				var from := Rect2i(Vector2i(column * cell.x, y) + part.position, part.size)
				onto.blit_rect(sheet, from, Vector2i(left + column * part.size.x, top))
			top += part.size.y
