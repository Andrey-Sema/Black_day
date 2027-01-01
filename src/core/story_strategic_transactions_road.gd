extends RefCounted
## P5 actions on detached candidates only. The public facade commits them through
## the same signed checkpoint as ordinary turns. Equal-minute actions are replayed.


static func stationary(snapshot: StoryStrategicSnapshot) -> String:
	if snapshot.live_road == null or snapshot.pending_request() != null:
		return ""
	var id := str(snapshot.live_road.rules["army"])
	if snapshot.turn.is_marching(id) or not snapshot.turn.pending_encounter().is_empty():
		return ""
	return str(snapshot.turn.position(id).get("node", ""))


static func can_scout(snapshot: StoryStrategicSnapshot) -> bool:
	return (
		snapshot.live_road != null
		and snapshot.live_road.due_minute < 0
		and (
			snapshot.turn.minute() + DataConvert.to_int(snapshot.live_road.rules["scout_minutes"])
			<= StrategicTurn.MAX_MINUTE
		)
		and not stationary(snapshot).is_empty()
	)


static func advance_limit(snapshot: StoryStrategicSnapshot, minutes: int) -> int:
	var journal := snapshot.live_road
	if journal == null:
		return minutes
	if journal.due_minute >= 0:
		minutes = mini(minutes, journal.due_minute - snapshot.turn.minute())
	# Reaching the chapter goal is itself an ordinary clock stop. A later player
	# action can still advance time there (e.g. training), but a week skip does
	# not skip the moment of arrival and spring a later pursuer immediately.
	var arrival := snapshot.turn.minutes_until_arrival(
		str(journal.rules["army"]), str(journal.rules["goal"])
	)
	return mini(minutes, arrival) if arrival > 0 else minutes


static func after_advance(snapshot: StoryStrategicSnapshot) -> void:
	var journal := snapshot.live_road
	if journal == null:
		return
	var encounter := snapshot.turn.pending_encounter()
	if not encounter.is_empty():
		journal.observe(snapshot.turn, str(encounter["enemy"]), "contact")
	if journal.due_minute >= 0 and snapshot.turn.minute() >= journal.due_minute:
		journal.finish_scout(snapshot.turn)


static func can_plan(snapshot: StoryStrategicSnapshot, army: String) -> bool:
	return (
		snapshot.live_road == null
		or army != snapshot.live_road.rules["army"]
		or snapshot.live_road.due_minute < 0
	)


static func plan_continues(before: StoryStrategicSnapshot, after: StoryStrategicSnapshot) -> bool:
	if before.live_road.due_minute < 0:
		return true
	var army := str(before.live_road.rules["army"])
	return before.turn.is_marching(army) == after.turn.is_marching(army)


## Only a pursuit launched after a witnessed contact is visible. The estimate
## expires rather than replacing the last-known marker with a live enemy position.
static func intel(snapshot: StoryStrategicSnapshot) -> Dictionary:
	var journal := snapshot.live_road
	var minute := snapshot.turn.minute()
	var rows := journal.intel(minute)
	var pursuit := snapshot.turn.witnessed_pursuit()
	if pursuit.is_empty():
		return rows
	var id := str(pursuit["enemy"])
	var sighting: Dictionary = rows.get(id, {})
	var seen := DataConvert.to_int(pursuit["seen_minute"])
	var age := minute - seen
	var eta := DataConvert.to_int(pursuit["arrival_minute"]) - minute
	if (
		not sighting.is_empty()
		and DataConvert.to_int(sighting["minute"]) <= seen
		and age >= 0
		and age < DataConvert.to_int(journal.rules["scout_memory_minutes"])
		and eta > 0
		and eta <= DataConvert.to_int(journal.rules["pursuit_horizon_minutes"])
	):
		sighting["pursuit_to"] = pursuit["to"]
		sighting["pursuit_age"] = age
		sighting["eta_minutes"] = eta
	return rows


static func convoy(snapshot: StoryStrategicSnapshot) -> Dictionary:
	var journal := snapshot.live_road
	if journal == null:
		return {}
	var node := stationary(snapshot)
	var owner := str(journal.rules["actor"])
	var estate := snapshot.estate
	var account := estate.catalog.account_for(owner)
	var stock := estate.holdings.stock_account(estate.holdings.site_at(node), owner)
	var cap: Dictionary = journal.rules["convoy_capacity"]
	return {
		"node": node,
		"carried": StrategicConvoy.cargo(estate.treasury, account, cap),
		"stock": StrategicConvoy.cargo(estate.treasury, stock, cap),
		"capacity": cap.duplicate(),
		"can_transfer": not stock.is_empty() and journal.due_minute < 0,
	}


static func withheld_cargo(snapshot: StoryStrategicSnapshot, enemy: String) -> Dictionary:
	var journal := snapshot.live_road
	if journal == null or not (journal.rules["pursuers"] as Dictionary).has(enemy):
		return {}
	var account := snapshot.estate.catalog.account_for(str(journal.rules["actor"]))
	return StrategicConvoy.seizure(
		snapshot.estate.treasury, account, journal.rules["convoy_capacity"] as Dictionary
	)


## This is already published campaign information, not a spawned field battle.
static func unfought_mission(snapshot: StoryStrategicSnapshot, node: String) -> String:
	if node.is_empty():
		return ""
	var army := str(snapshot.live_road.rules["army"])
	var permits := snapshot.estate.permits.write()
	var ids := permits.keys()
	ids.sort()
	for id: String in ids:
		var row: Dictionary = permits[id]
		if (
			row["army"] != army
			or row["node"] != node
			or row["funder"] != snapshot.live_road.rules["actor"]
		):
			continue
		var finished := false
		for ending: String in StoryOperationResult.ENDINGS:
			if snapshot.story.has_fact(StrategicChapter.outcome_fact(id, ending)):
				finished = true
				break
		if not finished:
			return id
	return ""


## A contact does not create or instantly admit a battlefield. Only an eligible
## authored operation at this exact node can reach the normal native admission UI.
static func encounter_mission(snapshot: StoryStrategicSnapshot, node: String) -> String:
	var army := str(snapshot.live_road.rules["army"])
	var day := snapshot.turn.day()
	var estate := snapshot.estate
	return (
		unfought_mission(snapshot, node)
		if (
			snapshot.turn.minute() > 0
			and (estate.can_deploy(army, day) or estate.can_replenish_at(army, node, day))
		)
		else ""
	)


static func withdrawals(
	snapshot: StoryStrategicSnapshot, candidates: PackedStringArray
) -> PackedStringArray:
	var exits := snapshot.turn.encounter_withdrawals(candidates)
	var safe := PackedStringArray()
	for exit: String in exits:
		if unfought_mission(snapshot, exit).is_empty():
			safe.append(exit)
	return safe


static func step(source: StoryStrategicSnapshot, decision: Dictionary) -> StoryStrategicSnapshot:
	if source == null or source.live_road == null or source.pending_request() != null:
		return null
	var next := StoryStrategicSnapshot.read(source.turn.road_map(), source.write())
	if next == null or not next.live_road.record(next.turn, decision):
		return null
	match decision["kind"]:
		"scout":
			if not can_scout(source):
				return null
			next.live_road.due_minute = (
				next.turn.minute() + DataConvert.to_int(next.live_road.rules["scout_minutes"])
			)
		"transfer":
			if not _transfer(next, decision):
				return null
		"encounter":
			if not _resolve(next, decision):
				return null
	return next if next.estate.valid_for(next) and next.road_valid() else null


static func _transfer(snapshot: StoryStrategicSnapshot, action: Dictionary) -> bool:
	var node := stationary(snapshot)
	if node.is_empty() or snapshot.live_road.due_minute >= 0:
		return false
	var estate := snapshot.estate
	var rules := snapshot.live_road.rules
	var actor := str(rules["actor"])
	var purse := estate.catalog.account_for(actor)
	var stock := estate.holdings.stock_account(estate.holdings.site_at(node), actor)
	var resource := str(action["resource"])
	var amount := DataConvert.to_int(action["amount"])
	var loading: bool = action["load"]
	var source := stock if loading else purse
	var target := purse if loading else stock
	var limit := (
		DataConvert.to_int((rules["convoy_capacity"] as Dictionary)[resource])
		if loading
		else StrategicTreasuryWire.MAX_BALANCE
	)
	return (
		StrategicConvoy.can_load(estate.treasury, source, target, resource, amount, limit)
		and estate.treasury.transfer(_id(snapshot), source, target, {resource: amount})
	)


static func _resolve(snapshot: StoryStrategicSnapshot, action: Dictionary) -> bool:
	var journal := snapshot.live_road
	var current := snapshot.turn.pending_encounter()
	var enemy := str(action["enemy"])
	var at_half := DataConvert.to_int(action["at_half"])
	var choice := str(action["choice"])
	var argument := str(action["argument"])
	if current.get("enemy") != enemy or current.get("at_half") != at_half:
		return false
	var node := str(current["node"])
	if not _choice_authorized(snapshot, choice, argument, node, str(current["from"])):
		return false
	if not snapshot.turn.resolve_encounter(enemy, at_half, choice, argument):
		return false
	# Scouts cannot keep observing their origin after a forced withdrawal.
	if choice != "bypass":
		journal.due_minute = -1
	if choice != "withdraw":
		return true
	var cargo := withheld_cargo(snapshot, enemy)
	var estate := snapshot.estate
	var source := estate.catalog.account_for(str(journal.rules["actor"]))
	var destination := estate.catalog.account_for(
		str((journal.rules["pursuers"] as Dictionary)[enemy])
	)
	return cargo.is_empty() or estate.treasury.transfer(_id(snapshot), source, destination, cargo)


static func _choice_authorized(
	snapshot: StoryStrategicSnapshot, choice: String, argument: String, node: String, from: String
) -> bool:
	match choice:
		"battle":
			return not argument.is_empty() and argument == encounter_mission(snapshot, node)
		"bypass":
			return unfought_mission(snapshot, node).is_empty()
		"withdraw":
			var destination := from if node.is_empty() else argument
			return unfought_mission(snapshot, destination).is_empty()
	return false


static func _id(snapshot: StoryStrategicSnapshot) -> String:
	return "road_action_%d" % snapshot.live_road.sequence
