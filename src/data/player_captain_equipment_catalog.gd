class_name PlayerCaptainEquipmentCatalog
extends RefCounted
## Fixed catalog; a physical item instance only refers to one immutable definition.

const PATH := "res://data/captain_equipment.json"
const SLOTS: Array[StringName] = [
	&"chest", &"weapon", &"ring", &"pendant", &"greaves", &"boots", &"cloak"
]
const FORGE: Array[StringName] = [&"chest", &"weapon", &"greaves", &"boots"]
const KEYS: Dictionary[StringName, Vector3i] = {
	&"officer_hp_percent": Vector3i(4, 5, 7),
	&"officer_attack_percent": Vector3i(2, 4, 6),
	&"officer_armor": Vector3i(2, 2, 3),
	&"officer_move_percent": Vector3i(1, 2, 3),
	&"company_morale": Vector3i(2, 3, 3),
	&"company_cohesion": Vector3i(2, 3, 3),
	&"company_damage_percent": Vector3i(3, 4, 4),
	&"company_guard_percent": Vector3i(2, 3, 3),
	&"army_foot_attack_percent": Vector3i(4, 5, 7),
	&"army_foot_armor": Vector3i(1, 1, 1),
	&"army_foot_move_percent": Vector3i(3, 4, 5),
	&"army_foot_health_percent": Vector3i(4, 6, 8),
	&"army_ranged_attack_percent": Vector3i(4, 5, 7),
	&"army_ranged_armor": Vector3i(1, 1, 1),
	&"army_ranged_move_percent": Vector3i(3, 4, 5),
	&"army_ranged_health_percent": Vector3i(4, 6, 8),
	&"army_mounted_attack_percent": Vector3i(4, 5, 7),
	&"army_mounted_armor": Vector3i(1, 1, 1),
	&"army_mounted_move_percent": Vector3i(3, 4, 5),
	&"army_mounted_health_percent": Vector3i(4, 6, 8),
}
const PRICES: Array[Vector2i] = [Vector2i(500, 1200), Vector2i(1300, 2500), Vector2i(2700, 4350)]


class Entry:
	extends RefCounted
	var id: StringName
	var title: String
	var slot: StringName
	var tier: int
	var price: int
	var role: StringName
	var bonuses: Dictionary[StringName, int] = {}


var entries: Array[Entry] = []
var by_id: Dictionary[StringName, Entry] = {}
var errors: PackedStringArray = []


static func load_default() -> PlayerCaptainEquipmentCatalog:
	return parse(FileAccess.get_file_as_string(PATH))


static func parse(source: String) -> PlayerCaptainEquipmentCatalog:
	var catalog := PlayerCaptainEquipmentCatalog.new()
	var raw: Variant = JSON.parse_string(source)
	var data: Dictionary = raw if raw is Dictionary else {}
	if PlayerCaptain.whole(data.get("version")) != 1:
		catalog.errors.append("captain_equipment.json: expected catalog version 1")
		return catalog
	var rows: Array = data["items"] if data.get("items") is Array else []
	if data.size() != 2 or rows.size() != 155:
		catalog.errors.append("captain_equipment.json: expected 155 item rows")
		return catalog
	var market := PackedInt32Array([0, 0, 0])
	var forge := PackedInt32Array([0, 0, 0])
	for index in rows.size():
		var entry := _entry(rows[index])
		if entry == null or catalog.by_id.has(entry.id):
			catalog.errors.append("captain_equipment.json: invalid item %d" % index)
			continue
		catalog.entries.append(entry)
		catalog.by_id[entry.id] = entry
		market[entry.tier - 1] += 1
		if entry.slot in FORGE:
			forge[entry.tier - 1] += 1
	if market != PackedInt32Array([79, 52, 24]) or forge != PackedInt32Array([44, 28, 13]):
		catalog.errors.append("captain_equipment.json: incorrect market or forge tier counts")
	return catalog


static func _entry(raw: Variant) -> Entry:
	var row: Dictionary = raw if raw is Dictionary else {}
	if row.size() != 7:
		return null
	var id: String = row["id"] if row.get("id") is String else ""
	var title: String = row["name"] if row.get("name") is String else ""
	var entry := Entry.new()
	entry.tier = PlayerCaptain.whole(row.get("tier"))
	if not id.is_valid_identifier() or title.is_empty():
		return null
	if entry.tier < 1 or entry.tier > PRICES.size():
		return null
	entry.id = StringName(id)
	entry.title = title
	entry.slot = StringName(str(row.get("slot", "")))
	entry.price = PlayerCaptain.whole(row.get("price"))
	entry.role = StringName(str(row.get("role", "")))
	var range_price := PRICES[entry.tier - 1]
	var effects: Dictionary = row["bonuses"] if row.get("bonuses") is Dictionary else {}
	if (
		entry.slot not in SLOTS
		or entry.role not in PlayerCaptainCatalog.ROLES
		or entry.price < range_price.x
		or entry.price > range_price.y
		or effects.is_empty()
		or effects.size() > (3 if entry.tier == 3 else 2)
	):
		return null
	for raw_key: Variant in effects:
		var key := StringName(str(raw_key))
		var amount := PlayerCaptain.whole(effects[raw_key])
		if not KEYS.has(key) or amount <= 0 or amount > KEYS[key][entry.tier - 1]:
			return null
		entry.bonuses[key] = amount
	return entry


func forge_pool(tier: int, wanted: StringName = &"") -> Array[Entry]:
	var result: Array[Entry] = []
	for entry in entries:
		if entry.tier == tier and entry.slot in FORGE and (wanted == &"" or wanted == entry.slot):
			result.append(entry)
	return result
