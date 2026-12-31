class_name StrategicBasePanel
extends PanelContainer
## Read-only authored base, quote and roster readback. Clicking the priced
## action emits an intent; only the campaign can debit stock or train/recruit.

signal training_requested(squad_id: int)
signal recruit_requested
signal dismissed
signal rename_requested(squad_id: int, name_text: String)

var _back := Button.new()
var _title: Label
var _status := Label.new()
var _list := VBoxContainer.new()
var _scroll := ScrollContainer.new()
var _train_buttons: Dictionary[int, Button] = {}
var _recruit_button: Button


func _init() -> void:
	hide()
	add_theme_stylebox_override("panel", UiTheme.panel_style(16.0, 0.99, true, 2))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	add_child(box)
	_title = StrategicRetinuePanel._label(box, "Retinue base", 28)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(_scroll)
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 12)
	_scroll.add_child(_list)
	StrategicRetinuePanel._wrap(_status)
	_status.add_theme_color_override("font_color", Color("e9c47c"))
	box.add_child(_status)
	StrategicRetinuePanel._button(box, _back, "Back to strategic map", _dismiss)


func offer(value: Dictionary, campaign: StrategicCampaign) -> void:
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_train_buttons.clear()
	_recruit_button = null
	_status.text = ""
	_back.disabled = false
	var node := str(value.get("node", ""))
	StrategicRetinuePanel._label(_list, tr(campaign.chapter.place(node)), 24)
	var training_available := DataConvert.to_bool(value.get("training_available", false))
	_title.text = "Retinue base" if training_available else "Retinue reinforcements"
	if training_available:
		_training_location(value)
	else:
		StrategicRetinuePanel._label(
			_list, tr("Treasury: %d gold") % value.get("gold_available", 0), 18
		)
	var roster := value.get("roster", []) as Array
	var quotes := value.get("training_quotes", []) as Array
	for row: Dictionary in roster:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UiTheme.panel_style(10.0, 0.92, false, 1))
		_list.add_child(card)
		var block := VBoxContainer.new()
		card.add_child(block)
		StrategicRetinuePanel._label(
			block, StrategicRetinueText.squad(row, campaign.chapter.db), 18
		)
		var id := DataConvert.to_int(row["id"])
		var editor := StrategicRetinueName.new()
		block.add_child(editor)
		editor.bind(
			id, str(row.get("name", "")), not (value.get("active", {}) as Dictionary).is_empty()
		)
		editor.requested.connect(rename_requested.emit)
		for quote: Dictionary in quotes:
			if (
				training_available
				and (
					DataConvert.to_int(quote.get("squad", 0)) == id
					and quote.get("from") == row["kind"]
				)
			):
				_training(block, id, quote)
				break
	if training_available and _train_buttons.is_empty():
		StrategicRetinuePanel._label(_list, "No squad matches this training branch yet.", 18)
	_recruit(value.get("recruit_quote", {}) as Dictionary)
	_scroll.scroll_vertical = 0
	show()
	_back.grab_focus()


func _training_location(value: Dictionary) -> void:
	var building := str(value.get("building", ""))
	StrategicRetinuePanel._label(_list, tr(str(BuildingPopup.TITLES.get(building, building))), 22)
	StrategicRetinuePanel._label(
		_list, "Experimental one-building training branch; prices and location are provisional.", 18
	)
	StrategicRetinuePanel._label(
		_list,
		(
			tr("Treasury: %d gold · available equipment: %d")
			% [value.get("gold_available", 0), value.get("equipment_available", 0)]
		),
		18
	)
	var from_kind := str(value.get("from", ""))
	var to_kind := str(value.get("to", ""))
	if not from_kind.is_empty() and not to_kind.is_empty():
		StrategicRetinuePanel._label(
			_list,
			"%s → %s" % [UiText.unit(StringName(from_kind)), UiText.unit(StringName(to_kind))],
			22
		)
		StrategicRetinuePanel._label(
			_list,
			(
				tr("Training: %d days · minimum XP: %d")
				% [value.get("training_days", 0), value.get("min_xp", 0)]
			),
			18
		)
	var active := value.get("active", {}) as Dictionary
	if not active.is_empty():
		StrategicRetinuePanel._label(
			_list,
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
			_list, "Advance the calendar on the strategic map to complete training.", 18
		)


func _training(block: Container, id: int, quote: Dictionary) -> void:
	var caption := (
		tr("Start training: %d gold + %d equipment")
		% [quote.get("gold", 0), quote.get("equipment", 0)]
	)
	var button := Button.new()
	button.disabled = not DataConvert.to_bool(quote.get("ok", false))
	StrategicRetinuePanel._button(
		block, button, caption, func() -> void: training_requested.emit(id)
	)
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
		_list, _recruit_button, caption, func() -> void: recruit_requested.emit()
	)
	_recruit_button.disabled = not DataConvert.to_bool(quote.get("ok", false))
	if _recruit_button.disabled:
		StrategicRetinuePanel._label(_list, _problem(str(quote.get("problem", ""))), 17)


func refused(problem: String) -> void:
	_status.text = _problem(problem)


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
