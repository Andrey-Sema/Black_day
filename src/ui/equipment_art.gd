class_name EquipmentArt
extends RefCounted
## How a piece of the officers' equipment looks and reads: its picture (one of the painted
## forms by its slot and name, tools/art/build_equipment_icons.py), its tier's colour and its
## bonuses in words, the army's first.

const SHEET := preload("res://assets/art/ui/equipment/equipment.png")
const CELL := Vector2(96.0, 96.0)
## The rows of the sheet, in the order the tool paints them.
const FORMS: Array[String] = [
	"sword",
	"sabre",
	"rapier",
	"spear",
	"mace",
	"axe",
	"jack",
	"mail",
	"plate",
	"ring",
	"pendant",
	"greaves",
	"boots",
	"cloak"
]
## A weapon and a coat by the words of their ids; the first match wins.
const WORDS: Array[Array] = [
	["poleaxe", "axe"],
	["axe", "axe"],
	["spear", "spear"],
	["pike", "spear"],
	["glaive", "spear"],
	["mace", "mace"],
	["hammer", "mace"],
	["rapier", "rapier"],
	["sabre", "sabre"],
	["falchion", "sabre"],
	["cutlass", "sabre"],
	["hauberk", "mail"],
	["mail", "mail"],
	["long_watch", "mail"],
	["plate", "plate"],
	["march_fitted", "plate"],
	["mantle", "plate"],
	["brigandine", "plate"],
]
const TIER_TINT: Array[Color] = [Color("c9c2b4"), Color("7fb6e0"), Color("f0b64c")]
const LABELS: Dictionary[StringName, String] = {
	&"army_foot_attack_percent": "Infantry attack +%d%%",
	&"army_foot_armor": "Infantry armor +%d",
	&"army_foot_move_percent": "Infantry speed +%d%%",
	&"army_foot_health_percent": "Infantry health +%d%%",
	&"army_ranged_attack_percent": "Ranged attack +%d%%",
	&"army_ranged_armor": "Ranged armor +%d",
	&"army_ranged_move_percent": "Ranged speed +%d%%",
	&"army_ranged_health_percent": "Ranged health +%d%%",
	&"army_mounted_attack_percent": "Cavalry attack +%d%%",
	&"army_mounted_armor": "Cavalry armor +%d",
	&"army_mounted_move_percent": "Cavalry speed +%d%%",
	&"army_mounted_health_percent": "Cavalry health +%d%%",
	&"officer_hp_percent": "Captain health +%d%%",
	&"officer_attack_percent": "Captain attack +%d%%",
	&"officer_armor": "Captain armor +%d",
	&"officer_move_percent": "Captain movement +%d%%",
	&"company_morale": "Squad morale +%d",
	&"company_cohesion": "Squad cohesion +%d pp",
	&"company_damage_percent": "Squad damage +%d%%",
	&"company_guard_percent": "Squad protection +%d%%",
}

static var _cache: Dictionary[String, AtlasTexture] = {}


static func form_of(entry: PlayerCaptainEquipmentCatalog.Entry) -> String:
	if entry.slot not in [&"weapon", &"chest"]:
		return String(entry.slot)
	for pair: Array in WORDS:
		if String(entry.id).contains(str(pair[0])):
			return str(pair[1])
	return "sword" if entry.slot == &"weapon" else "jack"


static func icon(entry: PlayerCaptainEquipmentCatalog.Entry) -> Texture2D:
	return form(form_of(entry), entry.tier)


## The picture of an empty place of [param slot]: its plainest form.
static func slot_icon(slot: StringName) -> Texture2D:
	var plain: Dictionary[StringName, String] = {&"weapon": "sword", &"chest": "jack"}
	var name: String = plain.get(slot, String(slot))
	return form(name, 1)


static func form(name: String, tier: int) -> Texture2D:
	var key := "%s/%d" % [name, tier]
	if not _cache.has(key):
		var region := AtlasTexture.new()
		region.atlas = SHEET
		region.region = Rect2(
			Vector2(clampi(tier, 1, 3) - 1, maxi(0, FORMS.find(name))) * CELL, CELL
		)
		_cache[key] = region
	return _cache[key]


static func tint(tier: int) -> Color:
	return TIER_TINT[clampi(tier, 1, 3) - 1]


static func lines(values: Dictionary[StringName, int]) -> PackedStringArray:
	var out := PackedStringArray()
	for bonus: StringName in LABELS:
		if values.get(bonus, 0) > 0:
			out.append(String(TranslationServer.translate(LABELS[bonus])) % values[bonus])
	return out


static func for_army(bonus: StringName) -> bool:
	return String(bonus).begins_with(ArmyGear.PREFIX)


## Puts the bonuses of a piece on [param host], a line each: the army's in gold.
static func describe(host: Container, values: Dictionary[StringName, int]) -> void:
	for bonus: StringName in LABELS:
		if values.get(bonus, 0) > 0:
			var text := String(TranslationServer.translate(LABELS[bonus])) % values[bonus]
			CampWindow.words(host, text, UiTheme.GOLD if for_army(bonus) else UiTheme.MUTED, 14)
