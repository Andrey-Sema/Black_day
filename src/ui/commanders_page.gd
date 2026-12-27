class_name CommandersPage
extends CampWindow
## The right-hand side of CommandersWindow: the captain's page (squad, equipment, doctrines) and
## the pieces every page is built from. Requests go out through [signal requested].

signal requested(action: String, argument: String)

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
const DOCTRINE_NAMES: Dictionary[StringName, String] = {
	&"command": "Command",
	&"formation": "Formation discipline",
	&"drill": "Combat drill",
}
const PORTRAIT := Vector2(64.0, 56.0)

## Buttons by what they ask for ("captain_train 4", "gear 3 1"...): tests and the guide find
## them here.
var orders: Dictionary[String, Button] = {}
var _state: CampaignState
var _db: GameDB
var _chosen: int = 0
var _slot: StringName = &"weapon"
var _cache := ""
var _page := VBoxContainer.new()


## Draws the window anew when something it shows has changed.
func _refresh() -> void:
	pass


# --- a captain ------------------------------------------------------------------------------


func _captain_page() -> void:
	var officer := _state.captains.owned[_chosen]
	var def: PlayerCaptainCatalog.Entry = _db.player_captains.by_id[officer.kind]
	var gear := _state.captains.equipment
	var bonuses := PlayerCaptainEquipment.bonuses(
		gear.loadout(_chosen), _db, _assigned_role(officer)
	)
	var stats := officer.stats(_db)
	var vigour: int = bonuses.get(&"officer_hp_percent", 0)
	var edge: int = bonuses.get(&"officer_attack_percent", 0)
	var hp := stats.x * (100 + vigour) / 100
	var attack := stats.y * (100 + edge) / 100
	var ready := tr("Available")
	if officer.resting(_state.day):
		ready = tr("Infirmary · off duty")
	var lines := PackedStringArray(
		[tr("Tier %d · %d HP · %d attack · %s") % [def.tier, hp, attack, ready]]
	)
	lines.append_array(role_lines(def))
	_header(
		UiIcons.officer(officer.kind, officer.episcopal, officer.resting(_state.day)),
		_officer_name(officer),
		lines
	)
	_assignment(officer)
	_equipment(officer, bonuses)
	_doctrines(officer)


func _assignment(officer: PlayerCaptain) -> void:
	_page.add_child(UiTheme.heading(tr("Squad under command")))
	var flow := _flow()
	for row: Dictionary in _state.roster:
		if not PlayerCaptainRoster.can_lead(_db, row):
			continue
		var id := PlayerCaptain.whole(row["id"])
		var other := _state.captains.for_squad(id)
		var mine := officer.squad_id == id
		if other != null and not mine:
			continue  # led already: free that captain first
		var def := _db.get_unit(StringName(str(row["kind"])))
		var fits := PlayerCaptainCatalog.role_for(def) == _role(officer)
		var button := _order(
			flow,
			"%s #%d" % [UiText.unit(def.id), id] + (" ★" if fits else ""),
			"captain_assign",
			"%d %d" % [officer.id, 0 if mine else id],
			not _state.can_manage(),
			"assign %d" % id
		)
		button.icon = UiIcons.unit(def)
		button.expand_icon = true
		button.custom_minimum_size = Vector2(176.0, 44.0)
		button.toggle_mode = true
		button.set_pressed_no_signal(mine)
		button.tooltip_text = (
			tr("Click to relieve the captain of this squad.")
			if mine
			else tr("Click to give the captain this squad. ★: the captain's own arm.")
		)
	if flow.get_child_count() == 0:
		words(_page, tr("Every squad has a captain already."), UiTheme.MUTED)
	elif officer.squad_id == 0:
		words(
			_page,
			tr("Without a squad the captain stays in the camp and the equipment does not work."),
			UiTheme.DANGER,
			14
		)


func _equipment(officer: PlayerCaptain, bonuses: Dictionary[StringName, int]) -> void:
	var gear := _state.captains.equipment
	_page.add_child(UiTheme.heading(tr("Equipment")))
	var places := _flow()
	for position in PlayerCaptainEquipment.SLOTS:
		var worn := gear.equipped(officer.id, position)
		var entry: PlayerCaptainEquipmentCatalog.Entry = (
			_db.captain_equipment.by_id[worn.kind] if worn != null else null
		)
		var place := Button.new()
		place.toggle_mode = true
		place.focus_mode = Control.FOCUS_NONE
		place.button_pressed = position == _slot
		place.custom_minimum_size = Vector2(84.0, 88.0)
		place.icon = (
			EquipmentArt.icon(entry)
			if entry != null
			else EquipmentArt.slot_icon(PlayerCaptainEquipment.slot_type(position))
		)
		place.expand_icon = true
		place.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		place.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		place.text = tr(SLOT_LABELS[position])
		place.add_theme_font_size_override("font_size", 13)
		place.tooltip_text = tr("Empty")
		if entry != null:
			place.add_theme_color_override("font_color", EquipmentArt.tint(entry.tier))
			place.tooltip_text = (
				tr(entry.title) + "\n" + "\n".join(EquipmentArt.lines(entry.bonuses))
			)
		else:
			for state_name: String in [
				"icon_normal_color", "icon_hover_color", "icon_pressed_color"
			]:
				place.add_theme_color_override(state_name, Color(0.35, 0.35, 0.35, 0.45))
		place.pressed.connect(_pick_slot.bind(position))
		places.add_child(place)
		orders["slot %s" % position] = place
	_store(officer, gear)
	var own: Dictionary[StringName, int] = {}
	for key: StringName in bonuses:
		if not EquipmentArt.for_army(key):
			own[key] = bonuses[key]
	var ours := EquipmentArt.lines(own)
	words(
		_page,
		(
			tr("Active equipment bonuses (after caps): %s")
			% (tr("None") if ours.is_empty() else " · ".join(ours))
		),
		UiTheme.MUTED,
		14
	)
	var army := EquipmentArt.lines(ArmyGear.of_state(_state, _db))
	words(
		_page,
		(
			tr("All captains together give the army: %s")
			% (tr("None") if army.is_empty() else " · ".join(army))
		),
		UiTheme.GOLD,
		14
	)


## What the store holds for the chosen place, and what is worn there.
func _store(officer: PlayerCaptain, gear: PlayerCaptainEquipment) -> void:
	var shelf := _flow()
	var worn := gear.equipped(officer.id, _slot)
	if worn != null:
		var column := CaptainEquipmentWindow.item_card(
			shelf, _db.captain_equipment.by_id[worn.kind], 226.0
		)
		_order(
			column,
			tr("Unequip item"),
			"captain_equipment_equip",
			"%d %s 0" % [officer.id, _slot],
			not _state.can_manage()
		)
	var free := 0
	for item: PlayerCaptainEquipment.Item in gear.items.values():
		var entry: PlayerCaptainEquipmentCatalog.Entry = _db.captain_equipment.by_id[item.kind]
		if entry.slot != PlayerCaptainEquipment.slot_type(_slot) or item.officer != 0:
			continue
		free += 1
		_order(
			CaptainEquipmentWindow.item_card(shelf, entry, 226.0),
			tr("Equip item"),
			"captain_equipment_equip",
			"%d %s %d" % [officer.id, _slot, item.serial],
			not _state.can_manage()
		)
	if free == 0:
		words(
			_page,
			tr("Nothing in store for this place. The market sells equipment, the smithy makes it."),
			UiTheme.MUTED,
			14
		)


func _doctrines(officer: PlayerCaptain) -> void:
	_page.add_child(UiTheme.heading(tr("Personal doctrine")))
	var rules := _db.rules.player_captains
	var school := _state.can_manage() and _state.working("war_school")
	var flow := _flow()
	for lesson: StringName in PlayerCaptain.DISCIPLINES:
		var rank: int = officer.learned.get(lesson, 0)
		var fee := rules.doctrine_gold + rules.doctrine_gold_step * rank
		var active := officer.active_doctrine == lesson
		var column := card(flow, UiTheme.GOLD_DEEP if active else UiTheme.TRIM)
		(column.get_parent() as Control).custom_minimum_size.x = 226.0
		words(column, tr(DOCTRINE_NAMES[lesson]), UiTheme.GOLD, 16)
		words(
			column,
			tr("Rank %d/%d") % [rank, rules.max_doctrine_rank] + (" ✓" if active else ""),
			UiTheme.MUTED,
			14
		)
		_order(
			column,
			tr("Train doctrine · %d g") % fee,
			"captain_study",
			"%d %s" % [officer.id, lesson],
			not school or rank >= rules.max_doctrine_rank or _state.gold < fee
		)
		_order(
			column,
			tr("Unequip doctrine") if active else tr("Use learned doctrine"),
			"captain_doctrine",
			"%d %s" % [officer.id, "0" if active else String(lesson)],
			not _state.can_manage() or rank == 0
		)
	if not _state.working("war_school"):
		words(_page, tr("Build a School of War to train squads and officers."), UiTheme.MUTED, 14)


# --- shared pieces --------------------------------------------------------------------------


func _header(face: Texture2D, title: String, lines: PackedStringArray) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	_page.add_child(row)
	picture(row, face, Vector2(124.0, 104.0))
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(column)
	words(column, title, UiTheme.GOLD, 22)
	for line in lines:
		words(column, line, UiTheme.INK, 15)


func _flow() -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 8)
	_page.add_child(flow)
	return flow


func _order(
	host: Container, text: String, action: String, argument: String, locked: bool, key: String = ""
) -> Button:
	var send := func() -> void: requested.emit(action, argument)
	var button := press(host, text, send, locked)
	orders[key if not key.is_empty() else ("%s %s" % [action, argument]).strip_edges()] = button
	return button


func _pick_slot(slot: StringName) -> void:
	_slot = slot
	_cache = ""
	_refresh()


func _officer_name(officer: PlayerCaptain) -> String:
	var title := tr(_db.player_captains.by_id[officer.kind].title)
	return tr("Bishop · %s") % title if officer.episcopal else title


func _squad_name(id: int) -> String:
	var row := PlayerCaptainRoster.squad_row(_state, id)
	return "%s #%d" % [UiText.unit(StringName(str(row.get("kind", "")))), id]


func _role(officer: PlayerCaptain) -> StringName:
	return _db.player_captains.by_id[officer.kind].role


func _assigned_role(officer: PlayerCaptain) -> StringName:
	var row := PlayerCaptainRoster.squad_row(_state, officer.squad_id)
	var id := StringName(str(row.get("kind", "")))
	return PlayerCaptainCatalog.role_for(_db.get_unit(id)) if _db.has_unit(id) else &""


## What an officer is good at, a line each.
func role_lines(def: PlayerCaptainCatalog.Entry) -> PackedStringArray:
	var role := tr("Generalist")
	match def.role:
		&"foot":
			role = tr("Infantry specialist")
		&"ranged":
			role = tr("Ranged specialist")
		&"mounted":
			role = tr("Cavalry specialist")
		&"engine":
			role = tr("Engineer specialist")
	var lines := PackedStringArray(
		[
			(
				tr("%s: Resolve +%d · Steadiness +%d%% · Damage +%d%% · Protection +%d%%")
				% [role, def.morale, def.cohesion, def.damage, def.guard]
			)
		]
	)
	if def.off_role_damage < 0:
		lines.append(tr("Outside specialty: %d%% damage") % def.off_role_damage)
	match def.ability:
		&"shield_hold":
			lines.append(tr("Shield Hold: added protection while holding in melee."))
		&"opening_volley":
			lines.append(tr("Opening Volley: the first shot has less spread."))
		&"machine_strike":
			lines.append(tr("Machine Strike: more damage against siege engines."))
		&"first_charge":
			lines.append(tr("First Charge: stronger first mounted charge."))
		&"steady_fallback":
			lines.append(tr("Steady Fallback: steadies the squad once under heavy shock."))
	return lines
