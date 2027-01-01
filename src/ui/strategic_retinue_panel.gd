class_name StrategicRetinuePanel
extends PanelContainer
## One explicit preparation transaction, before native admission. Readback is an
## offer from StrategicCampaign; this node has no campaign/save ownership.

signal requested(
	deployed: PackedInt32Array, reserved: PackedInt32Array, gold: int, powder: int, source: String
)
signal dismissed
signal rename_requested(squad_id: int, name_text: String)

const Layout = preload("res://src/ui/strategic_retinue_layout.gd")
const TWO_COLUMN_WIDTH := 900.0

const UNASSIGNED := 0
const DEPLOY := 1
const RESERVE := 2

var _offer: Dictionary = {}
var _rows: Dictionary[int, Dictionary] = {}
var _choices: Dictionary[int, OptionButton] = {}
var _names: Dictionary[int, StrategicRetinueName] = {}
var _layout := Layout.new()
var _body := VBoxContainer.new()
var _list := GridContainer.new()
var _resources := HFlowContainer.new()
var _cards: Dictionary[int, PanelContainer] = {}
var _risk := Label.new()
var _limits := Label.new()
var _notice := Label.new()
var _gold := SpinBox.new()
var _powder := SpinBox.new()
var _source := OptionButton.new()
var _source_info := Label.new()
var _confirm := Button.new()
var _back := Button.new()
var _scroll := ScrollContainer.new()
var _refreshing: bool = false


func _init() -> void:
	hide()
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	add_child(_layout)
	_layout.dim_background()
	_layout.fitted.connect(_fit)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 6)
	_layout.frame.add_child(page)
	Layout.heading(page, "Prepare the retinue", 26, "army_player")
	_build_scroll(page)
	_build_footer(page)


func _build_scroll(page: VBoxContainer) -> void:
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	page.add_child(_scroll)
	_body.size_flags_horizontal = SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 6)
	_scroll.add_child(_body)
	_resources.add_theme_constant_override("h_separation", 12)
	_resources.add_theme_constant_override("v_separation", 6)
	_body.add_child(_resources)
	_amount("Siege gold", _gold, "treasury")
	_source.add_item("Carried powder")
	_source.set_item_metadata(0, "carried")
	_source.add_item("Local stock")
	_source.set_item_metadata(1, "site")
	_source.custom_minimum_size = Vector2(190.0, Layout.TOUCH_HEIGHT)
	_source.size_flags_horizontal = SIZE_EXPAND_FILL
	_source.accessibility_name = tr("Powder source")
	var source_field := _field("Powder source", "powder")
	source_field.add_child(_source)
	_amount("Powder for battle", _powder, "")
	_source_info.add_theme_color_override("font_color", UiTheme.MUTED)
	_wrap(_source_info)
	_body.add_child(_source_info)
	Layout.heading(_body, "Choose squads", 18)
	_list.add_theme_constant_override("h_separation", 8)
	_list.add_theme_constant_override("v_separation", 6)
	_body.add_child(_list)
	_source.item_selected.connect(func(_index: int) -> void: _refresh_amounts())


func _build_footer(page: VBoxContainer) -> void:
	var strip := PanelContainer.new()
	strip.add_theme_stylebox_override("panel", UiTheme.panel_style(7.0, 0.98, false))
	page.add_child(strip)
	var summary := VBoxContainer.new()
	summary.add_theme_constant_override("separation", 2)
	strip.add_child(summary)
	summary.add_child(_limits)
	var risk_row := HBoxContainer.new()
	risk_row.add_theme_constant_override("separation", 4)
	summary.add_child(risk_row)
	risk_row.add_child(Layout.emblem("risk", 20.0))
	risk_row.add_child(_risk)
	summary.add_child(_notice)
	for label: Label in [_limits, _risk, _notice]:
		_wrap(label)
		label.add_theme_font_size_override("font_size", 16)
	_risk.add_theme_color_override("font_color", UiTheme.GOLD)
	_risk.tooltip_text = tr(
		"Only deployed fit soldiers are at risk. Reserve and unassigned squads remain with the column."
	)
	_risk.accessibility_description = _risk.tooltip_text
	_risk.mouse_filter = MOUSE_FILTER_PASS
	_notice.add_theme_color_override("font_color", UiTheme.GOLD)
	_notice.hide()
	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 8)
	page.add_child(actions)
	_button(actions, _confirm, "Confirm plan and enter battle", _request)
	UiTheme.primary(_confirm)
	_button(actions, _back, "Back to strategic map", _dismiss)


func _fit(extent: Vector2) -> void:
	_list.columns = 2 if extent.x >= TWO_COLUMN_WIDTH else 1


func offer(value: Dictionary) -> void:
	_offer = value.duplicate(true)
	_refreshing = true
	_rows.clear()
	_choices.clear()
	_names.clear()
	_cards.clear()
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	var plan: Dictionary = _offer.get("pending_plan", {})
	if plan.is_empty():
		plan = _offer.get("defaults", {}) as Dictionary
	var deployed: Array = plan.get("deployed", [])
	var reserve: Array = plan.get("reserve", [])
	for row: Dictionary in _offer.get("roster", []) as Array:
		var id := DataConvert.to_int(row["id"])
		_rows[id] = row
		_add_squad(row, DEPLOY if id in deployed else (RESERVE if id in reserve else UNASSIGNED))
	_gold.min_value = 0
	_gold.max_value = mini(
		DataConvert.to_int(_offer["gold_cap"]), DataConvert.to_int(_offer["gold_available"])
	)
	_gold.value = DataConvert.to_int(plan.get("gold", 0))
	_source.select(1 if str(plan.get("source", "carried")) == "site" else 0)
	_powder.min_value = 0
	_powder.max_value = _powder_max()
	_powder.value = DataConvert.to_int(plan.get("powder", 0))
	_refreshing = false
	_back.disabled = false
	_notice.text = (
		""
		if DataConvert.to_bool(_offer.get("can_prepare", false))
		else tr("No legal deployment is available. Return to the map to replenish the retinue.")
	)
	_notice.visible = not _notice.text.is_empty()
	_refresh_amounts()
	_scroll.scroll_vertical = 0
	_layout.use_art()
	show()
	_back.grab_focus()


func _add_squad(row: Dictionary, assigned: int) -> void:
	var id := DataConvert.to_int(row["id"])
	var card := PanelContainer.new()
	card.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_child(card)
	_cards[id] = card
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	card.add_child(box)
	var identity := HBoxContainer.new()
	box.add_child(identity)
	identity.add_child(Layout.squad_icon(row))
	_label(identity, StrategicRetinueText.squad(row), 16)
	var actions := HFlowContainer.new()
	box.add_child(actions)
	var choice := OptionButton.new()
	choice.add_item("Remain with column")
	choice.add_item("In battle")
	choice.add_item("Reserve")
	choice.accessibility_name = StrategicRetinueText.squad(row)
	var locked := DataConvert.to_bool(row.get("training_locked", false))
	choice.set_item_disabled(DEPLOY, locked or DataConvert.to_int(row.get("fit", 0)) <= 0)
	choice.set_item_disabled(RESERVE, locked)
	choice.select(UNASSIGNED if choice.is_item_disabled(assigned) else assigned)
	choice.custom_minimum_size.y = Layout.TOUCH_HEIGHT
	actions.add_child(choice)
	_choices[id] = choice
	choice.item_selected.connect(func(_index: int) -> void: _refresh())
	var editor := StrategicRetinueName.new()
	box.add_child(editor)
	editor.place_edit_button(actions)
	editor.bind(id, str(row.get("name", "")), locked)
	editor.requested.connect(rename_requested.emit)
	_names[id] = editor


func draft() -> Dictionary:
	return {
		"deployed": Array(_selected(DEPLOY)),
		"reserve": Array(_selected(RESERVE)),
		"gold": roundi(_gold.value),
		"powder": roundi(_powder.value),
		"source": _source_id()
	}


func _selected(role: int) -> PackedInt32Array:
	var ids := PackedInt32Array()
	for id: int in _choices:
		if _choices[id].selected == role:
			ids.append(id)
	ids.sort()
	return ids


func _source_id() -> String:
	return str(_source.get_item_metadata(_source.selected))


func _powder_max() -> int:
	var stock := "powder_site" if _source_id() == "site" else "powder_carried"
	return mini(DataConvert.to_int(_offer["powder_cap"]), DataConvert.to_int(_offer[stock]))


func _refresh_amounts() -> void:
	if _refreshing or _offer.is_empty():
		return
	_powder.max_value = _powder_max()
	_source_info.text = (
		tr("Carried: %d · local: %d · limit: %d")
		% [_offer["powder_carried"], _offer["powder_site"], _offer["powder_cap"]]
	)
	_refresh()


func _refresh() -> void:
	if _refreshing or _offer.is_empty():
		return
	var deployed := _selected(DEPLOY)
	var reserved := _selected(RESERVE)
	for id: int in _choices:
		_style_card(_cards[id], _choices[id].selected)
	var persons := 0
	for id: int in deployed:
		persons += DataConvert.to_int(_rows[id]["fit"])
	var deploy_cap := DataConvert.to_int(_offer["deploy_limit"])
	var reserve_cap := DataConvert.to_int(_offer["reserve_limit"])
	_limits.text = (
		tr("Deployed: %d / %d · reserve: %d / %d · remaining squads: %d")
		% [
			deployed.size(),
			deploy_cap,
			reserved.size(),
			reserve_cap,
			_rows.size() - deployed.size() - reserved.size()
		]
	)
	_risk.text = (
		tr("At risk: %d fit people, %d gold, %d powder. Siege gold limit: %d; treasury: %d.")
		% [persons, _gold.value, _powder.value, _offer["gold_cap"], _offer["gold_available"]]
	)
	var fits := deployed.size() <= deploy_cap and reserved.size() <= reserve_cap
	_limits.add_theme_color_override("font_color", UiTheme.INK if fits else Color("eb9b82"))
	var within := fits and not deployed.is_empty()
	_confirm.disabled = not within or not DataConvert.to_bool(_offer.get("can_prepare", false))


func _style_card(card: PanelContainer, role: int) -> void:
	if DataConvert.to_int(card.get_meta("role", -1)) == role:
		return
	card.set_meta("role", role)
	var fill := UiTheme.PANEL_FILL
	var edge := UiTheme.PANEL_EDGE
	if role == DEPLOY:
		fill = Color("302619")
		edge = UiTheme.GOLD_DEEP
	elif role == RESERVE:
		fill = Color("202923")
		edge = Color("57765d")
	card.add_theme_stylebox_override("panel", UiTheme.plate(fill, edge, 6.0))


func refused(message: String) -> void:
	_notice.text = tr(message)
	_notice.visible = not _notice.text.is_empty()
	_back.disabled = false
	_refresh()


func _request() -> void:
	if _confirm.disabled:
		return
	_confirm.disabled = true
	_back.disabled = true
	requested.emit(
		_selected(DEPLOY),
		_selected(RESERVE),
		roundi(_gold.value),
		roundi(_powder.value),
		_source_id()
	)


func _dismiss() -> void:
	hide()
	dismissed.emit()


func _amount(caption: String, input: SpinBox, icon: String) -> void:
	input.step = 1
	input.rounded = true
	input.allow_greater = false
	input.allow_lesser = false
	input.custom_minimum_size = Vector2(125.0, Layout.TOUCH_HEIGHT)
	input.accessibility_name = tr(caption)
	_field(caption, icon).add_child(input)
	input.value_changed.connect(func(_value: float) -> void: _refresh())


func _field(caption: String, icon: String) -> VBoxContainer:
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = SIZE_EXPAND_FILL
	stack.add_theme_constant_override("separation", 2)
	_resources.add_child(stack)
	var title := HBoxContainer.new()
	title.add_theme_constant_override("separation", 4)
	stack.add_child(title)
	if not icon.is_empty():
		title.add_child(Layout.emblem(icon, 20.0))
	_label(title, caption, 16)
	return stack


static func _wrap(value: Label) -> void:
	value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	value.size_flags_horizontal = SIZE_EXPAND_FILL


static func _label(parent: Container, caption: String, pixels: int) -> Label:
	var value := Label.new()
	value.text = caption
	_wrap(value)
	value.add_theme_font_size_override("font_size", pixels)
	parent.add_child(value)
	return value


static func _button(parent: Container, button: Button, caption: String, action: Callable) -> void:
	button.text = caption
	button.custom_minimum_size.y = Layout.TOUCH_HEIGHT
	button.add_theme_font_size_override("font_size", 16)
	button.pressed.connect(action)
	parent.add_child(button)
