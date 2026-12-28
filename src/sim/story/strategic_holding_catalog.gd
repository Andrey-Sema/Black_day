class_name StrategicHoldingCatalog
extends RefCounted
## Immutable authoring data for legal title, local control and per-site income provenance.
## Gold accounts belong to actors; physical stock accounts name sites, not their owners.

const VERSION := 1
const MAX_ACTORS := 128
const MAX_SITES := 128
const MAX_POLICIES := 512
const MAX_YIELDS := 8
const MAX_WIRE_BYTES := 64 * 1024
const MAX_AMOUNT := 2000000000

var _map_identity: String
var _identity: String
var _actor_accounts: Dictionary[String, String] = {}
var _used_accounts: Dictionary[String, bool] = {}
var _sites: Dictionary[String, Dictionary] = {}
var _nodes: Dictionary[String, String] = {}
var _grants: Dictionary = {}
var _policies: Dictionary[String, Dictionary] = {}


static func read(map: StrategicRoadMap, raw: Variant) -> StrategicHoldingCatalog:
	if map == null or not raw is Dictionary:
		return null
	var data: Dictionary = raw
	if (
		data.size() != 4
		or number(data.get("version")) != VERSION
		or not data.get("actors") is Dictionary
		or not data.get("sites") is Array
		or not data.get("policies") is Array
	):
		return null
	var catalog := StrategicHoldingCatalog.new()
	if (
		not catalog._read_actors(data["actors"] as Dictionary)
		or not catalog._read_sites(map, data["sites"] as Array)
		or not catalog._read_policies(data["policies"] as Array)
	):
		return null
	catalog._map_identity = map.identity()
	var canonical := JSON.stringify(catalog.write())
	if canonical.to_utf8_buffer().size() > MAX_WIRE_BYTES:
		return null
	catalog._identity = (catalog._map_identity + ":" + canonical).sha256_text()
	return catalog


func write() -> Dictionary:
	var site_rows: Array[Dictionary] = []
	var ids := _sites.keys()
	ids.sort()
	for id: String in ids:
		site_rows.append(_sites[id].duplicate(true))
	var policies: Array[Dictionary] = []
	ids = _policies.keys()
	ids.sort()
	for id: String in ids:
		policies.append(_policies[id].duplicate(true))
	return {
		"version": VERSION,
		"actors": _actor_accounts.duplicate(),
		"sites": site_rows,
		"policies": policies,
	}


func identity() -> String:
	return _identity


func map_identity() -> String:
	return _map_identity


func site_at(node: String) -> String:
	return _nodes.get(node, "")


func site(id: String) -> Dictionary:
	var authored: Dictionary = _sites.get(id, {})
	return authored.duplicate(true)


func sites() -> PackedStringArray:
	var result := PackedStringArray(_sites.keys())
	result.sort()
	return result


func policy(id: String) -> Dictionary:
	var authored: Dictionary = _policies.get(id, {})
	return authored.duplicate(true)


func choice_policy_ids() -> PackedStringArray:
	var result := PackedStringArray()
	for id: String in _policies:
		var trigger: Dictionary = _policies[id]["trigger"]
		if trigger.has("occurrence"):
			result.append(id)
	result.sort()
	return result


func account_for(actor: String) -> String:
	return _actor_accounts.get(actor, "")


func income_rules() -> Dictionary:
	return _grants.duplicate(true)


func account_locations() -> Dictionary[String, String]:
	var locations: Dictionary[String, String] = {}
	for site_id: String in _sites:
		var row: Dictionary = _sites[site_id]
		locations[str(row["stock"])] = str(row["node"])
	return locations


func _read_actors(rows: Dictionary) -> bool:
	if rows.is_empty() or rows.size() > MAX_ACTORS:
		return false
	for id: Variant in rows:
		var account: Variant = rows[id]
		if not valid_id(id) or not valid_id(account) or _used_accounts.has(account):
			return false
		_actor_accounts[str(id)] = str(account)
		_used_accounts[str(account)] = true
	return true


func _read_sites(map: StrategicRoadMap, rows: Array) -> bool:
	if rows.is_empty() or rows.size() > MAX_SITES:
		return false
	for raw: Variant in rows:
		if not raw is Dictionary or not _read_site(map, raw as Dictionary):
			return false
	return true


func _read_site(map: StrategicRoadMap, row: Dictionary) -> bool:
	if not _site_shape(row, map):
		return false
	var grants := _read_grants(row["yields"] as Array)
	if grants.size() != (row["yields"] as Array).size():
		return false
	var id: String = row["id"]
	_nodes[str(row["node"])] = id
	_used_accounts[str(row["stock"])] = true
	_sites[id] = {
		"id": id,
		"node": row["node"],
		"title": row["title"],
		"controller": row["controller"],
		"stock": row["stock"],
		"yields": grants,
	}
	return true


func _site_shape(row: Dictionary, map: StrategicRoadMap) -> bool:
	return (
		row.size() == 6
		and valid_id(row.get("id"))
		and not _sites.has(row["id"])
		and valid_id(row.get("node"))
		and map.has_node(str(row["node"]))
		and not _nodes.has(row["node"])
		and _actor(row.get("title"))
		and _controller(row.get("controller"))
		and valid_id(row.get("stock"))
		and not _used_accounts.has(row["stock"])
		and row.get("yields") is Array
		and (row["yields"] as Array).size() <= MAX_YIELDS
	)


func _read_grants(rows: Array) -> Array[Dictionary]:
	var grants: Array[Dictionary] = []
	for raw: Variant in rows:
		if not raw is Dictionary:
			return []
		var row := raw as Dictionary
		if not _grant_shape(row):
			return []
		var amounts := _resource_amounts(
			row["amounts"] as Dictionary, str(row["beneficiary"]) == "stock"
		)
		if amounts.is_empty():
			return []
		_grants[str(row["source"])] = amounts
		(
			grants
			. append(
				{
					"source": row["source"],
					"beneficiary": row["beneficiary"],
					"access": row["access"],
					"amounts": amounts,
				}
			)
		)
	grants.sort_custom(_grant_before)
	return grants


static func _grant_before(a: Dictionary, b: Dictionary) -> bool:
	return str(a["source"]) < str(b["source"])


func _grant_shape(row: Dictionary) -> bool:
	return (
		row.size() == 4
		and valid_id(row.get("source"))
		and not _grants.has(row["source"])
		and row.get("beneficiary") is String
		and row["beneficiary"] in ["title", "controller", "stock"]
		and row.get("access") is String
		and row["access"] in ["aligned", "controlled"]
		and row.get("amounts") is Dictionary
	)


static func _resource_amounts(raw: Dictionary, physical: bool) -> Dictionary:
	if raw.is_empty() or raw.size() > MAX_YIELDS:
		return {}
	var normalized := {}
	for resource: Variant in raw:
		if not valid_id(resource) or (str(resource) == "gold") == physical:
			return {}
		var amount := number(raw[resource])
		if amount < 1 or amount > MAX_AMOUNT:
			return {}
		normalized[resource] = amount
	return normalized


func _read_policies(rows: Array) -> bool:
	if rows.size() > MAX_POLICIES:
		return false
	var transitions: Dictionary[String, bool] = {}
	for raw: Variant in rows:
		if not raw is Dictionary:
			return false
		var row := raw as Dictionary
		if not _policy_shape(row):
			return false
		# Two outcomes cannot be authored for the same source and starting authority.
		var id := str(row["id"])
		var key := _policy_key(row)
		if _policies.has(id) or transitions.has(key):
			return false
		transitions[key] = true
		_policies[id] = row.duplicate(true)
	return true


func _policy_shape(row: Dictionary) -> bool:
	return (
		row.size() == 7
		and valid_id(row.get("id"))
		and valid_id(row.get("site"))
		and _sites.has(row["site"])
		and _actor(row.get("from_title"))
		and _actor(row.get("to_title"))
		and _controller(row.get("from_controller"))
		and _controller(row.get("to_controller"))
		and (row["from_title"] != row["to_title"] or row["from_controller"] != row["to_controller"])
		and row.get("trigger") is Dictionary
		and _trigger_valid(
			row["trigger"] as Dictionary, str(row["from_title"]) == str(row["to_title"])
		)
	)


static func _policy_key(row: Dictionary) -> String:
	return JSON.stringify([row["site"], row["from_title"], row["from_controller"], row["trigger"]])


static func _trigger_valid(trigger: Dictionary, keeps_title: bool) -> bool:
	if trigger.size() == 2:
		return valid_id(trigger.get("occurrence")) and valid_id(trigger.get("option"))
	if (
		trigger.size() != 3
		or not keeps_title
		or not valid_id(trigger.get("mission"))
		or not trigger.get("mode") is String
		or not trigger.get("ending") is String
	):
		return false
	match trigger["mode"]:
		"defense":
			return trigger["ending"] in StoryOperationResult.ENDINGS
		"assault":
			return trigger["ending"] in ["won", "lost"]
	return false


func _actor(value: Variant) -> bool:
	return valid_id(value) and _actor_accounts.has(value)


func _controller(value: Variant) -> bool:
	return value is String and (str(value).is_empty() or _actor(value))


static func valid_id(value: Variant) -> bool:
	return value is String and StoryCatalog.valid_id(str(value))


static func number(value: Variant) -> int:
	return SquadCommand.read_int(value) if value is int or value is float else -1
