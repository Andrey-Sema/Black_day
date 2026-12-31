# gdlint: disable=max-public-methods
class_name StrategicCampaign
extends RefCounted
## The one door to a strategic campaign for the map screen, the battle scene and the tools.
## Every accepted action is a transaction of StoryStrategicTransactions, written to the slot
## before it becomes the current state; a refused or failed one leaves both as they were and
## says why in [member problem]. The screens read [member snapshot] and never change it.

const Tx = preload("res://src/core/story_strategic_transactions.gd")
const Store = preload("res://src/core/story_campaign_checkpoint.gd")

var chapter: StrategicChapter
var snapshot: StoryStrategicSnapshot
## The battle being fought, or null while the map is open.
var battle: StoryOperationBattle
var challenge: int
var problem: String = ""
var _road_events: StoryEventChapter
var _uncommitted_result: StoryOperationResult


## A new campaign in an empty slot. [param survivors]: see StrategicChapter.open().
static func begin(
	source: StrategicChapter, run: String, slot: String, survivors: CampaignState = null
) -> StrategicCampaign:
	if source == null or FileAccess.file_exists(Store.slot_path(run, slot)):
		return null
	var campaign := StrategicCampaign.new()
	campaign.chapter = source
	var opening := source.open(run, slot, survivors)
	return campaign if campaign._commit(opening, "the campaign cannot be opened") else null


## A new road slot seeded only from the checked prologue evacuation. A repeated
## handoff never overwrites or recredits an existing slot.
static func begin_evacuated(
	source: StrategicChapter, run: String, slot: String, exported: StoryOperationEvacuated
) -> StrategicCampaign:
	if source == null or exported == null or FileAccess.file_exists(Store.slot_path(run, slot)):
		return null
	var campaign := StrategicCampaign.new()
	campaign.chapter = source
	var opening := source.open(run, slot, null, exported)
	return campaign if campaign._commit(opening, "the evacuation could not be opened") else null


static func load_slot(source: StrategicChapter, run: String, slot: String) -> StrategicCampaign:
	if source == null or not source.valid():
		return null
	var campaign := StrategicCampaign.new()
	campaign.chapter = source
	campaign.snapshot = Store.load_strategic_slot(run, slot, source.roads)
	if campaign.snapshot == null or campaign.snapshot.estate == null:
		return null
	if campaign.snapshot.estate.retinue_rules != source.retinue_rules:
		return null
	if (
		campaign.snapshot.estate.retinue_enabled()
		and campaign.snapshot.estate.base_rules.write() != source.base_rules.write()
	):
		return null
	Store.recover_strategic_slot(run, slot, source.roads)
	campaign._record_outcome()  # the game may have closed between the verdict and its record
	return campaign


func gold() -> int:
	var estate := snapshot.estate
	return estate.treasury.balance(estate.catalog.account_for(chapter.player))


func carried_powder() -> int:
	var estate := snapshot.estate
	return estate.treasury.balance(estate.catalog.account_for(chapter.player), "powder")


func at_goal() -> bool:
	return str(snapshot.turn.position(chapter.army).get("node", "")) == chapter.goal


## The battle waiting at [param node]: written there and not fought yet.
func mission_at(node: String) -> String:
	var mission := chapter.mission_at(node)
	if mission.is_empty():
		return ""
	for ending in StoryOperationResult.ENDINGS:
		if snapshot.story.has_fact(StrategicChapter.outcome_fact(mission, ending)):
			return ""
	return mission


## The quickest way of the player's army: route, minutes, arrival_day... ({} without one).
func preview(node: String) -> Dictionary:
	var here := str(snapshot.turn.position(chapter.army).get("node", ""))
	if here.is_empty() or here == node:
		return {}
	var known: Array = []
	for row: Dictionary in chapter.links():
		known.append([row["a"], row["b"]])
	return StrategicRoutePreview.find(
		chapter.roads,
		here,
		node,
		chapter.places(),
		known,
		snapshot.turn.minute(),
		StrategicTurn.WEEK_MINUTES
	)


## Sends the player's army to the nearest stop towards [param node]: an unfought battle on the
## way ends the march there.
func march(node: String) -> bool:
	var way := preview(node)
	if way.is_empty():
		return _no("no way there")
	var full: PackedStringArray = way["route"]
	var route := full
	var mission := ""
	for index in range(1, full.size()):
		mission = mission_at(full[index])
		if not mission.is_empty():
			route = full.slice(0, index + 1)
			break
	return _commit(Tx.plan(snapshot, chapter.army, route, mission), "the army cannot march now")


## Lets the calendar run; stops by itself at a battle and at the end of the week. Returns the
## minutes that passed.
func advance(minutes: int) -> int:
	if snapshot.active_request != null or _uncommitted_result != null:
		return 0
	return _advance_clock(minutes)


func _advance_clock(minutes: int) -> int:
	var before := snapshot.turn.minute()
	var step := mini(minutes, Tx.MAX_ADVANCE)
	if not _commit(Tx.advance(snapshot, step), "the calendar stands still"):
		return 0
	return snapshot.turn.minute() - before


## Opens the waiting battle, or goes on with the one in the slot.
func fight(generation: int) -> bool:
	var request := snapshot.pending_request()
	if request == null or battle != null or has_pending_defeat() or _uncommitted_result != null:
		return _no("no battle is waiting")
	if snapshot.active_request == null:
		if snapshot.estate.retinue_enabled() and snapshot.estate.retinue_plan.is_empty():
			return _no("choose the retinue before launching")
		var ready := chapter.prepare(request.mission_id, challenge)
		if not _commit(
			Tx.stage_launch(snapshot, ready, chapter.db, generation), "the battle was not admitted"
		):
			return false
	if not _sync_admitted_clock():
		return false
	var opened := StoryOperationBattle.new()
	if not opened.resume(
		request,
		chapter.db,
		generation,
		snapshot.run_id,
		snapshot.slot_id,
		snapshot.active_binding()
	):
		return _no(opened.problem)
	battle = opened
	return true


## Saves the battle in the middle and goes back to the map.
func suspend() -> bool:
	if battle == null:
		return _no("no battle is being fought")
	var binding := battle.suspend()
	if binding.is_empty():
		return _no(battle.problem)
	battle = null
	return _commit(Tx.checkpoint(snapshot, binding), "the battle was not saved")


## Calls off a battle nobody has given an order in yet; the reserve goes back.
func can_withdraw() -> bool:
	return battle != null and battle.can_withdraw()


func withdraw() -> bool:
	if battle == null:
		return _no("no battle is being fought")
	var cancelled := battle.cancel()
	if cancelled == null:
		return _no("the battle has already begun")
	battle = null
	return _commit(Tx.cancel(snapshot, cancelled), "the battle was not called off")


## Compatibility with the developer smoke scene, now the same player decision path.
func conclude() -> bool:
	return finish_battle()


func queue_order(order: SimCommand) -> bool:
	return battle != null and battle.queue(order)


func has_pending_defeat() -> bool:
	return snapshot != null and snapshot.pending_defeat != null


func defeat_quote() -> Dictionary:
	return StoryOperationRetreat.quote(snapshot.pending_defeat) if has_pending_defeat() else {}


## Save and commit the newly admitted day before moving the strategic clock.
## A load after the pin/clock gap catches up only to that exact day.
func advance_battle_day(generation: int) -> bool:
	if battle == null or not battle.has_next_day():
		return _no("the battle has no next day")
	if not battle.advance_day(generation):
		return _no(battle.problem)
	if not suspend():
		return false
	return fight(generation)


# gdlint: disable=max-returns
func finish_battle() -> bool:
	if _uncommitted_result == null:
		if battle == null or battle.presentation_runner() == null:
			return _no("the battle is not over")
		var runner := battle.presentation_runner()
		if (
			runner.is_running()
			or not runner.live.stopped.is_empty()
			or runner.live.winner == SimWorld.NO_WINNER
		):
			return _no("the battle is not over")
		if battle.has_next_day():
			return _no("the next battle day is waiting")
		var player := 1 if battle.presentation_state().story_assault else 0
		_uncommitted_result = (
			battle.take_defeat() if runner.live.winner != player else battle.take_result()
		)
		if _uncommitted_result == null:
			return _no(battle.problem)
		battle = null
	var result := _uncommitted_result
	if result.succeeded():
		if not _commit(Tx.finish_success(snapshot, result), "the verdict was not accepted"):
			return false
	else:
		if not _commit(Tx.record_defeat(snapshot, result), "the defeat was not saved"):
			return false
	_uncommitted_result = null
	return _record_outcome()


func retry_battle(generation: int) -> bool:
	if battle != null or not has_pending_defeat():
		return _no("no defeat is waiting")
	if Store.recover_strategic_slot(snapshot.run_id, snapshot.slot_id, chapter.roads) != OK:
		return _no("the checkpoint was not recovered")
	var request := snapshot.active_request
	var pin := StoryOperationBattle.stage_retry(
		snapshot.run_id,
		snapshot.slot_id,
		request,
		snapshot.active_binding(),
		chapter.db,
		generation
	)
	if pin.is_empty():
		return _no("the retry opening was not admitted")
	var candidate := Tx.retry(snapshot, pin)
	if candidate == null:
		return _no("the retry checkpoint did not match the opening")
	if not _commit(candidate, "the battle was not restarted"):
		return false
	return fight(generation)


func retreat(token: String) -> bool:
	if battle != null or not has_pending_defeat():
		return _no("no defeat is waiting")
	return (
		_commit(Tx.retreat(snapshot, token), "the retreat was not accepted") and _record_outcome()
	)


func recover_failed_battle(generation: int) -> bool:
	return return_to_committed() and fight(generation)


func return_to_committed() -> bool:
	if has_pending_defeat() or _uncommitted_result != null:
		return _no("the verdict is waiting")
	if battle != null:
		if battle.presentation_runner() != null and not battle.abandon_to_committed():
			return _no("the battle owner is busy")
		battle = null
	if Store.recover_strategic_slot(snapshot.run_id, snapshot.slot_id, chapter.roads) != OK:
		return _no("the checkpoint was not recovered")
	return true


func _sync_admitted_clock() -> bool:
	var day := StoryOperationCheckpoint.binding_day(
		snapshot.run_id, snapshot.slot_id, snapshot.active_request, snapshot.active_binding()
	)
	if day < 1:
		return _no("the battle day was not authenticated")
	var window := snapshot.turn.operation_window()
	var target := (
		DataConvert.to_int(window.get("start_minute")) + (day - 1) * StrategicTurn.DAY_MINUTES
	)
	return _advance_to(target)


func _advance_to(target: int) -> bool:
	if target < snapshot.turn.minute():
		return _no("the calendar is ahead of the admitted day")
	while snapshot.turn.minute() < target:
		if _advance_clock(target - snapshot.turn.minute()) == 0:
			return false
	return true


## The only presentation and decision entry point for the authored road events.
## Offers are recomputed from the current signed snapshot, never a UI-supplied trigger.
func story_offers() -> Array[StoryEventRules.Offer]:
	if not _story_available():
		return []
	return _road_events.offers(
		snapshot.story,
		snapshot.turn.day(),
		_story_node(),
		_site_lost("river_post"),
		_site_lost("quarry_post")
	)


func story_words() -> Dictionary[String, String]:
	return _road_events.english.duplicate() if _load_road_events() else {}


func choose_story(event_id: String, choice_id: String) -> bool:
	if not _story_available():
		return _no("no story choice is available")
	var candidate := _road_events.resolve(
		snapshot.story,
		snapshot.turn.day(),
		_story_node(),
		_site_lost("river_post"),
		_site_lost("quarry_post"),
		event_id,
		choice_id
	)
	return _commit(Tx.apply_story(snapshot, candidate), "the story choice was not accepted")


func _story_available() -> bool:
	return (
		snapshot != null
		and snapshot.estate != null
		and snapshot.pending_request() == null
		and battle == null
		and _load_road_events()
	)


func _load_road_events() -> bool:
	if chapter == null or chapter.id != "road_to_reinhard":
		return false
	if _road_events == null:
		_road_events = StoryEventChapter.load_default()
	return _road_events.errors.is_empty()


func _story_node() -> String:
	return str(snapshot.turn.position(chapter.army).get("node", ""))


func _site_lost(node: String) -> bool:
	var holds := snapshot.estate.holdings
	var site := holds.site_at(node)
	return not site.is_empty() and holds.controller_of(site) != chapter.player


func _record_outcome() -> bool:
	var last := snapshot.receipt
	if last == null or snapshot.pending_request() != null:
		return true
	var fact := StrategicChapter.outcome_fact(last.request.mission_id, last.ending)
	if snapshot.story.has_fact(fact):
		return true
	var story := StoryCampaignState.read(snapshot.story.to_dict())
	if not story.set_fact(fact, true):
		return _no("the outcome was not recorded")
	return _commit(Tx.apply_story(snapshot, story), "the outcome was not recorded")


func _commit(next: StoryStrategicSnapshot, why: String) -> bool:
	if next == null:
		return _no(why)
	var error := Store.save_strategic_slot(next.run_id, next.slot_id, next)
	if error != OK:
		return _no("%s (%s)" % [why, error_string(error)])
	snapshot = next
	problem = ""
	return true


func _no(why: String) -> bool:
	problem = why
	return false


func retinue_offer() -> Dictionary:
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
	var available := carried_powder()
	var source := "site" if stock >= available else "carried"
	return {
		"enabled": true,
		"roster": rows,
		"deploy_limit": deploy_limit,
		"reserve_limit": reserve_limit,
		"gold_cap": caps["gold"],
		"powder_cap": caps["powder"],
		"gold_available": gold(),
		"powder_carried": available,
		"powder_site": stock,
		"pending_plan": StrategicRetinuePlan.view(estate.retinue_plan),
		"defaults":
		{
			"deployed": chosen,
			"reserve": reserves,
			"gold": mini(gold(), DataConvert.to_int(caps["gold"])),
			"powder": mini(maxi(stock, available), DataConvert.to_int(caps["powder"])),
			"source": source
		},
		"can_prepare":
		(
			request != null
			and snapshot.active_request == null
			and not has_pending_defeat()
			and not chosen.is_empty()
		)
	}


func configure_retinue(
	deployed: PackedInt32Array,
	reserve: PackedInt32Array,
	gold_amount: int,
	powder_amount: int,
	source: String
) -> bool:
	if snapshot == null or not snapshot.estate.retinue_enabled() or snapshot.active_request != null:
		return _no("the retinue cannot be changed")
	var request := snapshot.pending_request()
	if request == null:
		return _no("no battle is waiting")
	var roster: StrategicArmyRoster = snapshot.estate.rosters.get(request.army_id)
	var plan := StrategicRetinuePlan.create(
		request,
		roster,
		deployed,
		reserve,
		gold_amount,
		powder_amount,
		source,
		snapshot.estate.retinue_rules
	)
	return _commit(
		Tx.configure_retinue(snapshot, plan), "the retinue contribution was not accepted"
	)


func base_offer() -> Dictionary:
	if snapshot == null or not snapshot.estate.retinue_enabled():
		return {"enabled": false}
	var estate := snapshot.estate
	var rules := estate.base_rules
	var node := str(snapshot.turn.position(chapter.army).get("node", ""))
	var active := estate.base_state.active()
	var training_available := node == rules.node
	var recruit_available := estate.can_replenish_at(chapter.army, node, snapshot.turn.day(), false)
	var roster: Array = retinue_offer().get("roster", [])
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
		quotes.append(training_quote(DataConvert.to_int(row["id"])))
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
		"gold": gold(),
		"gold_available": gold(),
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
		"recruit_quote": recruit_quote()
	}


func training_quote(squad_id: int) -> Dictionary:
	return snapshot.estate.base_quote(snapshot, squad_id, false) if snapshot != null else {}


func recruit_quote() -> Dictionary:
	return snapshot.estate.base_quote(snapshot, 0, true) if snapshot != null else {}


func start_training(squad_id: int) -> bool:
	return _commit(Tx.base_action(snapshot, squad_id, false), "the training was not accepted")


func recruit() -> bool:
	return _commit(Tx.base_action(snapshot, 0, true), "the replenishment was not accepted")


func recruit_retinue() -> bool:
	return recruit()


func rename_retinue(squad_id: int, name_text: String) -> bool:
	return _commit(Tx.rename_retinue(snapshot, squad_id, name_text), "the name was not accepted")
