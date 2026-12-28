extends RefCounted
## Developer fixture coordinator only. All mechanics belong to existing owners.

enum Stage { UNAVAILABLE, HOME, ROUTE_REPORT, BATTLE, AFTERMATH, WEEK_DONE }

const Orders = preload("res://tools/qa/story_expansion/fixture_orders.gd")
const FIXTURE := "res://tools/qa/story_expansion/scenario.json"
const RUN := "qa_story_preview"
const SLOT := "tactical_preview"
const GUARDS := "qa_guards"
const SCOUTS := "qa_scouts"
const MISSION := "story_demo_hold"

var db: GameDB
var turn: StrategicTurn
var story := StoryCampaignState.new()
var events: StoryEventCatalog
var receipt: StoryOperationResult
var problem: String = ""
var map: Dictionary = {}
var _fixture: Dictionary = {}
var _operation: StoryOperationBattle


func load_fixture() -> bool:
	var raw: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(FIXTURE))
	if not raw is Dictionary:
		return _no("The developer fixture could not be read.")
	_fixture = raw
	for section: String in ["road_map", "armies", "event_catalog", "operation_catalog"]:
		if not _fixture.get(section) is Dictionary:
			return _no("The developer fixture is missing its %s section." % section)
	var authored: Dictionary = _fixture["event_catalog"]
	if not _valid_copy(authored.get("localization_keys")):
		return _no("The developer fixture needs EN/RU copy for each declared key.")
	map = _fixture["road_map"]
	events = StoryEventCatalog.parse(JSON.stringify(authored))
	var starts: Dictionary = _fixture["armies"]
	turn = StrategicTurn.start(StrategicRoadMap.read(map), starts)
	db = GameDB.load_default(SimWorld.TICK_RATE)
	db.story = StoryCatalog.parse(
		FileAccess.get_file_as_string(StoryCatalog.PATH),
		db,
		JSON.stringify(_fixture["operation_catalog"])
	)
	if turn == null or not events.errors.is_empty() or not db.story.errors.is_empty():
		turn = null
		return _no("The existing loaders rejected the developer fixture.")
	return true


func stage() -> Stage:
	if turn == null:
		return Stage.UNAVAILABLE
	if _operation != null:
		return Stage.BATTLE if _field() != null else Stage.UNAVAILABLE
	if not turn.pending_operation().is_empty():
		return Stage.ROUTE_REPORT
	if receipt == null:
		return Stage.HOME
	return Stage.AFTERMATH if turn.minute() < StrategicTurn.WEEK_MINUTES else Stage.WEEK_DONE


func begin_week() -> bool:
	if stage() != Stage.HOME or turn.minute() != 0:
		return _no("This fixture week has already started.")
	if not Orders.plan_week(turn, _fixture):
		return _no("The fixture's march orders were not accepted.")
	if turn.finish_week() <= 0 or turn.pending_operation().is_empty():
		return _no("The week did not reach its authored defense.")
	problem = ""
	return true


func preview_routes() -> Array[Dictionary]:
	return Orders.preview_week(turn, _fixture) if stage() == Stage.HOME else []


func offers(actor: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var context := _context(actor)
	if context == null:
		return result
	for offer in StoryEventRules.offers(events, story, context):
		for choice in offer.choices:
			(
				result
				. append(
					{
						"event": offer.id,
						"choice": choice,
						"title_key": offer.title_key,
						"body_key": offer.body_key,
						"label_key": offer.choice_labels.get(choice, ""),
					}
				)
			)
	return result


func presentation_copy(key: String, locale: String) -> String:
	var copy: Dictionary = _fixture.get("presentation_copy", {})
	var language := "ru" if locale.begins_with("ru") else "en"
	var entries: Dictionary = copy.get(language, {})
	return str(entries.get(key, ""))


func _valid_copy(keys: Variant) -> bool:
	var raw: Variant = _fixture.get("presentation_copy", {})
	if not raw is Dictionary or not keys is Array:
		return false
	var copy: Dictionary = raw
	for locale: String in ["en", "ru"]:
		var entries: Variant = copy.get(locale)
		if not entries is Dictionary:
			return false
		var by_key: Dictionary = entries
		if by_key.size() != (keys as Array).size():
			return false
		for key: Variant in keys:
			var line: Variant = by_key.get(key)
			if not key is String or not line is String or str(line).strip_edges().is_empty():
				return false
	return true


func choose(actor: String, event: String, choice: String) -> bool:
	var context := _context(actor)
	var result := StoryEventRules.resolve(events, story, context, event, choice)
	if result.status != StoryEventRules.Status.ACCEPTED or result.candidate == null:
		return _no("That choice is not available to this character now.")
	story = result.candidate
	problem = ""
	return true


func launch_defense() -> bool:
	if stage() != Stage.ROUTE_REPORT or not can_launch_native():
		return _no("The pending defense needs the native C++ owner.")
	var raw := turn.pending_operation()
	raw["version"] = StoryOperationRequest.VERSION
	var request := StoryOperationRequest.read(raw)
	if request == null:
		return _no("The pending operation identity is invalid.")
	var prepared := StoryProfile.new().prepare(db, request.mission_id)
	var next := StoryOperationBattle.new()
	if not next.begin(request, prepared, db, 1, RUN, SLOT):
		return _no(next.problem)
	_operation = next
	problem = ""
	return true


func can_launch_native() -> bool:
	return NativeBridge.enabled and NativeBridge.available()


func order_to_yard() -> bool:
	var world := _field()
	if world == null or world.squads.is_empty() or world.get_winner() != SimWorld.NO_WINNER:
		return _no("There is no live defense squad to order.")
	var target := world.siege.fortress.yard.get_center()
	var cmd := MoveCommand.create(world.tick + 1, PackedInt32Array([world.squads[0].id]), target)
	if not _operation.queue(cmd):
		return _no("The native owner did not accept the movement order.")
	problem = ""
	return true


func step_defense() -> bool:
	var world := _field()
	if world == null:
		return _no("No tactical operation is running.")
	var before := world.cpp_ticks
	_operation.step(StoryOperationBattle.MAX_STEP)
	if world.cpp_ticks <= before or world.cpp_ticks != world.tick:
		return _no("The native operation did not advance: %s" % _operation.problem)
	if world.get_winner() != SimWorld.NO_WINNER:
		return _collect_result()
	problem = ""
	return true


func continue_week() -> bool:
	if stage() != Stage.AFTERMATH or turn.continue_week() <= 0:
		return _no("There is no interrupted week to continue.")
	problem = ""
	return true


func battle_tick() -> int:
	var world := _field()
	return world.cpp_ticks if world != null else (receipt.ticks if receipt != null else 0)


func pending_id() -> String:
	return str(turn.pending_operation().get("operation_id", "")) if turn != null else ""


func _field() -> SimWorld:
	return _operation.world() if _operation != null else null


func _context(actor: String) -> StoryEventRules.Context:
	match stage():
		Stage.ROUTE_REPORT:
			return StoryEventRules.Context.new("dawn", actor, turn.day())
		Stage.AFTERMATH:
			return StoryEventRules.Context.new("operation_report", actor, turn.day())
		_:
			return null


func _collect_result() -> bool:
	var result := _operation.take_result()
	if result == null:
		return _no("No authoritative tactical receipt: " + _operation.problem)
	var pending := turn.pending_operation()
	pending["version"] = StoryOperationRequest.VERSION
	var expected := StoryOperationRequest.read(pending)
	if expected == null or not result.matches(RUN, SLOT, expected):
		return _no("The native receipt does not belong to this pending operation.")
	var candidate := StoryCampaignState.read(story.to_dict())
	if candidate == null or not candidate.set_fact("held_fixture", result.winner == 0):
		return _no("The narrative state cannot record the native outcome.")
	if not turn.resolve_operation(result, RUN, SLOT):
		return _no("The strategic owner rejected a repeated operation.")
	story = candidate
	receipt = result
	_operation = null
	problem = ""
	return true


func _no(message: String) -> bool:
	problem = message
	return false
