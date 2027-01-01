class_name StrategicBasePanel
extends PanelContainer
## Read-only authored base, quote and roster readback. Clicking the priced
## action emits an intent; only the campaign can debit stock or train/recruit.

signal training_requested(squad_id: int)
signal recruit_requested
signal dismissed
signal rename_requested(squad_id: int, name_text: String)

const Layout = preload("res://src/ui/strategic_retinue_layout.gd")
const TWO_COLUMN_WIDTH := 940.0

var _layout := Layout.new()
var _back := Button.new()
var _title: Label
var _status := Label.new()
var _stocks := Label.new()
var _body := VBoxContainer.new()
var _briefing := VBoxContainer.new()
var _list := GridContainer.new()
var _actions := HFlowContainer.new()
var _scroll := ScrollContainer.new()
var _train_buttons: Dictionary[int, Button] = {}
var _recruit_button: Button


func _init() -> void:
	hide()
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	add_child(_layout)
	_layout.dim_background()
	_layout.fitted.connect(_fit)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_layout.frame.add_child(box)
	_title = Layout.heading(box, "Retinue base", 26, "army_player")
	var stores := HBoxContainer.new()
	stores.add_theme_constant_override("separation", 6)
	stores.add_child(Layout.emblem("treasury", 24.0))
	stores.add_child(_stocks)
	StrategicRetinuePanel._wrap(_stocks)
	_stocks.add_theme_color_override("font_color", UiTheme.GOLD)
	box.add_child(stores)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(_scroll)
	_body.size_flags_horizontal = SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 6)
	_scroll.add_child(_body)
	var plate := PanelContainer.new()
	plate.add_theme_stylebox_override("panel", UiTheme.panel_style(8.0, 0.98, false))
	_body.add_child(plate)
	plate.add_child(_briefing)
	_briefing.add_theme_constant_override("separation", 3)
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_theme_constant_override("h_separation", 8)
	_list.add_theme_constant_override("v_separation", 6)
	_body.add_child(_list)
	StrategicRetinuePanel._wrap(_status)
	_status.add_theme_color_override("font_color", UiTheme.GOLD)
	box.add_child(_status)
	_status.hide()
	_actions.add_theme_constant_override("h_separation", 8)
	box.add_child(_actions)
	StrategicRetinuePanel._button(_actions, _back, "Back to strategic map", _dismiss)


func _fit(extent: Vector2) -> void:
	_list.columns = 2 if extent.x >= TWO_COLUMN_WIDTH else 1


func offer(value: Dictionary, campaign: StrategicCampaign) -> void:
	_clear(_briefing)
	_clear(_list)
	_train_buttons.clear()
	if is_instance_valid(_recruit_button):
		_actions.remove_child(_recruit_button)
		_recruit_button.queue_free()
	_recruit_button = null
	_status.text = ""
	_status.hide()
	_back.disabled = false
	var node := str(value.get("node", ""))
	StrategicRetinuePanel._label(_briefing, tr(campaign.chapter.place(node)), 20)
	var training_available := DataConvert.to_bool(value.get("training_available", false))
	_title.text = "Retinue base" if training_available else "Retinue reinforcements"
	_stocks.text = tr("Treasury: %d gold") % value.get("gold_available", 0)
	if training_available:
		_stocks.text = (
			tr("Treasury: %d gold · available equipment: %d")
			% [value.get("gold_available", 0), value.get("equipment_available", 0)]
		)
		_training_location(value)
	var quotes := value.get("training_quotes", []) as Array
	for row: Dictionary in value.get("roster", []) as Array:
		_add_squad(row, quotes if training_available else [], value, campaign.chapter.db)
	if training_available and _train_buttons.is_empty():
		StrategicRetinuePanel._label(_briefing, "No squad matches this training branch yet.", 16)
	_recruit(value.get("recruit_quote", {}) as Dictionary)
	_scroll.scroll_vertical = 0
	_layout.use_art()
	show()
	_back.grab_focus()


func _add_squad(row: Dictionary, quotes: Array, value: Dictionary, db: GameDB) -> void:
	var card := PanelContainer.new()
	card.size_flags_horizontal = SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UiTheme.panel_style(6.0, 0.96, false))
	_list.add_child(card)
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", 3)
	card.add_child(block)
	var identity := HBoxContainer.new()
	block.add_child(identity)
	identity.add_child(Layout.squad_icon(row, db))
	StrategicRetinuePanel._label(identity, StrategicRetinueText.squad(row, db), 16)
	var actions := HFlowContainer.new()
	block.add_child(actions)
	var id := DataConvert.to_int(row["id"])
	var editor := StrategicRetinueName.new()
	block.add_child(editor)
	editor.place_edit_button(actions)
	editor.bind(
		id, str(row.get("name", "")), not (value.get("active", {}) as Dictionary).is_empty()
	)
	editor.requested.connect(rename_requested.emit)
	for quote: Dictionary in quotes:
		if DataConvert.to_int(quote.get("squad", 0)) == id and quote.get("from") == row["kind"]:
			_training(actions, block, id, quote)
			break


static func _clear(parent: Container) -> void:
	for child: Node in parent.get_children():
		parent.remove_child(child)
		child.queue_free()


func _training_location(value: Dictionary) -> void:
	var building := str(value.get("building", ""))
	StrategicRetinuePanel._label(
		_briefing, tr(str(BuildingPopup.TITLES.get(building, building))), 18
	)
	StrategicRetinuePanel._label(
		_briefing,
		"Experimental one-building training branch; prices and location are provisional.",
		18
	)
	var from_kind := str(value.get("from", ""))
	var to_kind := str(value.get("to", ""))
	if not from_kind.is_empty() and not to_kind.is_empty():
		StrategicRetinuePanel._label(
			_briefing,
			"%s → %s" % [UiText.unit(StringName(from_kind)), UiText.unit(StringName(to_kind))],
			22
		)
		StrategicRetinuePanel._label(
			_briefing,
			(
				tr("Training: %d days · minimum XP: %d")
				% [value.get("training_days", 0), value.get("min_xp", 0)]
			),
			18
		)
	var active := value.get("active", {}) as Dictionary
	if not active.is_empty():
		StrategicRetinuePanel._label(
			_briefing,
			(
				tr("Squad #%d is training until day %d: %s → %s")
				% [
					active["squad"],
					active["due"],
					UiText.unit(StringName(str(active["from"]))),
					UiText.unit(StringName(str(active["to"])))
				]
			),
			22
		)
		StrategicRetinuePanel._label(
			_briefing, "Advance the calendar on the strategic map to complete training.", 18
		)


func _training(actions: Container, block: Container, id: int, quote: Dictionary) -> void:
	var caption := (
		tr("Start training: %d gold + %d equipment")
		% [quote.get("gold", 0), quote.get("equipment", 0)]
	)
	var button := Button.new()
	button.disabled = not DataConvert.to_bool(quote.get("ok", false))
	StrategicRetinuePanel._button(
		actions, button, caption, func() -> void: training_requested.emit(id)
	)
	UiTheme.primary(button)
	_train_buttons[id] = button
	if button.disabled:
		StrategicRetinuePanel._label(block, _problem(str(quote.get("problem", ""))), 17)


func _recruit(quote: Dictionary) -> void:
	if quote.is_empty():
		return
	_recruit_button = Button.new()
	var caption := (
		tr("Recruit %s · %d people · %d gold")
		% [
			UiText.unit(StringName(str(quote.get("to", "")))),
			quote.get("men", 0),
			quote.get("gold", 0)
		]
	)
	StrategicRetinuePanel._button(
		_actions, _recruit_button, caption, func() -> void: recruit_requested.emit()
	)
	_actions.move_child(_recruit_button, 0)
	UiTheme.primary(_recruit_button)
	_recruit_button.disabled = not DataConvert.to_bool(quote.get("ok", false))
	if _recruit_button.disabled:
		refused(str(quote.get("problem", "")))


func refused(problem: String) -> void:
	_status.text = _problem(problem)
	_status.show()


func _dismiss() -> void:
	hide()
	dismissed.emit()


func _problem(code: String) -> String:
	const REASONS := {
		"base_unavailable": "The training building is not available at this location.",
		"base_busy": "The training building is already occupied.",
		"base_wrong_unit": "This squad does not match the training branch.",
		"base_not_ready": "No fit soldiers in this squad.",
		"base_experience": "This squad needs more experience.",
		"base_gold": "Not enough treasury gold.",
		"base_equipment": "No equipment kit is available in this base's stock.",
		"base_full": "No vacant retinue slot.",
	}
	return tr(
		str(REASONS.get(code, "The base action was refused. Your strategic save has not changed."))
	)
