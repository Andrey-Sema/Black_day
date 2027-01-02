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
var _briefing_plate := PanelContainer.new()
var _training_art := Layout.adornment("retinue_training", Vector2(220.0, 110.0))
var _training_toggle := Button.new()
var _list := GridContainer.new()
var _actions := HFlowContainer.new()
var _scroll := ScrollContainer.new()
var _card_rows: Array[BoxContainer] = []
var _card_actions: Array[HFlowContainer] = []
var _card_identities: Array[Label] = []
var _train_buttons: Dictionary[int, Button] = {}
var _recruit_button: Button
var _extent := Vector2.ZERO
var _compact := false
var _training_available := false
var _show_training := false
var _roster_scroll := 0
var _page_revision := 0


func _init() -> void:
	hide()
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	add_child(_layout)
	_layout.frame_limit = Vector2(1420.0, 900.0)
	_layout.max_enlargement = 5.5
	_layout.dim_background()
	_layout.fitted.connect(_fit)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_layout.frame.add_child(box)
	var extras := HBoxContainer.new()
	StrategicRetinuePanel._button(
		extras, _training_toggle, "Training details", _switch_training_page
	)
	_training_toggle.hide()
	_title = Layout.heading(box, "Retinue base", 26, "army_player", null, extras)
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
	_briefing_plate.add_theme_stylebox_override("panel", UiTheme.panel_style(6.0, 0.98, false))
	_body.add_child(_briefing_plate)
	var training_row := HBoxContainer.new()
	training_row.add_theme_constant_override("separation", 8)
	_briefing_plate.add_child(training_row)
	training_row.add_child(_briefing)
	_briefing.size_flags_horizontal = SIZE_EXPAND_FILL
	training_row.add_child(_training_art)
	_briefing.add_theme_constant_override("separation", 3)
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_theme_constant_override("h_separation", 8)
	_list.add_theme_constant_override("v_separation", 4)
	_body.add_child(_list)
	StrategicRetinuePanel._wrap(_status)
	_status.add_theme_color_override("font_color", UiTheme.GOLD)
	box.add_child(_status)
	_status.hide()
	_actions.add_theme_constant_override("h_separation", 8)
	box.add_child(_actions)
	StrategicRetinuePanel._button(_actions, _back, "Back to strategic map", _dismiss)


func _fit(extent: Vector2) -> void:
	_extent = extent
	_compact = extent.y < 490.0 or extent.x < 520.0
	_title.add_theme_font_size_override("font_size", 20 if extent.x < 520.0 else 26)
	_training_art.visible = (
		_training_available
		and not _compact
		and extent.x >= 1100.0
		and extent.y >= 650.0
		and _training_art.texture != null
	)
	_refresh_page()
	_list.columns = 2 if extent.x >= TWO_COLUMN_WIDTH else 1
	var cell_width := (extent.x - 40.0 - (_list.columns - 1) * 8.0) / _list.columns
	for i in _card_rows.size():
		Layout.compact_squad_row(
			_card_rows[i], _card_actions[i], cell_width, _card_identities[i], _compact
		)
	if is_instance_valid(_recruit_button):
		var wrap := extent.x < 520.0
		_recruit_button.autowrap_mode = (
			TextServer.AUTOWRAP_WORD_SMART if wrap else TextServer.AUTOWRAP_OFF
		)
		_recruit_button.custom_minimum_size.x = maxf(100.0, extent.x - 40.0) if wrap else 0.0
		_recruit_button.size_flags_horizontal = SIZE_EXPAND_FILL if wrap else SIZE_FILL


func _refresh_page() -> void:
	var tabs := _compact and _training_available
	_training_toggle.visible = tabs
	_training_toggle.text = "Squads" if _show_training else "Training details"
	_briefing_plate.visible = not tabs or _show_training
	_list.visible = not tabs or not _show_training


func _switch_training_page() -> void:
	if not _compact or not _training_available:
		return
	_page_revision += 1
	if not _show_training:
		_roster_scroll = _scroll.scroll_vertical
	_show_training = not _show_training
	_refresh_page()
	_scroll.scroll_vertical = 0
	if not _show_training:
		_restore_roster_scroll(_page_revision)


func _restore_roster_scroll(revision: int) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if revision == _page_revision and _compact and not _show_training:
		_scroll.scroll_vertical = _roster_scroll


func offer(value: Dictionary, campaign: StrategicCampaign) -> void:
	_clear(_briefing)
	_clear(_list)
	_card_rows.clear()
	_card_actions.clear()
	_card_identities.clear()
	_page_revision += 1
	_train_buttons.clear()
	if is_instance_valid(_recruit_button):
		_actions.remove_child(_recruit_button)
		_recruit_button.queue_free()
	_recruit_button = null
	_status.text = ""
	_status.hide()
	_back.disabled = false
	_roster_scroll = 0
	var node := str(value.get("node", ""))
	StrategicRetinuePanel._label(_briefing, tr(campaign.chapter.place(node)), 18)
	_training_available = DataConvert.to_bool(value.get("training_available", false))
	_show_training = _training_available and not (value.get("active", {}) as Dictionary).is_empty()
	_title.text = "Retinue base" if _training_available else "Retinue reinforcements"
	_stocks.text = tr("Treasury: %d gold") % value.get("gold_available", 0)
	if _training_available:
		_stocks.text = (
			tr("Treasury: %d gold · available equipment: %d")
			% [value.get("gold_available", 0), value.get("equipment_available", 0)]
		)
		_training_location(value)
	var quotes := value.get("training_quotes", []) as Array
	for row: Dictionary in value.get("roster", []) as Array:
		_add_squad(row, quotes if _training_available else [], value, campaign.chapter.db)
	if _training_available and _train_buttons.is_empty():
		StrategicRetinuePanel._label(_briefing, "No squad matches this training branch yet.", 16)
	_recruit(value.get("recruit_quote", {}) as Dictionary)
	if _extent != Vector2.ZERO:
		_fit(_extent)
	_scroll.scroll_vertical = 0
	_layout.use_art()
	show()
	_back.grab_focus()


func _add_squad(row: Dictionary, quotes: Array, value: Dictionary, db: GameDB) -> void:
	var card := PanelContainer.new()
	card.size_flags_horizontal = SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UiTheme.panel_style(4.0, 0.96, false))
	_list.add_child(card)
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", 3)
	card.add_child(block)
	var row_layout := BoxContainer.new()
	row_layout.vertical = true
	row_layout.add_theme_constant_override("separation", 6)
	block.add_child(row_layout)
	_card_rows.append(row_layout)
	var identity := HBoxContainer.new()
	identity.size_flags_horizontal = SIZE_EXPAND_FILL
	row_layout.add_child(identity)
	identity.add_child(Layout.squad_icon(row, db, 36.0))
	_card_identities.append(
		StrategicRetinuePanel._label(identity, StrategicRetinueText.squad(row, db), 16)
	)
	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 6)
	row_layout.add_child(actions)
	_card_actions.append(actions)
	var id := DataConvert.to_int(row["id"])
	var editor := StrategicRetinueName.new()
	block.add_child(editor)
	editor.place_edit_button(actions)
	editor.edit.text = "Rename"
	editor.edit.tooltip_text = tr("Rename squad")
	editor.edit.accessibility_name = tr("Rename squad")
	editor.edit.add_theme_font_size_override("font_size", 16)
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
	var overview := PackedStringArray([tr(str(BuildingPopup.TITLES.get(building, building)))])
	var from_kind := str(value.get("from", ""))
	var to_kind := str(value.get("to", ""))
	if not from_kind.is_empty() and not to_kind.is_empty():
		overview.append(
			"%s → %s" % [UiText.unit(StringName(from_kind)), UiText.unit(StringName(to_kind))]
		)
	overview.append(
		(
			tr("Training: %d days · minimum XP: %d")
			% [value.get("training_days", 0), value.get("min_xp", 0)]
		)
	)
	StrategicRetinuePanel._label(_briefing, " · ".join(overview), 16)
	StrategicRetinuePanel._label(
		_briefing,
		"Experimental one-building training branch; prices and location are provisional.",
		16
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
			18
		)
		StrategicRetinuePanel._label(
			_briefing, "Advance the calendar on the strategic map to complete training.", 16
		)


func _training(actions: Container, block: Container, id: int, quote: Dictionary) -> void:
	var caption := (
		tr("Start training: %d gold + %d equipment")
		% [quote.get("gold", 0), quote.get("equipment", 0)]
	)
	var button := Button.new()
	button.disabled = not DataConvert.to_bool(quote.get("ok", false))
	button.tooltip_text = caption
	button.accessibility_name = caption
	var compact_caption := (
		tr("Train: %d gold + %d kits") % [quote.get("gold", 0), quote.get("equipment", 0)]
	)
	StrategicRetinuePanel._button(
		actions, button, compact_caption, func() -> void: training_requested.emit(id)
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
