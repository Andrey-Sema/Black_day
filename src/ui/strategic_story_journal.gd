extends Control
## A durable public decision journal reconstructed from recorded authored choices.
## It never resolves events, forecasts secret consequences, or changes a slot.

signal closed

const LOOK = preload("res://src/ui/strategic_map_look.gd")
const Layout = preload("res://src/ui/strategic_retinue_layout.gd")
const READOUT = preload("res://src/ui/strategic_map_readout.gd")
const ACTOR := StoryEventChapter.ACTOR
const TARGETS: Dictionary[String, String] = {
	"bruno": "Bruno",
	"reinhard": "Reinhard",
	"inhabitants": "Inhabitants",
	"company": "The company",
}
const OUTLOOKS: Dictionary[String, String] = {
	"trust": "Trust",
	"independence": "Independence",
	"care": "Care",
	"duty": "Duty",
	"hope": "Hope",
	"caution": "Caution",
	"gratitude": "Gratitude",
	"doubt": "Doubt",
	"respect": "Respect",
	"discipline": "Discipline",
	"openness": "Openness",
	"reserve": "Reserved attitude",
}

var _layout := Layout.new()
var _summary := Label.new()
var _scroll := ScrollContainer.new()
var _list := VBoxContainer.new()
var _close := Button.new()
var _book: StoryEventChapter


func _init() -> void:
	name = "StrategicStoryJournal"
	hide()
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_layout)
	_layout.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_layout.frame_limit = Vector2(840.0, 640.0)
	_layout.dim_background()
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	_layout.frame.add_child(body)
	LOOK.label(tr("Decision journal"), body, 27, LOOK.GOLD)
	LOOK.setup_label(_summary, body, 18, LOOK.SUBTLE)
	_scroll.custom_minimum_size.y = 64.0
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(_scroll)
	_list.add_theme_constant_override("separation", 9)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_list)
	LOOK.setup_button(_close, body, tr("Close"), true)
	_close.pressed.connect(_dismiss)


## Unknown IDs, invalid authored choices and another actor's choices are not public
## rows. Author order is a stable chapter order, deliberately not a made-up date.
static func recorded(state: StoryCampaignState, book: StoryEventChapter) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if state == null or book == null or not book.errors.is_empty() or book.catalog == null:
		return rows
	for id: String in state.choices():
		var entry := book.catalog.event(id)
		if entry == null or entry.actor != ACTOR:
			continue
		var choice: StoryEventCatalog.Choice = entry.choices.get(state.choice_for(id))
		if choice == null:
			continue
		var targets := PackedStringArray()
		for effect: StoryEventCatalog.Effect in choice.effects:
			if (
				effect.kind == StoryEventCatalog.Mutation.SET_RELATION
				and effect.actor == ACTOR
				and TARGETS.has(effect.target)
				and OUTLOOKS.has(effect.relation)
			):
				targets.append(effect.target)
		(
			rows
			. append(
				{
					"id": id,
					"order": entry.author_order,
					"title": entry.title_key,
					"answer": choice.label_key,
					"targets": targets,
				}
			)
		)
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["order"] < b["order"])
	return rows


func show_record(campaign: StrategicCampaign) -> bool:
	if (
		campaign == null
		or campaign.chapter == null
		or campaign.chapter.id != "road_to_reinhard"
		or campaign.snapshot == null
		or campaign.snapshot.story == null
	):
		return false
	if _book == null:
		_book = StoryEventChapter.load_default()
	if not _book.errors.is_empty():
		return false
	var state := campaign.snapshot.story
	var rows := recorded(state, _book)
	_summary.text = tr("Recorded decisions: %d · in chapter order") % rows.size()
	for child: Node in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_add_outlooks(state, rows)
	_add_latest_battle(campaign)
	if rows.is_empty():
		LOOK.label(tr("No road decisions have been recorded yet."), _list, 20, LOOK.INK)
	for row: Dictionary in rows:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", LOOK.panel(12.0))
		_list.add_child(card)
		var lines := VBoxContainer.new()
		card.add_child(lines)
		LOOK.label(_word(str(row["title"])), lines, 20, LOOK.GOLD)
		LOOK.label(_word(str(row["answer"])), lines, 18, LOOK.INK)
	_layout.use_art()
	_scroll.scroll_vertical = 0
	show()
	_close.grab_focus()
	return true


func _add_latest_battle(campaign: StrategicCampaign) -> void:
	var record := StrategicBattleOutcome.last_settled(campaign)
	if record.is_empty():
		return
	LOOK.label(tr("Last verified battle (historical)"), _list, 22, LOOK.GOLD)
	var result := (
		tr("Retreat completed") if DataConvert.to_bool(record["retreated"]) else tr("Victory")
	)
	var mission := READOUT.new().mission_name(campaign, str(record["mission"]))
	var finance: Dictionary = record["finance"]
	var people: Dictionary = record["people"]
	LOOK.label("%s · %s" % [mission, result], _list, 19, LOOK.INK)
	LOOK.label(
		(
			tr("Gold returned: %d · powder returned: %d")
			% [finance["gold_return"], finance["powder_return"]]
		),
		_list,
		18,
		LOOK.INK
	)
	LOOK.label(
		(
			tr("Deployed people returned: %d · recovering: %d · lost: %d")
			% [people["returned"], people["recovering"], people["lost"]]
		),
		_list,
		18,
		LOOK.INK
	)


func _add_outlooks(state: StoryCampaignState, rows: Array[Dictionary]) -> void:
	var targets: Dictionary[String, bool] = {}
	for row: Dictionary in rows:
		for target: String in row["targets"] as PackedStringArray:
			targets[target] = true
	var lines := PackedStringArray()
	for target: String in TARGETS:
		if not targets.has(target):
			continue
		var attitude := state.relation(ACTOR, target)
		if OUTLOOKS.has(attitude):
			lines.append("%s: %s" % [tr(TARGETS[target]), tr(OUTLOOKS[attitude])])
	if lines.is_empty():
		return
	LOOK.label(tr("Ferdinand's current outlook"), _list, 22, LOOK.GOLD)
	LOOK.label("\n".join(lines), _list, 19, LOOK.INK)
	LOOK.label(tr("These are his attitudes, not others' promises."), _list, 17, LOOK.SUBTLE)


func _word(key: String) -> String:
	var translated := tr(key)
	return _book.english.get(key, key) if translated == key else translated


func _dismiss() -> void:
	if visible:
		hide()
		closed.emit()
