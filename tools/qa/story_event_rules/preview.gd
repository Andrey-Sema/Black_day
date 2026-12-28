extends SceneTree
## A read-only authoring preview for one draft and an explicitly supplied scratch state.

const Rules = preload("res://src/sim/story/story_event_rules.gd")
const USAGE := (
	"Pass CATALOG [SCRATCH_STATE TRIGGER ACTOR DAY [EVENT CHOICE | --metadata]] after --; "
	+ "the preview never writes a file."
)


func _initialize() -> void:
	quit(_run(OS.get_cmdline_user_args()))


static func _run(args: PackedStringArray) -> int:
	if args.size() not in [1, 5, 6, 7] or (args.size() == 6 and args[5] != "--metadata"):
		printerr(USAGE)
		return 2
	if not FileAccess.file_exists(args[0]):
		printerr("Catalog not found: " + args[0])
		return 2
	var catalog := StoryEventCatalog.parse(FileAccess.get_file_as_string(args[0]))
	if not catalog.errors.is_empty():
		for error in catalog.errors:
			printerr(error)
		return 1
	if args.size() == 1:
		print("STORY_EVENT_CATALOG_VALID")
		return 0
	if not FileAccess.file_exists(args[1]) or not _valid_day(args[4]):
		printerr("Expected a scratch state and a whole non-negative day within the state limit.")
		return 2
	var raw: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(args[1]))
	var state := StoryCampaignState.read(raw)
	if state == null:
		printerr("Invalid scratch StoryCampaignState.")
		return 1
	var context := Rules.Context.new(args[2], args[3], args[4].to_int())
	if args.size() == 6:
		return _show_metadata(catalog, state, context)
	return (
		_show_choices(catalog, state, context)
		if args.size() == 5
		else _choose(catalog, state, context, args[5], args[6])
	)


static func _valid_day(raw: String) -> bool:
	return (
		raw.length() <= str(StoryCampaignState.MAX_DAY).length()
		and raw.is_valid_int()
		and raw.to_int() >= 0
		and raw.to_int() <= StoryCampaignState.MAX_DAY
	)


static func _show_choices(
	catalog: StoryEventCatalog, state: StoryCampaignState, context: Rules.Context
) -> int:
	var offered: Dictionary[String, PackedStringArray] = {}
	for event_id in Rules.available(catalog, state, context):
		offered[event_id] = Rules.choices(catalog, state, context, event_id)
	print(JSON.stringify(offered))
	return 0


static func _show_metadata(
	catalog: StoryEventCatalog, state: StoryCampaignState, context: Rules.Context
) -> int:
	var offered: Array[Dictionary] = []
	for item in Rules.offers(catalog, state, context):
		var category := str(StoryEventCatalog.Category.keys()[item.category]).to_lower()
		var row := {
			"id": item.id,
			"category": category,
			"priority": item.priority,
			"choices": item.choices,
			"requires_attention": item.requires_attention,
		}
		if not item.title_key.is_empty():
			row["presentation"] = {
				"title_key": item.title_key,
				"body_key": item.body_key,
				"choice_labels": item.choice_labels,
			}
		offered.append(row)
	print(JSON.stringify(offered))
	return 0


static func _choose(
	catalog: StoryEventCatalog,
	state: StoryCampaignState,
	context: Rules.Context,
	event_id: String,
	choice_id: String
) -> int:
	var result := Rules.resolve(catalog, state, context, event_id, choice_id)
	if result.status != Rules.Status.ACCEPTED:
		printerr("Choice refused: " + str(Rules.Status.keys()[result.status]))
		return 1
	print(JSON.stringify(result.candidate.to_dict()))
	return 0
