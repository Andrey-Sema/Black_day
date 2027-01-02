class_name StrategicBattleFlow
extends RefCounted
## Presentation coordinator only. The campaign/bridge are the sole tactical owner and the
## sole durable transaction boundary. Requests wait for the ordinary scene's ready frame.

# Production run is deliberately different from StrategicMapScreen.RUN (QA map opening).
const RUN := StrategicExpeditionCatalog.BASE
const RUN_EXPANDED := StrategicExpeditionCatalog.EXPANDED
const SLOT := "manual"

var base_db: GameDB
var expanded_route: bool = false
var pending_expanded: bool
var pending_create: bool
var road: StrategicCampaign
var presenting: bool = false
var problem: String = ""
var pending: StringName
var token: String
var pending_road: StrategicCampaign
var cargo_pending: bool
var cargo_gold: int
var cargo_powder: int
var _selected_run: String = ""


func request(action: StringName, choice: String = "") -> void:
	if pending == &"":
		pending = action
		token = choice


func request_battle(value: StrategicCampaign) -> void:
	if pending == &"" and value != null:
		pending_road = value
		request(&"enter")


func request_expedition(expanded: bool, run: String, create: bool) -> void:
	if pending != &"":
		return
	pending_expanded = expanded
	pending_create = create
	request(&"expedition", run)


## Back or another title action may hide the picker before a busy worker
## gives the request its first safe frame. Once admitted, pending is already
## empty; leaving the actual prologue is not a cancellation of its profile.
func cancel_expedition_request() -> void:
	if pending == &"expedition":
		pending = &""
		token = ""
		pending_expanded = false
		pending_create = false


func expedition_page(index: int) -> Dictionary:
	return StrategicExpeditionCatalog.page(base_db, index)


## A route switch is an explicit title action, never migration of a living owner
## or a new grant of the other profile's prologue freight.
func select_route(expanded: bool, run: String = "", create: bool = false) -> bool:
	if presenting or (road != null and road.battle != null):
		return _no("Save the current strategic battle before switching routes.")
	var chosen := run
	if create:
		if not chosen.is_empty():
			return _no("The expedition could not be created.")
		chosen = StrategicExpeditionCatalog.allocate(expanded)
		if chosen.is_empty():
			return _no(
				"No safe expedition slot is available. A new run requires room for two verified save records."
			)
	elif not chosen.is_empty():
		if (
			StrategicExpeditionCatalog.mode_of(chosen) != int(expanded)
			or not StrategicExpeditionCatalog.checked_row(base_db, chosen).get("valid", false)
		):
			return _no("The saved expedition could not be opened. It was not replaced.")
	_selected_run = chosen
	expanded_route = expanded
	road = null
	problem = ""
	return true


func run_id() -> String:
	if not _selected_run.is_empty():
		return _selected_run
	return RUN_EXPANDED if expanded_route else RUN


func chapter() -> StrategicChapter:
	return StrategicChapter.load_default(base_db, expanded_route)


func existing_road() -> bool:
	return FileAccess.file_exists(StoryCampaignCheckpoint.slot_path(run_id(), SLOT))


func load_road() -> bool:
	road = StrategicCampaign.load_slot(chapter(), run_id(), SLOT)
	if road == null or road.snapshot.evacuation_record().is_empty():
		road = null
		return _no("The strategic save could not be opened. It was not replaced.")
	problem = ""
	return true


func evacuate(exported: StoryOperationEvacuated, profile_run: String) -> bool:
	if profile_run != run_id():
		return _no("The strategic save does not belong to this evacuation.")
	if exported == null:
		return _no("The evacuation has no verified result.")
	if existing_road():
		if not load_road() or road.snapshot.evacuation_record() != exported.write():
			return _no("The strategic save does not belong to this evacuation.")
	else:
		road = StrategicCampaign.begin_evacuated(chapter(), run_id(), SLOT, exported)
		if road == null:
			return _no("The evacuation could not be saved.")
	problem = ""
	return true


func enter(value: StrategicCampaign, generation: int) -> bool:
	if value == null or value.snapshot.pending_request() == null or value.battle != null:
		return _no("No strategic battle is waiting.")
	road = value
	if not road.fight(generation):
		return _no("The native battle could not open. The map save was kept.")
	return attach()


## Do not hide the map until the exact existing bridge is admitted for rendering.
func attach() -> bool:
	var battle := road.battle if road != null else null
	if battle == null or not battle.enable_presentation():
		return _display_refused()
	var borrowed := battle.presentation_runner()
	if borrowed == null or borrowed.world != battle.world() or borrowed.live == null:
		return _display_refused()
	presenting = true
	problem = ""
	return true


func _display_refused() -> bool:
	if road != null and road.battle != null:
		road.return_to_committed()
	presenting = false
	return _no("The native battle display could not open.")


func queue_order(order: SimCommand) -> bool:
	if not presenting or road == null or road.battle == null:
		return false
	return road.queue_order(order)


func can_withdraw() -> bool:
	return presenting and road != null and road.can_withdraw()


func suspend() -> bool:
	if road == null or road.battle == null or not road.suspend():
		return _no("Could not save the strategic battle. The last checkpoint was kept.")
	presenting = false
	problem = ""
	return true


func withdraw() -> bool:
	if not can_withdraw() or not road.withdraw():
		return _no("This battle has already begun. Save it instead.")
	presenting = false
	problem = ""
	return true


func has_defeat() -> bool:
	return road != null and road.has_pending_defeat()


func quote() -> Dictionary:
	return road.defeat_quote() if road != null else {}


func finish() -> bool:
	if road == null or not road.finish_battle():
		return _no("The strategic result could not be saved. The last checkpoint was kept.")
	presenting = false
	problem = ""
	return true


func next_day(generation: int) -> bool:
	if road == null or not road.advance_battle_day(generation):
		return _no("The next native day could not open. The last checkpoint was kept.")
	return attach()


func retry(generation: int) -> bool:
	if road == null or not road.retry_battle(generation):
		return _no("The retry could not open. Your strategic reserve was kept.")
	return attach()


func retreat(choice: String) -> bool:
	if road == null or choice.is_empty() or not road.retreat(choice):
		return _no("The retreat could not be saved. Your choice was not applied.")
	presenting = false
	problem = ""
	return true


func recover(generation: int) -> bool:
	if road == null or not road.recover_failed_battle(generation):
		return _no("The last native checkpoint could not be reopened.")
	return attach()


func _no(message: String) -> bool:
	problem = message
	presenting = false if road == null or road.battle == null else presenting
	if road != null and not road.problem.is_empty():
		Log.warn("strategic", road.problem)
	return false
