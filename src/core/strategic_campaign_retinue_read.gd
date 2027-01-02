extends RefCounted
## Read-only presentation of the roster and supply rules.

const Road = preload("res://src/core/story_strategic_transactions_road.gd")


## Exactly the prefix that the authoritative march submits. No preview invents
## another route or moves a battle past its first unfought authored stop.
static func march_plan(way: Dictionary, mission_at: Callable) -> Dictionary:
	if way.is_empty():
		return {}
	var full: PackedStringArray = way["route"]
	var route := full
	var mission := ""
	for index in range(1, full.size()):
		mission = str(mission_at.call(full[index]))
		if not mission.is_empty():
			route = full.slice(0, index + 1)
			break
	return {"full_route": full, "route": route, "mission": mission, "stop": route[-1]}


## The existing order guard is read-only. Reuse it rather than a UI copy of
## admission rules. The final Tx.plan and signed commit remain authoritative.
static func march_quote(
	snapshot: StoryStrategicSnapshot, chapter: StrategicChapter, plan: Dictionary
) -> Dictionary:
	if plan.is_empty():
		return {}
	var result := plan.duplicate()
	var route: PackedStringArray = plan["route"]
	var mission := str(plan["mission"])
	var status := readiness(snapshot, chapter, str(plan["stop"]))
	result["readiness"] = status
	var road_ready := Road.can_plan(snapshot, chapter.army)
	var stationary := not snapshot.turn.is_marching(chapter.army)
	var clear := snapshot.pending_request() == null and snapshot.turn.pending_encounter().is_empty()
	var admitted := StoryStrategicOrders.allowed(
		snapshot.estate, chapter.army, route, mission, snapshot.turn.day()
	)
	result["ok"] = road_ready and stationary and clear and admitted
	var problem := ""
	if not DataConvert.to_bool(result["ok"]):
		if not road_ready:
			problem = "scouting"
		elif not stationary or not clear:
			problem = "calendar_blocked"
		elif DataConvert.to_int(status.get("training_day")) > 0:
			problem = "training"
		elif DataConvert.to_int(status.get("fit", -1)) == 0 and not mission.is_empty():
			var stop_recruit: Dictionary = status.get("stop_recruit", {})
			problem = "admission" if DataConvert.to_bool(stop_recruit.get("ok")) else "no_fit"
		else:
			problem = "admission"
	result["problem"] = problem
	return result


## Actual own roster, typed purse, controlled-site quotes, and the next known
## recovery date; not a guarantee that the same site or gold remains on arrival.
static func readiness(
	snapshot: StoryStrategicSnapshot, chapter: StrategicChapter, stop: String = ""
) -> Dictionary:
	if snapshot == null or not snapshot.estate.retinue_enabled():
		return {"enabled": false}
	var estate := snapshot.estate
	var day := snapshot.turn.day()
	var army := chapter.army
	var roster: StrategicArmyRoster = estate.rosters.get(army)
	var ready := roster.advance_to(day) if roster != null else null
	var counts := _readiness_counts(ready)
	var node := str(snapshot.turn.position(army).get("node", ""))
	var current_recruit := estate.base_quote(snapshot, 0, true)
	var gold := estate.treasury.balance(estate.base_account())
	return {
		"enabled": true,
		"node": node,
		"fit": counts[0],
		"wounded": counts[1],
		"recovery_day": counts[2],
		"training_day": DataConvert.to_int(estate.base_state.active().get("due", -1)),
		"gold": gold,
		"next_dawn_gold": _dawn_income(estate),
		"current_recruit": current_recruit,
		"stop": stop,
		"stop_recruit":
		current_recruit if stop == node else _stop_recruit(estate, army, stop, day, ready, gold)
	}


static func _readiness_counts(roster: StrategicArmyRoster) -> PackedInt32Array:
	var fit := 0
	var wounded := 0
	var recovery_day := -1
	if roster != null:
		for row: Dictionary in roster.squads():
			fit += DataConvert.to_int(row["fit"])
			for date: int in row["wounded"] as Array:
				wounded += 1
				recovery_day = date if recovery_day < 0 else mini(recovery_day, date)
	return PackedInt32Array([fit, wounded, recovery_day])


static func _dawn_income(estate: StoryStrategicEstate) -> int:
	var gold := 0
	for grant: Dictionary in estate.holdings.dawn_grants():
		if grant["account"] == estate.base_account():
			gold += DataConvert.to_int((grant["amounts"] as Dictionary).get("gold", 0))
	return gold


static func _stop_recruit(
	estate: StoryStrategicEstate,
	army: String,
	node: String,
	day: int,
	ready: StrategicArmyRoster,
	gold: int
) -> Dictionary:
	if node.is_empty() or not estate.can_replenish_at(army, node, day, false):
		return {"ok": false, "problem": "base_unavailable"}
	return estate.base_rules.quote_recruit(estate.base_state, ready, node, day, gold)


static func retinue_offer(
	snapshot: StoryStrategicSnapshot, chapter: StrategicChapter, gold_amount: int, powder: int
) -> Dictionary:
	if snapshot == null or not snapshot.estate.retinue_enabled():
		return {"enabled": false}
	var estate := snapshot.estate
	var request := snapshot.pending_request()
	var roster: StrategicArmyRoster = estate.rosters.get(chapter.army)
	var rows: Array[Dictionary] = []
	if roster != null:
		for row: Dictionary in roster.squads():
			row["name"] = str((row["options"] as Dictionary).get("name", ""))
			var unit := chapter.db.get_unit(StringName(str(row["kind"])))
			row["tier"] = unit.tier if unit != null else 0
			row["training_locked"] = estate.base_rules.training_locked(
				estate.base_state, chapter.army, DataConvert.to_int(row["id"])
			)
			rows.append(row)
	var caps := {"gold": 0, "powder": 0}
	var stock := 0
	if request != null:
		var permit := estate.permits.permit(request)
		if not permit.is_empty():
			caps = (permit["amounts"] as Dictionary).duplicate(true)
			if chapter.db.story.is_assault(request.mission_id):
				caps["powder"] = 0
			var account := estate.holdings.stock_account(str(permit["site"]), str(permit["funder"]))
			if (
				not account.is_empty()
				and estate.holdings.site_at(request.node_id) == permit["site"]
			):
				stock = estate.treasury.balance(account, "powder")
	var chosen: Array[int] = []
	var reserves: Array[int] = []
	var deploy_limit := DataConvert.to_int(estate.retinue_rules["deployed"])
	var reserve_limit := DataConvert.to_int(estate.retinue_rules["reserve"])
	for row: Dictionary in rows:
		if DataConvert.to_int(row["fit"]) > 0 and chosen.size() < deploy_limit:
			chosen.append(DataConvert.to_int(row["id"]))
		elif reserves.size() < reserve_limit:
			reserves.append(DataConvert.to_int(row["id"]))
	var available := powder
	var source := "site" if stock >= available else "carried"
	return {
		"enabled": true,
		"roster": rows,
		"deploy_limit": deploy_limit,
		"reserve_limit": reserve_limit,
		"gold_cap": caps["gold"],
		"powder_cap": caps["powder"],
		"gold_available": gold_amount,
		"powder_carried": available,
		"powder_site": stock,
		"pending_plan": StrategicRetinuePlan.view(estate.retinue_plan),
		"defaults":
		{
			"deployed": chosen,
			"reserve": reserves,
			"gold": mini(gold_amount, DataConvert.to_int(caps["gold"])),
			"powder": mini(maxi(stock, available), DataConvert.to_int(caps["powder"])),
			"source": source
		},
		"can_prepare":
		(
			request != null
			and snapshot.active_request == null
			and snapshot.pending_defeat == null
			and not chosen.is_empty()
		)
	}


static func base_offer(
	snapshot: StoryStrategicSnapshot, chapter: StrategicChapter, gold_amount: int, roster: Array
) -> Dictionary:
	if snapshot == null or not snapshot.estate.retinue_enabled():
		return {"enabled": false}
	var estate := snapshot.estate
	var rules := estate.base_rules
	var node := str(snapshot.turn.position(chapter.army).get("node", ""))
	var active := estate.base_state.active()
	var training_available := node == rules.node
	var recruit_available := estate.can_replenish_at(chapter.army, node, snapshot.turn.day(), false)
	var quotes: Array[Dictionary] = []
	var benefit := false
	for grant: Dictionary in estate.holdings.dawn_grants():
		if (
			grant["account"] == estate.base_account()
			and DataConvert.to_int((grant["amounts"] as Dictionary).get("gold")) > 0
		):
			benefit = true
	for row: Dictionary in roster:
		if not (row["wounded"] as Array).is_empty():
			benefit = true
		quotes.append(estate.base_quote(snapshot, DataConvert.to_int(row["id"]), false))
	return {
		"enabled": true,
		"node": node,
		"base_node": rules.node,
		"building": rules.building,
		"available": training_available or recruit_available,
		"training_available": training_available,
		"can_wait":
		(
			not active.is_empty()
			or (training_available and snapshot.pending_request() == null and benefit)
		),
		"training": active,
		"active": active,
		"history": estate.base_state.history(),
		"gold": gold_amount,
		"gold_available": gold_amount,
		"equipment": estate.treasury.balance(estate.equipment_account(), rules.equipment_resource),
		"equipment_available":
		estate.treasury.balance(estate.equipment_account(), rules.equipment_resource),
		"equipment_resource": rules.equipment_resource,
		"training_gold": rules.training_gold,
		"training_days": rules.training_days,
		"min_xp": rules.min_xp,
		"from_kind": rules.from_kind,
		"to_kind": rules.to_kind,
		"from": rules.from_kind,
		"to": rules.to_kind,
		"recruit_gold": rules.recruit_gold,
		"recruit_kind": rules.recruit_kind,
		"recruit_available": recruit_available,
		"roster": roster,
		"training_quotes": quotes,
		"recruit_quote": estate.base_quote(snapshot, 0, true)
	}
