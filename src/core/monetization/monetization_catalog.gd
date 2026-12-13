class_name MonetizationCatalog
extends RefCounted
## What can be bought and what a rewarded ad gives (data/monetization.json). Empty for now:
## while both lists are empty the game never connects to Google Play Billing or AdMob.
## The grant of a purchase or an ad is decided here, on the device's data, never by what the
## store or the ad network reports: a forged callback cannot ask for more.
## A product: {"id": "gems_small", "type": "consumable",
##   "grant": {"kind": "currency", "id": "gems", "amount": 100}}
## or {"id": "no_ads", "type": "non_consumable", "grant": {"kind": "item", "id": "no_ads"}}.
## A placement (rewarded ad): {"id": "daily_chest", "android_unit": "",
##   "grant": {"kind": "currency", "id": "gems", "amount": 5},
##   "cooldown_seconds": 300, "daily_limit": 5}.
## Subscriptions are not supported yet: they need expiry and server checks (MONETIZATION.md).

const PATH: String = "res://data/monetization.json"
const VERSION: int = 1
const TYPES: PackedStringArray = ["consumable", "non_consumable"]
const MAX_ID_LENGTH: int = 100
const MAX_COOLDOWN_SECONDS: int = 86400
const MAX_DAILY_LIMIT: int = 50
const BAD_ID: String = "id must be lowercase letters, digits, _ or ."

## id -> {"type": String, "grant": Dictionary}
var products: Dictionary[String, Dictionary] = {}
## id -> {"grant": Dictionary, "cooldown_seconds": int, "daily_limit": int, "android_unit": String}
var placements: Dictionary[String, Dictionary] = {}
var errors: PackedStringArray = []


static func load_file(path: String = PATH) -> MonetizationCatalog:
	if not FileAccess.file_exists(path):
		var missing := MonetizationCatalog.new()
		missing.errors.append("%s: file not found" % path)
		return missing
	return parse(FileAccess.get_file_as_string(path), path)


static func parse(text: String, source: String = "inline") -> MonetizationCatalog:
	var catalog := MonetizationCatalog.new()
	var root: Variant = DataConvert.parse_json(text)
	if not root is Dictionary:
		catalog.errors.append("%s: not a JSON object" % source)
		return catalog
	var data: Dictionary = root
	if DataConvert.to_int(data.get("version")) != VERSION:
		catalog.errors.append("%s: version must be %d" % [source, VERSION])
		return catalog
	catalog.read_lists(data, source)
	return catalog


## Google Play product ids: lowercase letters, digits, '_' and '.', starting with a letter or
## a digit. The same rule is used for grant and placement ids.
static func is_valid_id(id: String) -> bool:
	if id.is_empty() or id.length() > MAX_ID_LENGTH:
		return false
	for i in id.length():
		var c := id.unicode_at(i)
		var lower := c >= 97 and c <= 122
		var digit := c >= 48 and c <= 57
		if not (lower or digit or (i > 0 and (c == 95 or c == 46))):
			return false
	return true


## An AdMob ad unit id: ca-app-pub-<16 digits>/<10 digits>.
static func is_ad_unit(unit: String) -> bool:
	var parts := unit.trim_prefix("ca-app-pub-").split("/")
	if not unit.begins_with("ca-app-pub-") or parts.size() != 2:
		return false
	return (
		parts[0].length() == 16
		and parts[0].is_valid_int()
		and parts[1].length() == 10
		and parts[1].is_valid_int()
	)


func is_empty() -> bool:
	return products.is_empty() and placements.is_empty()


func product(id: String) -> Dictionary:
	return products[id] if products.has(id) else {}


func placement(id: String) -> Dictionary:
	return placements[id] if placements.has(id) else {}


func is_consumable(id: String) -> bool:
	return str(product(id).get("type", "")) == "consumable"


func product_ids() -> PackedStringArray:
	return PackedStringArray(products.keys())


## Reads both lists of [param data]; any error empties both (no half-loaded shop).
func read_lists(data: Dictionary, source: String) -> void:
	_read_products(data.get("products", []), source)
	_read_placements(data.get("placements", []), source)
	if not errors.is_empty():
		products.clear()
		placements.clear()


func _read_products(list: Variant, source: String) -> void:
	if not list is Array:
		errors.append("%s: products must be a list" % source)
		return
	for entry: Variant in list:
		var where := "%s: product %s" % [source, _id_of(entry)]
		var problem := _product_error(entry)
		if not problem.is_empty():
			errors.append("%s: %s" % [where, problem])
			continue
		var data: Dictionary = entry
		var id := str(data["id"])
		if products.has(id):
			errors.append("%s: duplicate id" % where)
			continue
		products[id] = {"type": str(data["type"]), "grant": _grant_of(data)}


func _read_placements(list: Variant, source: String) -> void:
	if not list is Array:
		errors.append("%s: placements must be a list" % source)
		return
	for entry: Variant in list:
		var where := "%s: placement %s" % [source, _id_of(entry)]
		var problem := _placement_error(entry)
		if not problem.is_empty():
			errors.append("%s: %s" % [where, problem])
			continue
		var data: Dictionary = entry
		var id := str(data["id"])
		if placements.has(id):
			errors.append("%s: duplicate id" % where)
			continue
		placements[id] = {
			"grant": _grant_of(data),
			"cooldown_seconds": DataConvert.to_int(data.get("cooldown_seconds", 0)),
			"daily_limit": DataConvert.to_int(data.get("daily_limit", 1)),
			"android_unit": str(data.get("android_unit", "")),
		}


static func _product_error(entry: Variant) -> String:
	if not entry is Dictionary:
		return "must be an object"
	var data: Dictionary = entry
	var product_type := str(data.get("type", ""))
	var kind := str(_grant_of(data).get("kind"))
	return _first(
		[
			[not is_valid_id(str(data.get("id", ""))), BAD_ID],
			[product_type == "subscription", "subscriptions are not supported yet"],
			[product_type not in TYPES, "type must be one of %s" % ", ".join(TYPES)],
			[true, RewardVault.grant_error(data.get("grant"))],
			[product_type == "consumable" and kind != "currency", "a consumable grants currency"],
			[product_type == "non_consumable" and kind != "item", "a non-consumable grants items"],
		]
	)


static func _placement_error(entry: Variant) -> String:
	if not entry is Dictionary:
		return "must be an object"
	var data: Dictionary = entry
	var cooldown := DataConvert.to_int(data.get("cooldown_seconds", 0), -1)
	var limit := DataConvert.to_int(data.get("daily_limit", 1), -1)
	var unit := str(data.get("android_unit", ""))
	return _first(
		[
			[not is_valid_id(str(data.get("id", ""))), BAD_ID],
			[true, RewardVault.grant_error(data.get("grant"))],
			[str(_grant_of(data).get("kind")) != "currency", "a rewarded ad grants currency"],
			[cooldown < 0 or cooldown > MAX_COOLDOWN_SECONDS, "cooldown_seconds out of range"],
			[limit < 1 or limit > MAX_DAILY_LIMIT, "daily_limit must be 1..%d" % MAX_DAILY_LIMIT],
			[not unit.is_empty() and not is_ad_unit(unit), "android_unit is not an ad unit id"],
		]
	)


## The message of the first check whose condition holds ("" messages are skipped).
static func _first(checks: Array) -> String:
	for check: Variant in checks:
		var pair: Array = check
		if DataConvert.to_bool(pair[0]) and not str(pair[1]).is_empty():
			return str(pair[1])
	return ""


static func _grant_of(data: Dictionary) -> Dictionary:
	var grant: Variant = data.get("grant")
	if not grant is Dictionary:
		return {}
	var source: Dictionary = grant
	var kind := str(source.get("kind", ""))
	var result := {"kind": kind, "id": str(source.get("id", ""))}
	if kind == "currency":
		result["amount"] = DataConvert.to_int(source.get("amount"))
	return result


static func _id_of(entry: Variant) -> String:
	return str((entry as Dictionary).get("id", "?")) if entry is Dictionary else "?"
