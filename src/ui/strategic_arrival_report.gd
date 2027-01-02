class_name StrategicArrivalReport
extends Control
## A recap of the committed public state, not another ending or a new campaign.
## The live roster/calendar may have changed since arrival. Never infer lifetime
## casualties from evacuation/current numbers or count distinct verdict flags as battles.

signal dismissed(destination: String)

const LOOK = preload("res://src/ui/strategic_map_look.gd")
const Layout = preload("res://src/ui/strategic_retinue_layout.gd")
const READOUT = preload("res://src/ui/strategic_map_readout.gd")
const JOURNAL = preload("res://src/ui/strategic_story_journal.gd")
const ENDING_LABELS: Dictionary[String, String] = {
	"held": "Defense held",
	"evacuated": "Evacuated",
	"won": "Victory",
	"lost": "Defeat",
}

var _layout := Layout.new()
var _title := Label.new()
var _scroll := ScrollContainer.new()
var _list := VBoxContainer.new()
var _actions := BoxContainer.new()
var _base := Button.new()
var _map := Button.new()
var _menu := Button.new()
var _art: TextureRect
var _projection: float = 1.0
var _book: StoryEventChapter


func _init() -> void:
	name = "StrategicArrivalReport"
	hide()
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_layout)
	_layout.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_layout.frame_limit = Vector2(940.0, 700.0)
	_layout.dim_background()
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	_layout.frame.add_child(body)
	LOOK.setup_label(_title, body, 27, LOOK.GOLD)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size.y = 56.0
	body.add_child(_scroll)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	_scroll.add_child(_list)
	_actions.vertical = true
	_actions.add_theme_constant_override("separation", 6)
	body.add_child(_actions)
	LOOK.setup_button(_base, _actions, tr("Open retinue base"), true)
	LOOK.setup_button(_map, _actions, tr("Return to current map"), false)
	LOOK.setup_button(_menu, _actions, tr("Back to main menu"), false)
	for button: Button in [_base, _map, _menu]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_base.pressed.connect(_dismiss.bind("base"))
	_map.pressed.connect(_dismiss.bind("map"))
	_menu.pressed.connect(_dismiss.bind("menu"))
	_layout.fitted.connect(_fit)


## A real evacuated opening and a recorded council + final authored response
## are necessary. An empty offer list alone can mean a damaged event catalog.
static func eligible(campaign: StrategicCampaign, book: StoryEventChapter) -> bool:
	if (
		campaign == null
		or campaign.chapter == null
		or campaign.chapter.id != "road_to_reinhard"
		or campaign.snapshot == null
		or campaign.snapshot.evacuation == null
		or campaign.snapshot.story == null
		or campaign.snapshot.estate == null
		or not campaign.at_goal()
		or book == null
		or not book.errors.is_empty()
		or book.catalog == null
	):
		return false
	var ids := PackedStringArray()
	for row: Dictionary in JOURNAL.recorded(campaign.snapshot.story, book):
		ids.append(str(row["id"]))
	return (
		"reinhard_council" in ids
		and (("reinhard_open" in ids) != ("reinhard_reserved" in ids))
		and campaign.story_offers().is_empty()
	)


## Authored mission order is not a chronology. Each row is a set of recorded
## flags: a live-road mission may recur, and earlier native receipts aren't kept.
static func verdicts(campaign: StrategicCampaign) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var story := campaign.snapshot.story
	for mission: String in campaign.chapter.db.story.prologue:
		var endings := PackedStringArray()
		for ending: String in StoryOperationResult.ENDINGS:
			if story.fact(StrategicChapter.outcome_fact(mission, ending)):
				endings.append(ending)
		if not endings.is_empty():
			rows.append({"mission": mission, "endings": endings})
	return rows


static func record(campaign: StrategicCampaign, book: StoryEventChapter) -> Dictionary:
	if not eligible(campaign, book):
		return {}
	var snapshot := campaign.snapshot
	var roster: StrategicArmyRoster = snapshot.estate.rosters.get(campaign.chapter.army)
	if roster == null:
		return {}
	var squads := roster.squads()
	var fit := 0
	var wounded := 0
	for squad: Dictionary in squads:
		fit += DataConvert.to_int(squad["fit"])
		wounded += (squad["wounded"] as Array).size()
	var base := campaign.base_offer()
	return {
		"minute": snapshot.turn.minute(),
		"day": snapshot.turn.day(),
		"clock": READOUT.new().clock(campaign, 0.0),
		"squads": squads.size(),
		"fit": fit,
		"wounded": wounded,
		"gold": campaign.gold(),
		"powder": campaign.carried_powder(),
		"evacuated": snapshot.evacuation.people,
		"civilians": snapshot.evacuation.civilians,
		"verdicts": verdicts(campaign),
		"latest": StrategicBattleOutcome.last_settled(campaign),
		"choices": JOURNAL.recorded(snapshot.story, book),
		"base": DataConvert.to_bool(base.get("available", false)),
	}


func show_record(campaign: StrategicCampaign, book: StoryEventChapter) -> bool:
	var data := record(campaign, book)
	if data.is_empty():
		return false
	_book = book
	for child: Node in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_title.text = tr("Arrival at Reinhard")
	_heading("Current state at the destination")
	LOOK.label(str(data["clock"]), _list, 18, LOOK.SUBTLE)
	LOOK.label(
		(
			tr("Squads: %d · fit soldiers: %d · wounded: %d")
			% [data["squads"], data["fit"], data["wounded"]]
		),
		_list,
		22,
		LOOK.INK
	)
	LOOK.label(
		tr("Treasury: %d gold · carried powder: %d") % [data["gold"], data["powder"]],
		_list,
		21,
		LOOK.GOLD
	)
	LOOK.label(
		tr("These figures are current, not a reconstruction of the arrival moment."),
		_list,
		17,
		LOOK.SUBTLE
	)
	_add_art()
	_heading("Opening evacuation (historical)")
	LOOK.label(
		tr("Evacuated people: %d, including %d civilians") % [data["evacuated"], data["civilians"]],
		_list,
		18,
		LOOK.INK
	)
	LOOK.label(
		tr(
			"The opening and current groups are different records; total losses are not calculated."
		),
		_list,
		17,
		LOOK.SUBTLE
	)
	var verdict_rows: Array[Dictionary] = data["verdicts"]
	var latest: Dictionary = data["latest"]
	var choice_rows: Array[Dictionary] = data["choices"]
	_add_verdicts(campaign, verdict_rows)
	_add_latest(campaign, latest)
	_add_choices(choice_rows)
	_base.visible = DataConvert.to_bool(data["base"])
	_layout.use_art()
	_scroll.scroll_vertical = 0
	show()
	_fit(_layout.frame.size)
	if is_inside_tree():
		_map.grab_focus()
	return true


func _heading(key: String) -> void:
	LOOK.label(tr(key), _list, 22, LOOK.GOLD)


func _add_art() -> void:
	_art = TextureRect.new()
	_art.texture = LOOK.texture(LOOK.ART + "ui_story_reinhard.webp")
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art.visible = _art.texture != null
	_list.add_child(_art)


func _add_verdicts(campaign: StrategicCampaign, rows: Array[Dictionary]) -> void:
	_heading("Recorded mission verdicts")
	LOOK.label(
		tr("In chapter order; not a chronological battle log or a count of encounters."),
		_list,
		17,
		LOOK.SUBTLE
	)
	if rows.is_empty():
		LOOK.label(tr("No mission verdicts recorded."), _list, 18, LOOK.INK)
	for row: Dictionary in rows:
		var labels := PackedStringArray()
		for ending: String in row["endings"] as PackedStringArray:
			labels.append(tr(ENDING_LABELS[ending]))
		LOOK.label(
			(
				"%s · %s"
				% [READOUT.new().mission_name(campaign, str(row["mission"])), ", ".join(labels)]
			),
			_list,
			19,
			LOOK.INK
		)


func _add_latest(campaign: StrategicCampaign, latest: Dictionary) -> void:
	_heading("Last verified battle (historical)")
	if latest.is_empty():
		LOOK.label(tr("No detailed verified result is retained."), _list, 18, LOOK.INK)
		return
	var name := READOUT.new().mission_name(campaign, str(latest["mission"]))
	var result := (
		tr("Retreat completed") if DataConvert.to_bool(latest["retreated"]) else tr("Victory")
	)
	LOOK.label("%s · %s" % [name, result], _list, 20, LOOK.INK)
	var finance: Dictionary = latest["finance"]
	var people: Dictionary = latest["people"]
	LOOK.label(
		(
			tr("Gold returned: %d · powder returned: %d")
			% [finance["gold_return"], finance["powder_return"]]
		),
		_list,
		19,
		LOOK.INK
	)
	LOOK.label(
		(
			tr("Returned from deployment: %d (recovering: %d) · lost: %d")
			% [people["returned"], people["recovering"], people["lost"]]
		),
		_list,
		19,
		LOOK.INK
	)
	LOOK.label(tr("Only this battle, not cumulative casualties."), _list, 17, LOOK.SUBTLE)


func _add_choices(rows: Array[Dictionary]) -> void:
	LOOK.label(tr("Recorded decisions: %d · in chapter order") % rows.size(), _list, 22, LOOK.GOLD)
	for row: Dictionary in rows:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", LOOK.panel(12.0))
		_list.add_child(card)
		var body := VBoxContainer.new()
		card.add_child(body)
		LOOK.label(_word(str(row["title"])), body, 19, LOOK.GOLD)
		LOOK.label(_word(str(row["answer"])), body, 18, LOOK.INK)


func _word(key: String) -> String:
	var translated := tr(key)
	return _book.english.get(key, key) if translated == key else translated


func _fit(extent: Vector2) -> void:
	var pixels := LOOK.window_transform(self).get_scale().abs()
	var gain := clampf(1.0 / maxf(0.2, minf(pixels.x, pixels.y)), 1.0, Layout.MAX_ENLARGEMENT)
	_projection = minf(1.0, pixels.y * gain)
	_actions.vertical = extent.x * _projection < 650.0
	LOOK.resize_controls(self, _projection, 44)
	if is_instance_valid(_art):
		_art.custom_minimum_size.y = minf(180.0, extent.y * 0.23)


func _dismiss(destination: String = "map") -> void:
	if visible:
		hide()
		dismissed.emit(destination)
