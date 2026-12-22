class_name CaptainEquipmentWindow
extends Window
## Compact officer equipment inventory, market stock and smithy workbench.

signal requested(action: String, argument: String)

enum Section { MARKET, FORGE, LOADOUT }
const SLOT_LABELS: Dictionary[StringName, String] = {
	&"chest": "Chest",
	&"weapon": "Weapon",
	&"ring_1": "Ring 1",
	&"ring_2": "Ring 2",
	&"ring_3": "Ring 3",
	&"pendant": "Pendant",
	&"greaves": "Greaves",
	&"boots": "Boots",
	&"cloak": "Cloak",
}
const BONUS_LABELS: Dictionary[StringName, String] = {
	&"officer_hp_percent": "Captain health +%d%%",
	&"officer_attack_percent": "Captain attack +%d%%",
	&"officer_armor": "Captain armor +%d",
	&"officer_move_percent": "Captain movement +%d%%",
	&"company_morale": "Squad morale +%d",
	&"company_cohesion": "Squad cohesion +%d pp",
	&"company_damage_percent": "Squad damage +%d%%",
	&"company_guard_percent": "Squad protection +%d%%",
}

var _state: CampaignState
var _db: GameDB
var _section: Section = Section.MARKET
var _officer: int = 0
var _slot: StringName = &"chest"
var _cache := ""
var _awaiting_purchase: int = -1
var _painted_revision: int = 0
var _body := VBoxContainer.new()
var _status := Label.new()


func _init() -> void:
	transient = true
	close_requested.connect(hide)
	var frame := PanelContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_stylebox_override("panel", UiTheme.panel_style(10.0, 0.98))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 8)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_status)
	column.add_child(_body)
	scroll.add_child(column)
	frame.add_child(scroll)
	add_child(frame)
	hide()


func observe(state: CampaignState, db: GameDB) -> void:
	if state != _state:
		_awaiting_purchase = -1
		hide()
	_state = state
	_db = db
	if visible:
		_purchase_result()
		_refresh()


func open_section(section: Section, officer: int = 0) -> void:
	if _state == null or _db == null:
		return
	_section = section
	_officer = officer
	_status.text = ""
	_awaiting_purchase = -1
	_cache = ""
	match _section:
		Section.MARKET:
			title = tr("Officer equipment market")
		Section.FORGE:
			title = tr("Officer equipment forge")
		Section.LOADOUT:
			title = tr("Officer equipment")
	_refresh()
	var space := Vector2i(get_parent().get_viewport().get_visible_rect().size) - Vector2i(24, 24)
	popup_centered(Vector2i(clampi(space.x, 1, 530), clampi(space.y, 1, 460)))


func _refresh() -> void:
	if _state == null or _db == null:
		hide()
		return
	var gear := _state.captains.equipment
	var key := str(
		[
			_state.get_instance_id(),
			_state.phase,
			_state.day,
			_state.gold,
			_state.metal,
			_state.building_count("market"),
			_state.building_count("smithy"),
			_state.working("market"),
			_state.working("smithy"),
			gear.revision,
			_section,
			_officer,
			_slot,
		]
	)
	if key == _cache:
		return
	_cache = key
	_painted_revision += 1
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	match _section:
		Section.MARKET:
			_market(gear)
		Section.FORGE:
			_forge(gear)
		Section.LOADOUT:
			_loadout(gear)


func _market(gear: PlayerCaptainEquipment) -> void:
	_label(_body, tr("New equipment at every dawn. Sold slots stay empty until tomorrow."))
	for offer in gear.offers(_state, _db):
		var entry: PlayerCaptainEquipmentCatalog.Entry = _db.captain_equipment.by_id[offer["kind"]]
		_label(_body, tr("%s · tier %d") % [tr(entry.title), entry.tier])
		_label(_body, _stats(entry.bonuses))
		var waiting := DataConvert.to_bool(offer["sold"])
		var text := tr("Sold for today") if waiting else tr("Buy equipment · %d g") % entry.price
		_button(
			_body,
			text,
			_action.bind(
				"captain_equipment_buy", "%d %s" % [offer["slot"], entry.id], _painted_revision
			),
			waiting or not _state.can_manage() or _state.gold < entry.price
		)


func _forge(gear: PlayerCaptainEquipment) -> void:
	var rules := _db.rules.captain_equipment
	var odds := rules.forge_odds(gear.honor_rank)
	_label(
		_body, tr("Forge work today: %d/%d") % [gear.attempts_used(_state), rules.forge_daily_limit]
	)
	_label(
		_body,
		(
			tr("Tier I %.2f%% · tier II %.2f%% · tier III %.2f%%")
			% [odds.x / 100.0, odds.y / 100.0, odds.z / 100.0]
		)
	)
	_label(
		_body,
		tr("Forge: weapon, chest, greaves or boots. Rings, pendants and cloaks are market-only.")
	)
	var working := _state.working("smithy") and _state.building_count("smithy") >= 2
	var exhausted := gear.attempts_used(_state) >= rules.forge_daily_limit
	var fee_missing := _state.gold < rules.forge_gold or _state.metal < rules.forge_metal
	_button(
		_body,
		tr("Craft equipment · %d g + %d metal") % [rules.forge_gold, rules.forge_metal],
		_action.bind("captain_equipment_craft", "", _painted_revision),
		not _state.can_manage() or not working or (fee_missing and not exhausted)
	)
	if not working:
		_label(_body, tr("A working level II smithy is required to craft officer equipment."))


func _loadout(gear: PlayerCaptainEquipment) -> void:
	if not _state.captains.owned.has(_officer):
		_label(_body, tr("Choose an officer and a valid equipment slot between battles."))
		return
	var officer := _state.captains.owned[_officer]
	var name: String = _db.player_captains.by_id[officer.kind].title
	_label(_body, tr("Bishop · %s") % tr(name) if officer.episcopal else tr(name))
	var grid := GridContainer.new()
	grid.columns = 3
	_body.add_child(grid)
	for position in PlayerCaptainEquipment.SLOTS:
		var worn := gear.equipped(_officer, position)
		var caption := (
			tr("Empty") if worn == null else tr(_db.captain_equipment.by_id[worn.kind].title)
		)
		var button := _button(
			grid,
			"%s: %s" % [tr(SLOT_LABELS[position]), caption],
			_select_slot.bind(position, _painted_revision)
		)
		button.toggle_mode = true
		button.button_pressed = position == _slot
		button.custom_minimum_size.x = 85
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.tooltip_text = caption
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var role := _assigned_role(officer)
	var bonuses := PlayerCaptainEquipment.bonuses(gear.loadout(_officer), _db, role)
	_label(_body, tr("Active equipment bonuses (after caps): %s") % _stats(bonuses))
	_choose_item(gear)


func _choose_item(gear: PlayerCaptainEquipment) -> void:
	var picker := OptionButton.new()
	picker.fit_to_longest_item = false
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var kind := PlayerCaptainEquipment.slot_type(_slot)
	for item: PlayerCaptainEquipment.Item in gear.items.values():
		var entry: PlayerCaptainEquipmentCatalog.Entry = _db.captain_equipment.by_id[item.kind]
		if entry.slot == kind and item.officer == 0:
			picker.add_item(
				"#%d · %s · %s" % [item.serial, tr(entry.title), _stats(entry.bonuses)], item.serial
			)
	_body.add_child(picker)
	var controls := HFlowContainer.new()
	_body.add_child(controls)
	_button(
		controls,
		tr("Equip item"),
		_equip_selected.bind(picker, _painted_revision),
		not _state.can_manage() or picker.item_count == 0
	)
	_button(
		controls,
		tr("Unequip item"),
		_equip_selected.bind(null, _painted_revision),
		not _state.can_manage() or gear.equipped(_officer, _slot) == null
	)


func _assigned_role(officer: PlayerCaptain) -> StringName:
	var row := PlayerCaptainRoster.squad_row(_state, officer.squad_id)
	var id := StringName(str(row.get("kind", "")))
	return PlayerCaptainCatalog.role_for(_db.get_unit(id)) if _db.has_unit(id) else &""


func _select_slot(slot: StringName, revision: int) -> void:
	if _accept_click(revision):
		_slot = slot
		_refresh()


func _accept_click(revision: int) -> bool:
	return (
		visible
		and revision == _painted_revision
		and _state != null
		and _db != null
		and _state.can_manage()
	)


func _equip_selected(picker: OptionButton, revision: int) -> void:
	if not _accept_click(revision):
		return
	var id := 0 if picker == null else picker.get_selected_id()
	_action("captain_equipment_equip", "%d %s %d" % [_officer, _slot, id], revision)


func _action(action: String, argument: String, revision: int) -> void:
	if not _accept_click(revision):
		return
	var gear := _state.captains.equipment
	var exhausted := (
		action == "captain_equipment_craft"
		and gear.attempts_used(_state) >= _db.rules.captain_equipment.forge_daily_limit
	)
	_status.text = tr(PlayerCaptainEquipment.FORGE_TIRED) if exhausted else ""
	if not exhausted and action in ["captain_equipment_buy", "captain_equipment_craft"]:
		_awaiting_purchase = gear.items.size()
	requested.emit(action, argument)
	if _accept_click(revision):
		_purchase_result()
		_refresh()


func _purchase_result() -> void:
	if _state == null or _db == null or _awaiting_purchase < 0:
		return
	var gear := _state.captains.equipment
	if gear.items.size() <= _awaiting_purchase:
		return
	var item := gear.items[gear.items.size()]
	_status.text = tr("Added to inventory: %s") % tr(_db.captain_equipment.by_id[item.kind].title)
	_awaiting_purchase = -1


func _stats(values: Dictionary[StringName, int]) -> String:
	var lines := PackedStringArray()
	for bonus: StringName in BONUS_LABELS:
		if values.has(bonus):
			lines.append(tr(BONUS_LABELS[bonus]) % values[bonus])
	return tr("None") if lines.is_empty() else " · ".join(lines)


static func _label(host: Container, value: String) -> void:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	host.add_child(label)


static func _button(
	host: Container, value: String, action: Callable, locked: bool = false
) -> Button:
	var button := Button.new()
	button.text = value
	button.disabled = locked
	button.pressed.connect(action)
	host.add_child(button)
	return button
