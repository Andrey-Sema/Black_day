# gdlint: disable=max-file-lines,max-returns
class_name StoryStrategicEstate
extends RefCounted
## One strategic resource bundle. It never writes a separate file and is not a second
## simulation. Tactical gold/powder and deployed men are only projections of reserved assets.

const VERSION := 1
const RETINUE_VERSION := 2
const MAX_ROSTERS := 32
const MAX_ROSTER_BYTES := 256 * 1024
const MAX_RECOVERY_DAYS := 30
const MAX_DAYS_PER_COMMIT := 7

var catalog: StrategicHoldingCatalog
var holdings: StrategicHoldings
var treasury: StrategicTreasury
var rosters: Dictionary[String, StrategicArmyRoster] = {}
var permits: StoryStrategicFunding
var recovery_days: int
var chain_stop: Dictionary = {}
var retinue_rules: Dictionary = {}
var retinue_plan: Dictionary = {}
var base_rules: StrategicBaseRules
var base_state: StrategicBaseState


static func read(map: StrategicRoadMap, raw: Variant) -> StoryStrategicEstate:
	if map == null or not raw is Dictionary:
		return null
	var data: Dictionary = raw
	var version := StoryStrategicFunding.integer(data.get("version"))
	var retinue := version == RETINUE_VERSION
	if data.size() != 8 + 4 * int(retinue) or version not in [VERSION, RETINUE_VERSION]:
		return null
	var value := StoryStrategicEstate.new()
	value.catalog = StrategicHoldingCatalog.read(map, data.get("catalog"))
	value.holdings = StrategicHoldings.read(value.catalog, data.get("holdings"))
	value.treasury = StrategicTreasury.read(data.get("treasury"))
	value.permits = StoryStrategicFunding.read(map, data.get("permits"))
	value.recovery_days = StoryStrategicFunding.integer(data.get("recovery_days"))
	if retinue:
		value.retinue_rules = _retinue_policy(data.get("retinue_rules"))
		value.base_rules = StrategicBaseRules.read(data.get("base_rules"))
		value.base_state = StrategicBaseState.read(data.get("base_state"))
		if value.base_rules == null or not value.base_rules.valid_state(value.base_state):
			return null
		if value.retinue_rules.is_empty() or not data.get("retinue_plan") is Dictionary:
			return null
		value.retinue_plan = (data["retinue_plan"] as Dictionary).duplicate(true)
	if (
		value.catalog == null
		or value.holdings == null
		or value.treasury == null
		or value.permits == null
		or value.recovery_days < 1
		or value.recovery_days > MAX_RECOVERY_DAYS
		or value.treasury.income_rules() != value.catalog.income_rules()
		or not value._read_chain_stop(data.get("chain_stop"))
		or not value._accounts_present()
		or not value._read_rosters(data.get("rosters"))
	):
		return null
	return value


func _read_chain_stop(raw: Variant) -> bool:
	if not raw is Dictionary:
		return false
	var row: Dictionary = raw
	if row.is_empty():
		return true
	if (
		row.size() != 4
		or row.get("reason") != "army_exhausted"
		or not StoryStrategicFunding.valid_id(row.get("source"))
		or not StoryStrategicFunding.valid_id(row.get("mission"))
	):
		return false
	var day := StoryStrategicFunding.integer(row.get("day"))
	if day < 1 or day > StoryCampaignState.MAX_DAY:
		return false
	chain_stop = {
		"reason": "army_exhausted", "source": row["source"], "mission": row["mission"], "day": day
	}
	return true


func _chain_stop_matches(snapshot: StoryStrategicSnapshot) -> bool:
	if chain_stop.is_empty():
		return true
	var last := snapshot.last_request()
	return (
		last != null
		and snapshot.receipt != null
		and snapshot.receipt.succeeded()
		and snapshot.receipt.ending in ["held", "won"]
		and chain_stop["source"] == last.operation_id
		and DataConvert.to_int(chain_stop["day"]) >= last.day
		and DataConvert.to_int(chain_stop["day"]) <= snapshot.turn.day()
	)


func _accounts_present() -> bool:
	var actors: Dictionary = catalog.write()["actors"]
	for id: String in actors.values() + catalog.account_locations().keys():
		if not treasury.has_account(id):
			return false
	return true


func _read_rosters(raw: Variant) -> bool:
	if not raw is Dictionary:
		return false
	var data: Dictionary = raw
	if data.size() > MAX_ROSTERS:
		return false
	var normalized := {}
	for id: Variant in data:
		if not StoryStrategicFunding.valid_id(id):
			return false
		var roster := StrategicArmyRoster.read(data[id])
		if roster == null or roster.army_id() != str(id):
			return false
		rosters[str(id)] = roster
		normalized[id] = roster.write()
	# Check the typed canonical representation, not the JSON parser's real-number
	# spelling. Otherwise a valid near-limit integer roster could not reopen.
	return JSON.stringify(normalized).to_utf8_buffer().size() <= MAX_ROSTER_BYTES


func write() -> Dictionary:
	if catalog == null or holdings == null or treasury == null or permits == null:
		return {}
	var armies := {}
	for id: String in rosters:
		if rosters[id] == null:
			return {}
		armies[id] = rosters[id].write()
	var raw := {
		"version": RETINUE_VERSION if retinue_enabled() else VERSION,
		"catalog": catalog.write(),
		"holdings": holdings.write(),
		"treasury": treasury.write(),
		"rosters": armies,
		"permits": permits.write(),
		"recovery_days": recovery_days,
		"chain_stop": chain_stop.duplicate(true),
	}
	if retinue_enabled():
		raw["retinue_rules"] = retinue_rules.duplicate(true)
		raw["retinue_plan"] = retinue_plan.duplicate(true)
		raw["base_rules"] = base_rules.write()
		raw["base_state"] = base_state.write()
	return raw


func valid_for(snapshot: StoryStrategicSnapshot) -> bool:
	if (
		treasury.last_dawn() != snapshot.turn.day()
		or holdings.latest_change_day() > snapshot.turn.day()
		or not holdings.choices_match(snapshot.story)
		or not _chain_stop_matches(snapshot)
		or not _retreat_matches(snapshot)
		or not _plan_matches(snapshot)
		or not _base_matches(snapshot)
	):
		return false
	var request := snapshot.pending_request()
	for id: String in rosters:
		var frozen := request != null and request.army_id == id and treasury.active_count() > 0
		var expected_day := request.day if frozen else snapshot.turn.day()
		if snapshot.turn.position(id).is_empty() or rosters[id].day() != expected_day:
			return false
	if request == null or treasury.active_count() == 0:
		return treasury.active_count() == 0 and snapshot.active_request == null
	if treasury.active_count() != 1 or not _valid_reservation(snapshot, request):
		return false
	if snapshot.active_request == null:
		return true
	var captured := StoryOperationBattle.funding_binding(
		snapshot.run_id, snapshot.slot_id, request, snapshot.active_generation
	)
	var funding := funded_input(request)
	return (
		not captured.is_empty()
		and (
			DataConvert.to_int(captured.get("gold", -1))
			== DataConvert.to_int(funding.get("gold", -2))
		)
		and (
			DataConvert.to_int(captured.get("powder", -1))
			== DataConvert.to_int(funding.get("powder", -2))
		)
		and (
			captured.get("roster_digest")
			== (funding["roster"] as StrategicArmyRoster).digest_at(request.day)
		)
		and captured.get("plan_digest", "") == funding.get("plan_digest", "")
	)


func _valid_reservation(snapshot: StoryStrategicSnapshot, request: StoryOperationRequest) -> bool:
	var row := treasury.reservation(request.operation_id)
	var permit := permits.permit(request)
	if row.is_empty() or permit.is_empty() or not rosters.has(request.army_id):
		return false
	var amounts: Dictionary = row["amounts"]
	var expected: Dictionary = _contribution(permit)
	return (
		row.get("run") == snapshot.run_id
		and row.get("slot") == snapshot.slot_id
		and request.same_as(StoryOperationRequest.read(row.get("request")))
		and DataConvert.to_int(amounts.get("gold", 0)) == DataConvert.to_int(expected["gold"])
		and DataConvert.to_int(amounts.get("powder", 0)) == DataConvert.to_int(expected["powder"])
		and row["accounts"] == _accounts(request, permit)
	)


func _accounts(request: StoryOperationRequest, permit: Dictionary) -> Dictionary:
	var result := {}
	var amounts: Dictionary = _contribution(permit)
	var actor := str(permit["funder"])
	var gold_account := catalog.account_for(actor)
	if gold_account.is_empty():
		return {}
	if DataConvert.to_int(amounts["gold"]) > 0:
		result["gold"] = gold_account
	if DataConvert.to_int(amounts["powder"]) > 0:
		if retinue_enabled() and retinue_plan.get("source") == "carried":
			result["powder"] = gold_account
			return result
		var site := str(permit["site"])
		if holdings.site_at(request.node_id) != site:
			return {}
		var stock := holdings.stock_account(site, actor)
		if stock.is_empty():
			return {}
		result["powder"] = stock
	return result


func funded_input(request: StoryOperationRequest) -> Dictionary:
	if request == null or not rosters.has(request.army_id):
		return {}
	var row := treasury.reservation(request.operation_id)
	if row.is_empty():
		return {}
	var amounts: Dictionary = row["amounts"]
	var roster := rosters[request.army_id]
	var input := {
		"gold": DataConvert.to_int(amounts.get("gold", 0)),
		"powder": DataConvert.to_int(amounts.get("powder", 0)),
		"roster": roster,
	}
	if retinue_enabled():
		if retinue_plan.is_empty():
			return {}
		input["roster"] = roster.subset(retinue_plan["deployed"] as Array, request.day)
		input["plan_digest"] = StrategicRetinuePlan.digest(retinue_plan)
		if input["roster"] == null:
			return {}
	return input


func can_deploy(id: String, day: int) -> bool:
	var roster: StrategicArmyRoster = rosters.get(id)
	var ready := roster.advance_to(day) if roster != null else null
	if ready == null:
		return false
	for squad: Dictionary in ready.squads():
		if DataConvert.to_int(squad["fit"]) > 0:
			return true
	return false


func reserve(request: StoryOperationRequest, run: String, slot: String) -> bool:
	var permit := permits.permit(request)
	if (
		permit.is_empty()
		or treasury.active_count() != 0
		or (retinue_enabled() and not _valid_plan(request))
		or not can_deploy(request.army_id, request.day)
	):
		return false
	var accounts := _accounts(request, permit)
	var amounts: Dictionary = _contribution(permit)
	if (
		(DataConvert.to_int(amounts["gold"]) > 0 and not accounts.has("gold"))
		or (DataConvert.to_int(amounts["powder"]) > 0 and not accounts.has("powder"))
		or catalog.account_for(str(permit["funder"])).is_empty()
	):
		return false
	return treasury.reserve_from(request, accounts, amounts, run, slot)


func advance_calendar(day: int, locked_army: String = "") -> bool:
	var first := treasury.last_dawn()
	if day < first or day - first > MAX_DAYS_PER_COMMIT:
		return false
	for dawn: int in range(first + 1, day + 1):
		if not treasury.post_dawn(dawn, holdings.dawn_grants()):
			return false
	if day > first:
		for id: String in rosters:
			if id == locked_army:
				continue
			var recovered := rosters[id].advance_to(day)
			if recovered == null:
				return false
			rosters[id] = recovered
	if retinue_enabled() and not base_state.active().is_empty():
		var army := str(retinue_rules["army"])
		var advanced := base_rules.advance(base_state, rosters[army], day)
		if advanced.is_empty():
			return false
		base_state = advanced["base"]
		rosters[army] = advanced["roster"]
	return true


func apply_choices(previous: StoryCampaignState, story: StoryCampaignState, day: int) -> bool:
	var occurrence := ""
	var sites := {}
	var matches := {}
	for policy_id: String in catalog.choice_policy_ids():
		var policy := catalog.policy(policy_id)
		var trigger: Dictionary = policy["trigger"]
		var event: String = trigger["occurrence"]
		if (
			not previous.choice_for(event).is_empty()
			or story.choice_for(event) != trigger["option"]
		):
			continue
		# One authored territorial choice per transaction, no invented order between choices.
		if not occurrence.is_empty() and occurrence != event:
			return false
		occurrence = event
		var site: String = policy["site"]
		sites[site] = true
		if _title_matches(policy, site):
			if matches.has(site):
				return false
			matches[site] = policy_id
	if sites.size() != matches.size():
		return false
	var ordered := matches.keys()
	ordered.sort()
	for site: String in ordered:
		if not holdings.apply_choice(str(matches[site]), story, day):
			return false
	return true


func _title_matches(policy: Dictionary, site: String) -> bool:
	return (
		holdings.title_of(site) == policy["from_title"]
		and holdings.controller_of(site) == policy["from_controller"]
	)


func accept(result: StoryOperationResult, day: int, retreat := false) -> bool:
	if result == null or result.succeeded() == retreat or not rosters.has(result.request.army_id):
		return false
	var permit := permits.permit(result.request)
	if permit.is_empty():
		return false
	var id := result.request.army_id
	var returning: StrategicArmyRoster
	if retinue_enabled():
		if (
			result.strategic == null
			or result.strategic.plan_digest() != StrategicRetinuePlan.digest(retinue_plan)
		):
			return false
		returning = rosters[id].after_retinue(result, retinue_plan, day, recovery_days, retreat)
	else:
		returning = rosters[id].after_operation(result, day, recovery_days, retreat)
	if returning == null or not treasury.settle(result, retreat):
		return false
	var policy: Dictionary = permit["control"]
	var change := str(policy.get(result.ending, ""))
	if (
		not change.is_empty()
		and not holdings.apply_operation(
			change, result, result.run_id, result.slot_id, result.request, day
		)
	):
		return false
	rosters[id] = returning
	retinue_plan = {}
	chain_stop = {}
	return true


func cancel(receipt: StoryOperationCancellation, day: int) -> bool:
	if receipt == null or not rosters.has(receipt.request.army_id):
		return false
	var id := receipt.request.army_id
	var roster := rosters[id].advance_to(day)
	if roster == null or not treasury.cancel(receipt):
		return false
	rosters[id] = roster
	retinue_plan = {}
	chain_stop = {}
	return true


func _retreat_matches(snapshot: StoryStrategicSnapshot) -> bool:
	var last := snapshot.last_request()
	return (
		snapshot.retreat_token.is_empty()
		if last == null
		else (
			(treasury.operation_status(last.operation_id) == "retreated")
			== (not snapshot.retreat_token.is_empty())
		)
	)


func retinue_enabled() -> bool:
	return not retinue_rules.is_empty()


func _contribution(permit: Dictionary) -> Dictionary:
	return (
		(
			{"gold": retinue_plan["gold"], "powder": retinue_plan["powder"]}
			if retinue_enabled() and not retinue_plan.is_empty()
			else permit["amounts"]
		)
		as Dictionary
	)


func _valid_plan(request: StoryOperationRequest) -> bool:
	if (
		request == null
		or not rosters.has(request.army_id)
		or request.army_id != retinue_rules["army"]
		or training_active()
	):
		return false
	var plan := StrategicRetinuePlan.read(
		retinue_plan, request, rosters[request.army_id], retinue_rules
	)
	var permit := permits.permit(request)
	if plan.is_empty() or permit.is_empty() or permit.get("funder") != retinue_rules["actor"]:
		return false
	retinue_plan = plan
	var caps: Dictionary = permit["amounts"]
	return (
		DataConvert.to_int(plan["gold"]) <= DataConvert.to_int(caps["gold"])
		and DataConvert.to_int(plan["powder"]) <= DataConvert.to_int(caps["powder"])
	)


func _plan_matches(snapshot: StoryStrategicSnapshot) -> bool:
	if not retinue_enabled():
		return retinue_plan.is_empty()
	if retinue_plan.is_empty():
		return snapshot.active_request == null
	if not _valid_plan(snapshot.pending_request()):
		return false
	return (
		snapshot.pending_defeat == null
		or (
			snapshot.pending_defeat.strategic != null
			and (
				snapshot.pending_defeat.strategic.plan_digest()
				== StrategicRetinuePlan.digest(retinue_plan)
			)
		)
	)


func configure_plan(request: StoryOperationRequest, plan: Dictionary) -> bool:
	if (
		not retinue_enabled()
		or treasury.active_count() != 0
		or request == null
		or not rosters.has(request.army_id)
	):
		return false
	var checked := StrategicRetinuePlan.read(plan, request, rosters[request.army_id], retinue_rules)
	if checked.is_empty():
		return false
	var old := retinue_plan
	retinue_plan = checked
	if not _valid_plan(request) or not _affordable_plan(request):
		retinue_plan = old
		return false
	return true


func _affordable_plan(request: StoryOperationRequest) -> bool:
	var permit := permits.permit(request)
	var accounts := _accounts(request, permit)
	var amounts := _contribution(permit)
	for resource: String in amounts:
		var amount := DataConvert.to_int(amounts[resource])
		if (
			amount > 0
			and (
				not accounts.has(resource)
				or treasury.balance(str(accounts[resource]), resource) < amount
			)
		):
			return false
	return true


static func _retinue_policy(raw: Variant) -> Dictionary:
	var policy := StrategicRetinuePlan.limits(raw)
	if not raw is Dictionary or policy.is_empty():
		return {}
	var row: Dictionary = raw
	if (
		row.size() != 5
		or not StrategicTreasuryWire.id(row.get("army"))
		or not StrategicTreasuryWire.id(row.get("actor"))
	):
		return {}
	if (
		not row.get("equipment_account") is String
		or (
			not str(row["equipment_account"]).is_empty()
			and not StrategicTreasuryWire.id(row["equipment_account"])
		)
	):
		return {}
	policy["army"] = row["army"]
	policy["actor"] = row["actor"]
	policy["equipment_account"] = row["equipment_account"]
	return policy


func base_account() -> String:
	return catalog.account_for(str(retinue_rules.get("actor", "")))


func equipment_account() -> String:
	return str(retinue_rules.get("equipment_account", ""))


func _equipment_source_valid() -> bool:
	var account := equipment_account()
	# No account means no equipment available, never substitute the carried purse.
	if account.is_empty():
		return true
	var actors: Dictionary = catalog.write()["actors"]
	if account in actors.values() or not treasury.has_account(account):
		return false
	var locations := catalog.account_locations()
	return not locations.has(account) or locations[account] == base_rules.node


func training_active() -> bool:
	return retinue_enabled() and base_state != null and not base_state.active().is_empty()


func _base_matches(snapshot: StoryStrategicSnapshot) -> bool:
	if not retinue_enabled():
		return treasury.base_spends().is_empty()
	if (
		base_rules == null
		or not base_rules.valid_state(base_state)
		or not treasury.has_account(base_account())
		or not _equipment_source_valid()
	):
		return false
	var army := str(retinue_rules["army"])
	if not rosters.has(army):
		return false
	var history := base_state.history()
	var active := base_state.active()
	if not active.is_empty():
		if (
			snapshot.pending_request() != null
			or active["army"] != army
			or snapshot.turn.day() >= DataConvert.to_int(active["due"])
			or snapshot.turn.position(army).get("node") != base_rules.node
		):
			return false
		if (
			not _stationary(snapshot, army)
			or base_rules.advance(base_state, rosters[army], snapshot.turn.day()).is_empty()
		):
			return false
		history.append(active)
	var paid := treasury.base_spends()
	if paid.size() != history.size():
		return false
	for row: Dictionary in history:
		if row["army"] != army or not paid.has(row["id"]):
			return false
		var expected := _base_payment(row)
		if paid[row["id"]] != expected:
			return false
	return true


func _base_payment(quote: Dictionary) -> Dictionary:
	var accounts := {"gold": base_account()}
	var amounts := {"gold": DataConvert.to_int(quote["gold"])}
	var equipment := DataConvert.to_int(quote["equipment"])
	if equipment > 0:
		accounts[base_rules.equipment_resource] = equipment_account()
		amounts[base_rules.equipment_resource] = equipment
	return {"accounts": accounts, "amounts": amounts}


func base_quote(snapshot: StoryStrategicSnapshot, squad_id: int, recruit: bool) -> Dictionary:
	if (
		not retinue_enabled()
		or snapshot.active_request != null
		or treasury.active_count() > 0
		or (not recruit and snapshot.pending_request() != null)
	):
		return {"ok": false, "problem": "base_unavailable"}
	var army := str(retinue_rules["army"])
	var node := str(snapshot.turn.position(army).get("node", ""))
	if not _stationary(snapshot, army):
		return {"ok": false, "problem": "base_unavailable"}
	if recruit and not can_replenish_at(army, node, snapshot.turn.day(), false):
		return {"ok": false, "problem": "base_unavailable"}
	var roster := rosters[army]
	var gold := treasury.balance(base_account())
	if recruit:
		return base_rules.quote_recruit(base_state, roster, node, snapshot.turn.day(), gold)
	var site := holdings.site_at(node)
	if not site.is_empty() and holdings.controller_of(site) != retinue_rules["actor"]:
		return {"ok": false, "problem": "base_unavailable"}
	return base_rules.quote_training(
		base_state,
		roster,
		squad_id,
		node,
		snapshot.turn.day(),
		gold,
		treasury.balance(equipment_account(), base_rules.equipment_resource)
	)


func base_action(snapshot: StoryStrategicSnapshot, squad_id: int, recruit: bool) -> bool:
	var quote := base_quote(snapshot, squad_id, recruit)
	if not DataConvert.to_bool(quote.get("ok")):
		return false
	var army := str(retinue_rules["army"])
	var node := str(quote["node"])
	var roster := rosters[army]
	var day := snapshot.turn.day()
	var gold := treasury.balance(base_account())
	var payment := _base_payment(quote)
	if recruit:
		var candidate := base_rules.recruit(base_state, roster, node, day, gold)
		if (
			candidate.is_empty()
			or not treasury.spend_base(
				str(quote["id"]),
				payment["accounts"] as Dictionary,
				payment["amounts"] as Dictionary
			)
		):
			return false
		base_state = candidate["base"]
		rosters[army] = candidate["roster"]
		retinue_plan = {}
	else:
		var training := base_rules.begin_training(
			base_state,
			roster,
			squad_id,
			node,
			day,
			gold,
			treasury.balance(equipment_account(), base_rules.equipment_resource)
		)
		if (
			training == null
			or not treasury.spend_base(
				str(quote["id"]),
				payment["accounts"] as Dictionary,
				payment["amounts"] as Dictionary
			)
		):
			return false
		base_state = training
	return true


func can_replenish_at(army: String, node: String, day: int, require_affordable := true) -> bool:
	if (
		not retinue_enabled()
		or army != retinue_rules["army"]
		or not node in base_rules.recruit_nodes
		or training_active()
	):
		return false
	if node != base_rules.node:
		var site := holdings.site_at(node)
		if site.is_empty() or holdings.controller_of(site) != retinue_rules["actor"]:
			return false
	var roster: StrategicArmyRoster = rosters.get(army)
	if roster == null:
		return false
	if not require_affordable:
		return true
	var ready := roster.advance_to(day)
	return (
		ready != null
		and DataConvert.to_bool(
			(
				base_rules
				. quote_recruit(base_state, ready, node, day, treasury.balance(base_account()))
				. get("ok")
			)
		)
	)


static func _stationary(snapshot: StoryStrategicSnapshot, army: String) -> bool:
	var armies: Dictionary = snapshot.turn.write()["armies"]
	var row: Dictionary = armies.get(army, {})
	return not row.is_empty() and (row.get("route", []) as Array).is_empty()
