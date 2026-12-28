class_name StrategicHoldings
extends RefCounted
## Strategic territorial authority. Title/company accounts and physical stock are separate.
## A transition changes rights to the same place; it does not copy balances between places.
## The signed strategic snapshot, not this class, owns disk writes and tactical commit origin.

const VERSION := 1
const MAX_HISTORY := 512
const MAX_WIRE_BYTES := 64 * 1024

var _catalog: StrategicHoldingCatalog
var _authorities: Dictionary[String, Dictionary] = {}
var _history: Array[Dictionary] = []
var _used: Dictionary[String, bool] = {}


static func start(definitions: StrategicHoldingCatalog) -> StrategicHoldings:
	if definitions == null or definitions.identity().is_empty():
		return null
	var holdings := StrategicHoldings.new()
	holdings._catalog = definitions
	for id: String in definitions.sites():
		var site := definitions.site(id)
		holdings._authorities[id] = {"title": site["title"], "controller": site["controller"]}
	return holdings


static func read(definitions: StrategicHoldingCatalog, raw: Variant) -> StrategicHoldings:
	if definitions == null or not raw is Dictionary:
		return null
	var data: Dictionary = raw
	if (
		data.size() != 3
		or StrategicHoldingCatalog.number(data.get("version")) != VERSION
		or not data.get("catalog") is String
		or str(data["catalog"]) != definitions.identity()
		or not data.get("history") is Array
		or (data["history"] as Array).size() > MAX_HISTORY
	):
		return null
	var holdings := start(definitions)
	if holdings == null:
		return null
	for entry: Variant in data["history"] as Array:
		if not entry is Dictionary or not holdings._replay_entry(entry as Dictionary):
			return null
	return holdings


func write() -> Dictionary:
	return {"version": VERSION, "catalog": _catalog.identity(), "history": _history.duplicate(true)}


func catalog() -> StrategicHoldingCatalog:
	return _catalog


func site_at(node: String) -> String:
	return _catalog.site_at(node)


func title_of(site: String) -> String:
	var state: Dictionary = _authorities.get(site, {})
	return str(state.get("title", ""))


func controller_of(site: String) -> String:
	var state: Dictionary = _authorities.get(site, {})
	return str(state.get("controller", ""))


## Warehouse balance remains at this account through all political changes. Only the
## actual controller can provision from it; legal title alone confers no supply access.
func stock_account(site: String, actor: String) -> String:
	if actor.is_empty() or controller_of(site) != actor:
		return ""
	return str(_catalog.site(site).get("stock", ""))


## Daily transaction builder. Never posts gold or stock, and never has an independent clock.
## The unified ledger verifies each of these authored source quantities and the unique dawn.
func dawn_grants() -> Array[Dictionary]:
	var grants: Array[Dictionary] = []
	for site_id: String in _catalog.sites():
		var controller := controller_of(site_id)
		if controller.is_empty():
			continue
		var title := title_of(site_id)
		var site := _catalog.site(site_id)
		for row: Dictionary in site["yields"] as Array:
			if str(row["access"]) == "aligned" and title != controller:
				continue
			var account := str(site["stock"])
			match row["beneficiary"]:
				"title":
					account = _catalog.account_for(title)
				"controller":
					account = _catalog.account_for(controller)
			grants.append({"source": row["source"], "account": account, "amounts": row["amounts"]})
	return grants


func apply_choice(policy_id: String, state: StoryCampaignState, day: int) -> bool:
	var policy := _catalog.policy(policy_id)
	var trigger: Dictionary = policy.get("trigger", {})
	if state == null or not trigger.has("occurrence"):
		return false
	var occurrence := str(trigger["occurrence"])
	if state.choice_for(occurrence) != str(trigger["option"]):
		return false
	return _transition(policy, occurrence, day)


func apply_operation(
	policy_id: String,
	result: StoryOperationResult,
	run: String,
	slot: String,
	request: StoryOperationRequest,
	day: int
) -> bool:
	var policy := _catalog.policy(policy_id)
	var trigger: Dictionary = policy.get("trigger", {})
	if (
		request == null
		or result == null
		or not trigger.has("mission")
		or not result.matches(run, slot, request)
		or request.mission_id != str(trigger["mission"])
		or request.node_id != str(_catalog.site(str(policy["site"]))["node"])
		or result.ending != str(trigger["ending"])
		or day < request.day
	):
		return false
	var team := 1 if str(trigger["mode"]) == "assault" else 0
	return result.player_team() == team and _transition(policy, request.operation_id, day)


func latest_change_day() -> int:
	return 0 if _history.is_empty() else StrategicHoldingCatalog.number(_history[-1]["day"])


func preserves_history_of(before: StrategicHoldings) -> bool:
	if (
		before == null
		or _catalog.identity() != before._catalog.identity()
		or _history.size() < before._history.size()
	):
		return false
	for i: int in before._history.size():
		if _history[i] != before._history[i]:
			return false
	return true


func applied_policy(id: String) -> bool:
	for entry: Dictionary in _history:
		if str(entry["policy"]) == id:
			return true
	return false


func choices_match(state: StoryCampaignState) -> bool:
	if state == null:
		return false
	for entry: Dictionary in _history:
		var trigger: Dictionary = _catalog.policy(str(entry["policy"]))["trigger"]
		if (
			trigger.has("occurrence")
			and state.choice_for(str(entry["source"])) != str(trigger["option"])
		):
			return false
	return true


func _replay_entry(row: Dictionary) -> bool:
	if (
		row.size() != 3
		or not StrategicHoldingCatalog.valid_id(row.get("policy"))
		or not StrategicHoldingCatalog.valid_id(row.get("source"))
	):
		return false
	var policy := _catalog.policy(str(row["policy"]))
	return _transition(policy, str(row["source"]), StrategicHoldingCatalog.number(row.get("day")))


func _transition(policy: Dictionary, source: String, day: int) -> bool:
	if (
		policy.is_empty()
		or not StrategicHoldingCatalog.valid_id(source)
		or day < 1
		or day < latest_change_day()
		or day > StoryCampaignState.MAX_DAY
		or _history.size() >= MAX_HISTORY
	):
		return false
	var site := str(policy["site"])
	if (
		title_of(site) != str(policy["from_title"])
		or controller_of(site) != str(policy["from_controller"])
	):
		return false
	var trigger: Dictionary = policy["trigger"]
	var choice := trigger.has("occurrence")
	if choice and source != str(trigger["occurrence"]):
		return false
	var key := ("choice:" + site + ":" if choice else "operation:") + source
	if _used.has(key):
		return false
	_used[key] = true
	_authorities[site] = {"title": policy["to_title"], "controller": policy["to_controller"]}
	_history.append({"policy": policy["id"], "source": source, "day": day})
	return true
