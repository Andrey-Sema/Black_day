class_name StrategicRetinuePlan
extends RefCounted
## Explicit experimental deployment choice. The army is not this projection:
## unattached and reserve squads remain in the full strategic roster.

const SOURCES: Array[String] = ["carried", "site"]


static func limits(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var row: Dictionary = raw
	var deployed := DataConvert.to_int(row.get("deployed"), -1)
	var reserve := DataConvert.to_int(row.get("reserve"), -1)
	if deployed < 1 or deployed > 5 or reserve < 0 or reserve > 3:
		return {}
	if row.get("deployed") != deployed or row.get("reserve") != reserve:
		return {}
	return {"deployed": deployed, "reserve": reserve}


static func create(
	request: StoryOperationRequest,
	roster: StrategicArmyRoster,
	deployed: PackedInt32Array,
	reserve: PackedInt32Array,
	gold: int,
	powder: int,
	source: String,
	rules: Dictionary,
) -> Dictionary:
	if request == null or roster == null:
		return {}
	return read(
		{
			"request": request.write(),
			"roster": roster.digest_at(request.day),
			"deployed": Array(deployed),
			"reserve": Array(reserve),
			"gold": gold,
			"powder": powder,
			"source": source
		},
		request,
		roster,
		rules
	)


static func read(
	raw: Variant, expected: StoryOperationRequest, roster: StrategicArmyRoster, rules: Dictionary
) -> Dictionary:
	if not raw is Dictionary or expected == null or roster == null or limits(rules).is_empty():
		return {}
	var row: Dictionary = raw
	var request := StoryOperationRequest.read(row.get("request"))
	var ready := roster.advance_to(expected.day)
	if (
		row.size() != 7
		or request == null
		or not request.same_as(expected)
		or ready == null
		or row.get("roster") != roster.digest_at(expected.day)
		or row.get("source") not in SOURCES
	):
		return {}
	var gold := StrategicTreasuryWire.amount(row.get("gold"), true)
	var powder := StrategicTreasuryWire.amount(row.get("powder"), true)
	var deployed: Variant = _ids(row.get("deployed"), DataConvert.to_int(rules["deployed"]))
	var reserve: Variant = _ids(row.get("reserve"), DataConvert.to_int(rules["reserve"]))
	if (
		gold < 0
		or powder < 0
		or deployed == null
		or reserve == null
		or (deployed as Array).is_empty()
	):
		return {}
	var by_id := {}
	for squad: Dictionary in ready.squads():
		by_id[squad["id"]] = squad
	for id: int in deployed as Array:
		var squad: Dictionary = by_id.get(id, {})
		if squad.is_empty() or DataConvert.to_int(squad["fit"]) <= 0 or id in (reserve as Array):
			return {}
	for id: int in reserve as Array:
		if not by_id.has(id):
			return {}
	return {
		"request": request.write(),
		"roster": row["roster"],
		"deployed": deployed,
		"reserve": reserve,
		"gold": gold,
		"powder": powder,
		"source": row["source"]
	}


static func _ids(raw: Variant, count: int) -> Variant:
	if not raw is Array or (raw as Array).size() > count:
		return null
	var ids: Array[int] = []
	for value: Variant in raw as Array:
		var id := StrategicTreasuryWire.number(value)
		if id < 1 or id > StrategicArmyRoster.MAX_ID or id in ids:
			return null
		ids.append(id)
	ids.sort()
	return ids


static func digest(plan: Dictionary) -> String:
	return JSON.stringify(plan).sha256_text()


static func view(plan: Dictionary) -> Dictionary:
	if plan.is_empty():
		return {}
	var out := plan.duplicate(true)
	out.erase("request")
	out.erase("roster")
	return out
