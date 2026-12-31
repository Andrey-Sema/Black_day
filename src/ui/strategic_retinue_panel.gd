class_name StrategicRetinuePanel
extends PanelContainer
## One explicit preparation transaction, before native admission. Readback is an
## offer from StrategicCampaign; this node has no campaign/save ownership.

signal requested(
	deployed: PackedInt32Array, reserved: PackedInt32Array, gold: int, powder: int, source: String
)
signal dismissed
signal rename_requested(squad_id: int, name_text: String)

const UNASSIGNED := 0
const DEPLOY := 1
const RESERVE := 2

var _offer: Dictionary = {}
var _rows: Dictionary[int, Dictionary] = {}
var _choices: Dictionary[int, OptionButton] = {}
var _names: Dictionary[int, StrategicRetinueName] = {}
var _body := VBoxContainer.new()
var _list := VBoxContainer.new()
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
	add_theme_stylebox_override("panel", UiTheme.panel_style(16.0, 0.99, true, 2))
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 10)
	add_child(page)
	_label(page, "Prepare the retinue", 28)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	page.add_child(_scroll)
	_body.size_flags_horizontal = SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 12)
	_scroll.add_child(_body)
	_label(
		_body,
		"Only deployed fit soldiers are at risk. Reserve and unassigned squads remain with the column.",
		18
	)
	_body.add_child(_limits)
	_wrap(_limits)
	_body.add_child(_risk)
	_wrap(_risk)
	_risk.add_theme_color_override("font_color", Color("e9c47c"))
	_amount("Siege gold", _gold)
	_label(_body, "Powder source", 19)
	_source.add_item("Carried powder")
	_source.set_item_metadata(0, "carried")
	_source.add_item("Local stock")
	_source.set_item_metadata(1, "site")
	_source.custom_minimum_size.y = 48
	_body.add_child(_source)
	_body.add_child(_source_info)
	_wrap(_source_info)
	_amount("Powder for battle", _powder)
	_label(_body, "Choose squads", 22)
	_list.add_theme_constant_override("separation", 9)
	_body.add_child(_list)
	_notice.add_theme_color_override("font_color", Color("e9c47c"))
	_wrap(_notice)
	page.add_child(_notice)
	var actions := HFlowContainer.new()
	page.add_child(actions)
	_button(actions, _confirm, "Confirm plan and enter battle", _request)
	_button(actions, _back, "Back to strategic map", _dismiss)
	_source.item_selected.connect(func(_index: int) -> void: _refresh_amounts())


func offer(value: Dictionary) -> void:
	_offer = value.duplicate(true)
	_refreshing = true
	_rows.clear()
	_choices.clear()
	_names.clear()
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
	_refresh_amounts()
	_scroll.scroll_vertical = 0
	show()
	_back.grab_focus()


func _add_squad(row: Dictionary, assigned: int) -> void:
	var id := DataConvert.to_int(row["id"])
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiTheme.panel_style(10.0, 0.92, false, 1))
	_list.add_child(card)
	var box := VBoxContainer.new()
	card.add_child(box)
	_label(box, StrategicRetinueText.squad(row), 18)
	var choice := OptionButton.new()
	choice.add_item("Remain with column")
	choice.add_item("Deploy")
	choice.add_item("Reserve")
	var locked := DataConvert.to_bool(row.get("training_locked", false))
	choice.set_item_disabled(DEPLOY, locked or DataConvert.to_int(row.get("fit", 0)) <= 0)
	choice.set_item_disabled(RESERVE, locked)
	choice.select(UNASSIGNED if choice.is_item_disabled(assigned) else assigned)
	choice.custom_minimum_size.y = 46
	box.add_child(choice)
	_choices[id] = choice
	choice.item_selected.connect(func(_index: int) -> void: _refresh())
	var editor := StrategicRetinueName.new()
	box.add_child(editor)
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
	var within := (
		not deployed.is_empty() and deployed.size() <= deploy_cap and reserved.size() <= reserve_cap
	)
	_confirm.disabled = not within or not DataConvert.to_bool(_offer.get("can_prepare", false))


func refused(message: String) -> void:
	_notice.text = tr(message)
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


func _amount(caption: String, input: SpinBox) -> void:
	_label(_body, caption, 19)
	input.step = 1
	input.rounded = true
	input.allow_greater = false
	input.allow_lesser = false
	input.custom_minimum_size.y = 48
	_body.add_child(input)
	input.value_changed.connect(func(_value: float) -> void: _refresh())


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
	button.custom_minimum_size.y = 50
	button.pressed.connect(action)
	parent.add_child(button)
