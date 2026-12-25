class_name ArmySpriteCatalog
extends RefCounted
## References the original ground-unit atlases and their team color masks.

const ROOT: String = "res://assets/art/units/army/unit_"
const OFFICER_ROOT := "res://assets/art/units/army/captains/unit_"
const TROOP_ATTACK_ROOT := "res://assets/art/units/army/attack2/unit_"
const OFFICER_PREFIX := "player_"
const FACTION_ROOT := "res://assets/art/units/army/factions/"
const CULTURES: Array[String] = ["erenwald", "sarven"]
## Approved contract troop appearances, without replacing legacy stand-ins in other factions.
const FACTION_MERCENARIES: Array[StringName] = [
	&"routier", &"gallowglass", &"landsknecht", &"longbowman", &"arbalester", &"janissary"
]
## Conservative bounds of soldiers.gdshader's infantry foot shadow, mirrored both ways.
const FACTION_SHADOW := Rect2i(11, 111, 107, 31)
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

static var _pairs: Dictionary[String, bool] = {}
static var _portraits: Dictionary[String, Texture2D] = {}
static var _troop_variants := -1
## Tests point this at generated atlases (set_view_root).
static var _view_root := "res://assets/art/units/army/views/unit_"
## Rows of each view looked up, 0 for a view without art.
static var _view_found: Dictionary[String, int] = {}
static var _faction_found: Dictionary[StringName, bool] = {}
static var _faction_crops: Dictionary[StringName, Rect2i] = {}


## New looks are a separate visual key, not a simulation unit ID. A half-delivered
## appearance never replaces the old atlas.
static func faction_model(def: UnitDef, culture: String) -> StringName:
	var base := model(def)
	if culture not in CULTURES or base in CAVALRY:
		return base
	if base != def.id and def.id not in FACTION_MERCENARIES:
		return base
	if not KINDS.has(def.id) and def.id not in FACTION_MERCENARIES:
		return base
	var candidate := StringName(culture + "/" + String(def.id))
	return candidate if _faction_painted(candidate) else base


static func _faction_path(kind: StringName) -> String:
	var key := String(kind).split("/", false, 1)
	if key.size() != 2 or key[0] not in CULTURES:
		return ""
	var role := StringName(key[1])
	if not KINDS.has(role) and role not in FACTION_MERCENARIES:
		return ""
	return FACTION_ROOT + key[0] + "/unit_" + key[1]


static func _faction_painted(kind: StringName) -> bool:
	var prefix := _faction_path(kind)
	if prefix.is_empty():
		return false
	if not _faction_found.has(kind):
		var full := Vector2i(CELL) * Vector2i(SliceRig.FRAMES, VIEW_ROWS_HIT)
		var row := Vector2i(full.x, int(CELL.y))
		var valid := _pair(prefix, "", full) and _pair(prefix, "_attack2", row)
		for side: String in VIEW_SUFFIXES:
			valid = valid and _pair(prefix, side, full)
			valid = valid and _pair(prefix, side + "_attack2", row)
		_faction_found[kind] = valid
	return _faction_found[kind]


static func _view_path(kind: StringName, view: int) -> String:
	var prefix := _faction_path(kind)
	if prefix.is_empty():
		prefix = _view_root + String(kind)
	return prefix + VIEW_SUFFIXES[view]


## The bake keeps the original logical 192×144 cells. Faction packs carry a
## conservative, offline-computed common crop for every pose, direction and
## mask. Runtime uploads only that rectangle, with the same world foot point.
static func crop_of(kind: StringName) -> Rect2i:
	var full := Rect2i(Vector2i.ZERO, Vector2i(CELL))
	if not _faction_painted(kind):
		return full
	if not _faction_crops.has(kind):
		var crop := full
		var path := _faction_path(kind) + "_crop.json"
		var raw: Variant = null
		if FileAccess.file_exists(path):
			raw = DataConvert.parse_json(FileAccess.get_file_as_string(path))
		if raw is Array and (raw as Array).size() == 4:
			var value := Rect2i(
				DataConvert.to_int(raw[0]),
				DataConvert.to_int(raw[1]),
				DataConvert.to_int(raw[2]),
				DataConvert.to_int(raw[3])
			)
			if (
				value.has_area()
				and full.encloses(value)
				and value.encloses(FACTION_SHADOW)
				and value.has_point(Vector2i(FOOT))
			):
				crop = value
		_faction_crops[kind] = crop
	return _faction_crops[kind]


static func render_cell(kind: StringName) -> Vector2:
	return Vector2(crop_of(kind).size)


static func render_foot(kind: StringName) -> Vector2:
	return FOOT - Vector2(crop_of(kind).position)


## A complete faction variant has an independent second contact animation in all views.
static func view_attack2_rows(kind: StringName) -> Vector2i:
	if not _faction_painted(kind):
		return NO_VIEWS
	var rows := view_rows(kind)
	return rows + Vector2i(VIEW_ROWS_HIT, VIEW_ROWS_HIT)


static func officer_model(kind: StringName, episcopal: bool) -> StringName:
	var looks := &"bishop" if episcopal else kind
	var candidate := StringName(OFFICER_PREFIX + looks)
	return candidate if looks in OFFICER_KINDS and _officer_painted(candidate) else &"captain"


static func officer_portrait(kind: StringName, episcopal: bool, wounded: bool) -> Texture2D:
	var model_id := officer_model(kind, episcopal)
	var key := "%s/%d" % [model_id, int(wounded)]
	if not _portraits.has(key):
		var portrait := AtlasTexture.new()
		portrait.atlas = texture(model_id, false)
		var injury := SliceRig.Pose.HIT if model_id == &"captain" else SliceRig.Pose.DEATH
		var y := CELL.y * injury if wounded else 0.0
		portrait.region = Rect2(Vector2(0.0, y), CELL)
		_portraits[key] = portrait
	return _portraits[key]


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


static func attack2_row(kind: StringName) -> int:
	if not painted(kind):
		return -1
	if _faction_painted(kind):
		return row_count(kind)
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
	return KINDS.has(kind) or LOOKS.has(kind) or _officer_painted(kind) or _faction_painted(kind)


## Where view atlases are looked for; "" restores the shipped place. Tests only.
static func set_view_root(root: String) -> void:
	_view_root = root if root != "" else "res://assets/art/units/army/views/unit_"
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
			next += height + (1 if _faction_painted(kind) else 0)
	return rows


## All rows of render_texture(): render_row_count() and then the views.
static func atlas_row_count(kind: StringName) -> int:
	var extras := 2 if _faction_painted(kind) else 0
	return render_row_count(kind) + view_height(kind, 0) + view_height(kind, 1) + extras


## 1 where the front (x) or back (y) view of [param kind] has a hit row.
static func view_hits(kind: StringName) -> Vector2i:
	return Vector2i(
		int(view_height(kind, 0) == VIEW_ROWS_HIT), int(view_height(kind, 1) == VIEW_ROWS_HIT)
	)


## Rows of the front (0) or back (1) view of [param kind]; 0 without its art.
static func view_height(kind: StringName, view: int) -> int:
	# The faction pair gate already verifies all six texture sizes. Do not
	# decode the full atlases a second time to discover their row counts.
	if _faction_painted(kind):
		return VIEW_ROWS_HIT
	if not painted(kind):
		return 0
	var view_name := kind + VIEW_SUFFIXES[view]
	if not _view_found.has(view_name):
		_view_found[view_name] = 0
		var path := _view_path(kind, view)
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
	var faction := _faction_path(kind)
	if not faction.is_empty() and _faction_painted(kind):
		return load(faction + ("_mask.png" if mask else "_atlas.png")) as Texture2D
	var base := OFFICER_ROOT if _officer_painted(kind) else ROOT
	var path := (
		base + kind + ("_mask.png" if mask else "_atlas.png")
		if painted(kind)
		else SliceRig.ROOT + kind + ("_atlas_mask.png" if mask else "_atlas.png")
	)
	return load(path) as Texture2D


## The battlefield samples both halves from one GPU texture. A frame can never draw with
## the body atlas of one draw and the textile coverage sampler of another.
static func render_texture(kind: StringName) -> ImageTexture:
	var crop := crop_of(kind)
	if crop.size != Vector2i(CELL):
		return _render_cropped_faction(kind, crop)
	var body := texture(kind, false).get_image()
	var mask := texture(kind, true).get_image()
	assert(body.get_size() == mask.get_size(), "Soldier body and team mask must match.")
	body.convert(Image.FORMAT_RGBA8)
	mask.convert(Image.FORMAT_RGBA8)
	var size := body.get_size()
	var extra := attack2_row(kind)
	var height := size.y + int(CELL.y) if extra >= 0 else size.y
	var views := view_rows(kind)
	height += int(CELL.y) * (atlas_row_count(kind) - render_row_count(kind))
	var joined := Image.create_empty(size.x * 2, height, false, Image.FORMAT_RGBA8)
	var full := Rect2i(Vector2i.ZERO, size)
	joined.blit_rect(body, full, Vector2i.ZERO)
	joined.blit_rect(mask, full, Vector2i(size.x, 0))
	if extra >= 0:
		var root := OFFICER_ROOT if _officer_painted(kind) else TROOP_ATTACK_ROOT
		var prefix := _faction_path(kind) if _faction_painted(kind) else root + String(kind)
		_append_attack_row(joined, prefix + "_attack2_atlas.png", Vector2i(0, size.y))
		_append_attack_row(joined, prefix + "_attack2_mask.png", Vector2i(size.x, size.y))
	for view in VIEW_SUFFIXES.size():
		if views[view] >= 0:
			var path := _view_path(kind, view)
			var top := views[view] * int(CELL.y)
			_append(joined, _view_image(path + "_atlas.png"), Vector2i(0, top))
			_append(joined, _view_image(path + "_mask.png"), Vector2i(size.x, top))
			if _faction_painted(kind):
				var y := top + VIEW_ROWS_HIT * int(CELL.y)
				_append_attack_row(joined, path + "_attack2_atlas.png", Vector2i(0, y))
				_append_attack_row(joined, path + "_attack2_mask.png", Vector2i(size.x, y))
	return ImageTexture.create_from_image(joined)


static func _append_attack_row(atlas: Image, path: String, at: Vector2i) -> void:
	var texture_row := load(path) as Texture2D
	var pixels := texture_row.get_image()
	pixels.convert(Image.FORMAT_RGBA8)
	_append(atlas, pixels, at)


static func _append(atlas: Image, pixels: Image, at: Vector2i) -> void:
	atlas.blit_rect(pixels, Rect2i(Vector2i.ZERO, pixels.get_size()), at)


## Each blit stays inside its own source cell. The joined atlas never has a full
## padded intermediate, and the mask stays exact RGBA8 with the body.
static func _render_cropped_faction(kind: StringName, crop: Rect2i) -> ImageTexture:
	var width := crop.size.x * SliceRig.FRAMES
	var joined := Image.create_empty(
		width * 2, crop.size.y * atlas_row_count(kind), false, Image.FORMAT_RGBA8
	)
	var prefix := _faction_path(kind)
	_blit_cells(joined, prefix, crop, 0, row_count(kind))
	_blit_cells(joined, prefix + "_attack2", crop, attack2_row(kind), 1)
	var rows := view_rows(kind)
	for view in VIEW_SUFFIXES.size():
		var path := _view_path(kind, view)
		_blit_cells(joined, path, crop, rows[view], VIEW_ROWS_HIT)
		_blit_cells(joined, path + "_attack2", crop, rows[view] + VIEW_ROWS_HIT, 1)
	return ImageTexture.create_from_image(joined)


static func _blit_cells(
	joined: Image, prefix: String, crop: Rect2i, first_row: int, count: int
) -> void:
	var width := crop.size.x * SliceRig.FRAMES
	for half in 2:
		var suffix := "_atlas.png" if half == 0 else "_mask.png"
		var pixels := _view_image(prefix + suffix)
		assert(pixels != null)
		for row in count:
			for col in SliceRig.FRAMES:
				var source := Vector2i(col * int(CELL.x), row * int(CELL.y)) + crop.position
				var dest := Vector2i(
					half * width + col * crop.size.x, (first_row + row) * crop.size.y
				)
				joined.blit_rect(pixels, Rect2i(source, crop.size), dest)
