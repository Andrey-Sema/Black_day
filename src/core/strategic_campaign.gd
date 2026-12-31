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


static func load_slot(source: StrategicChapter, run: String, slot: String) -> StrategicCampaign:
	if source == null or not source.valid():
		return null
	var campaign := StrategicCampaign.new()
	campaign.chapter = source
	campaign.snapshot = Store.load_strategic_slot(run, slot, source.roads)
	if campaign.snapshot == null or campaign.snapshot.estate == null:
		return null
	Store.recover_strategic_slot(run, slot, source.roads)
	campaign._record_outcome()  # the game may have closed between the verdict and its record
	return campaign


func gold() -> int:
	var estate := snapshot.estate
	return estate.treasury.balance(estate.catalog.account_for(chapter.player))


## The gold of the last battle: {earned, kept}, what it brought and what of that has gone to the
## treasury. {} before the first verdict and after a battle that was called off.
func last_reward() -> Dictionary:
	if snapshot.receipt == null:
		return {}
	var evidence := snapshot.receipt.strategic.funding_evidence()
	return {
		"earned": evidence["gold_local_credits"],
		"kept": snapshot.estate.treasury.reward_of(evidence),
	}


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
	var before := snapshot.turn.minute()
	var step := mini(minutes, Tx.MAX_ADVANCE)
	if not _commit(Tx.advance(snapshot, step), "the calendar stands still"):
		return 0
	return snapshot.turn.minute() - before


## Opens the waiting battle, or goes on with the one in the slot.
func fight(generation: int) -> bool:
	var request := snapshot.pending_request()
	if request == null or battle != null:
		return _no("no battle is waiting")
	if snapshot.active_request == null:
		var ready := chapter.prepare(request.mission_id, challenge)
		if not _commit(
			Tx.stage_launch(snapshot, ready, chapter.db, generation), "the battle was not admitted"
		):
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
func withdraw() -> bool:
	if battle == null:
		return _no("no battle is being fought")
	var cancelled := battle.cancel()
	if cancelled == null:
		return _no("the battle has already begun")
	battle = null
	return _commit(Tx.cancel(snapshot, cancelled), "the battle was not called off")


## Takes the verdict of a finished battle: the calendar runs to the end of its window first.
func conclude() -> bool:
	if battle == null or battle.world().get_winner() == SimWorld.NO_WINNER:
		return _no("the battle is not over")
	while not snapshot.turn.operation_ready():
		if advance(Tx.MAX_ADVANCE) == 0:
			return false
	var result := battle.take_result()
	if result == null:
		return _no(battle.problem)
	battle = null
	return (
		_commit(Tx.settle(snapshot, result), "the verdict was not accepted") and _record_outcome()
	)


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
