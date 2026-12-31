class_name StoryStrategicEstate
extends RefCounted
## One strategic resource bundle. It never writes a separate file and is not a second
## simulation. Tactical gold/powder and deployed men are only projections of reserved assets.

const VERSION := 1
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


static func read(map: StrategicRoadMap, raw: Variant) -> StoryStrategicEstate:
	if map == null or not raw is Dictionary:
		return null
	var data: Dictionary = raw
	if data.size() != 8 or StoryStrategicFunding.integer(data.get("version")) != VERSION:
		return null
	var value := StoryStrategicEstate.new()
	value.catalog = StrategicHoldingCatalog.read(map, data.get("catalog"))
	value.holdings = StrategicHoldings.read(value.catalog, data.get("holdings"))
	value.treasury = StrategicTreasury.read(data.get("treasury"))
	value.permits = StoryStrategicFunding.read(map, data.get("permits"))
	value.recovery_days = StoryStrategicFunding.integer(data.get("recovery_days"))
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
	return {
		"version": VERSION,
		"catalog": catalog.write(),
		"holdings": holdings.write(),
		"treasury": treasury.write(),
		"rosters": armies,
		"permits": permits.write(),
		"recovery_days": recovery_days,
		"chain_stop": chain_stop.duplicate(true),
	}


func valid_for(snapshot: StoryStrategicSnapshot) -> bool:
	if (
		treasury.last_dawn() != snapshot.turn.day()
		or holdings.latest_change_day() > snapshot.turn.day()
		or not holdings.choices_match(snapshot.story)
		or not _chain_stop_matches(snapshot)
		or not _retreat_matches(snapshot)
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
		and captured.get("roster_digest") == rosters[request.army_id].digest_at(request.day)
	)


func _valid_reservation(snapshot: StoryStrategicSnapshot, request: StoryOperationRequest) -> bool:
	var row := treasury.reservation(request.operation_id)
	var permit := permits.permit(request)
	if row.is_empty() or permit.is_empty() or not rosters.has(request.army_id):
		return false
	var amounts: Dictionary = row["amounts"]
	var expected: Dictionary = permit["amounts"]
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
	var amounts: Dictionary = permit["amounts"]
	var actor := str(permit["funder"])
	var gold_account := catalog.account_for(actor)
	if gold_account.is_empty():
		return {}
	if DataConvert.to_int(amounts["gold"]) > 0:
		result["gold"] = gold_account
	if DataConvert.to_int(amounts["powder"]) > 0:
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
	return {
		"gold": DataConvert.to_int(amounts.get("gold", 0)),
		"powder": DataConvert.to_int(amounts.get("powder", 0)),
		"roster": rosters[request.army_id],
	}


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
		or not can_deploy(request.army_id, request.day)
	):
		return false
	var accounts := _accounts(request, permit)
	var amounts: Dictionary = permit["amounts"]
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
	var returning := rosters[id].after_operation(result, day, recovery_days, retreat)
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
