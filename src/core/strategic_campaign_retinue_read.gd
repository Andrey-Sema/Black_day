extends RefCounted
## Read-only presentation of the roster and supply rules.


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
