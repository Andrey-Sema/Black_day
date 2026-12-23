class_name SiegePanel
extends PanelContainer

signal order_requested(operation: SiegeCommand.Action, target: int, profile: StringName, site: int)
signal place_requested(operation: SiegeCommand.Action, profile: StringName)

const PANEL_TEXT = preload("res://src/ui/siege_panel_text.gd")
const ACTION := SiegeCommand.Action
const PHASE := SiegeBattle.Phase

var endless_record: int = 0
var walls_page := VBoxContainer.new()
var towers_page := VBoxContainer.new()
var traps_page := VBoxContainer.new()
var _status: Label
var _buttons: Dictionary[int, Button] = {}
var _tower_buttons: Dictionary[StringName, Button] = {}
var _trap_buttons: Dictionary[StringName, Button] = {}
var _section_rows: Array[HBoxContainer] = []
var _section_buttons: Array[Button] = []
var _section_info: Array[Label] = []
var _tower_row := UiTiles.flow()
var _trap_row := UiTiles.flow()
var _tower_card := StatCard.new()
var _trap_card := StatCard.new()
var _section_id: int = 0
var _site: int = -1  ## the spot on the wall clicked last (WallPopup), -1 for the middle
var _active_gate: int = -1
var _gate_choice: int = -1
var _repair_choice: int = -1
var _gates := SiegeGatePicker.new()
var _gate_repair: Button
var _gate_info: Label
var _sources: SiegeCatalog
var _reasons: Dictionary[int, String] = {}
var _costs: Dictionary[int, String] = {}
var _preparation: CampaignState
var _economy: RulesCatalog.Economy  ## set while fortification work is for sale
var _gold: int = -1
var _described_tower: SiegeProfile
var _described_trap: SiegeProfile
var _fixed_profile_reasons: Dictionary[int, String] = {}
var _fixed_profile_locale := ""
var _binding: int = 0


func _ready() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("222721ed")
	style.border_color = Color("a48d60")
	style.border_width_top = 2
	style.set_content_margin_all(10)
	add_theme_stylebox_override("panel", style)
	var body := VBoxContainer.new()
	add_child(body)
	_status = _label(body, 20)
	_build_gates()
	_build_towers()
	_build_traps()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for page: Variant in [walls_page, towers_page, traps_page]:
			if is_instance_valid(page) and (page as Node).get_parent() == null:
				(page as Node).free()


func _build_gates() -> void:
	walls_page.add_child(_gates)
	_gates.chosen.connect(choose_gate)
	var gate := _flow(walls_page)
	_button(gate, ACTION.OPEN_GATE, "Open gate", &"gate")
	_button(gate, ACTION.LOWER_GRATE, "Lower grate", &"gate")
	_gate_repair = UiTiles.tile("Repair", "", &"repair", UiTiles.SMALL_SIZE)
	_gate_repair.pressed.connect(_repair_gate)
	gate.add_child(_gate_repair)
	_gate_info = _label(walls_page, 14)


func _with_card(page: VBoxContainer, card: StatCard) -> VBoxContainer:
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	page.add_child(body)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(column)
	body.add_child(card)
	return column


func _explain(
	card: StatCard, title: String, kind: StringName, why: String, picture: Texture2D
) -> void:
	if card == _tower_card:
		_described_tower = null
	card.show_entry(tr(title), "", kind, "", [], tr(why), picture)


func _build_towers() -> void:
	var column := _with_card(towers_page, _tower_card)
	column.add_child(_tower_row)
	var field := _flow(column)
	for entry: Array in [[SiegeCommand.WALL_ALONG, "Wall ↕"], [SiegeCommand.WALL_ACROSS, "Wall ↔"]]:
		var piece := UiTiles.tile(str(entry[1]), "", &"build", UiTiles.SMALL_SIZE)
		piece.tooltip_text = UiHints.FIELD_WALL
		UiTiles.set_icon(piece, UiIcons.section(&"wall_piece"))
		piece.pressed.connect(place_requested.emit.bind(ACTION.BUILD_WALL, entry[0]))
		piece.mouse_entered.connect(
			_explain.bind(_tower_card, entry[1], &"build", UiHints.FIELD_WALL, piece.icon)
		)
		field.add_child(piece)
	_button(field, ACTION.NIGHT_REPAIR, "Night repairs", &"repair")


func _build_traps() -> void:
	_section_row(traps_page)
	var column := _with_card(traps_page, _trap_card)
	column.add_child(_trap_row)
	_button(_trap_row, ACTION.IGNITE_TRAP, "Light tar", &"danger")
	var why := UiHints.SIEGE[ACTION.IGNITE_TRAP]
	_buttons[ACTION.IGNITE_TRAP].mouse_entered.connect(
		_explain.bind(_trap_card, "Light tar", &"danger", why, UiIcons.trap(&"tar"))
	)
	_info(column)


func bind_scenario(siege: SiegeBattle) -> void:
	_binding += 1
	visible = siege != null
	if siege == null:
		return
	if _sources != siege.catalog:
		_fixed_profile_reasons.clear()
		_sources = siege.catalog
		_profile_buttons(_tower_row, _sources.towers, _tower_buttons, ACTION.BUILD_TOWER)
		_profile_buttons(_trap_row, _sources.traps, _trap_buttons, ACTION.BUILD_TRAP)
	_section_buttons.clear()
	for row in _section_rows:
		for child in row.get_children():
			if child is Button:
				row.remove_child(child)
				child.queue_free()
		for segment in siege.fortress.segments:
			var button := Button.new()
			button.text = "⌂" if segment.gate else ""
			button.tooltip_text = UiText.place(siege.fortress, segment.index)
			button.custom_minimum_size = Vector2(34, 28)
			UiTiles.paint(button, &"gate" if segment.gate else &"neutral")
			button.toggle_mode = true
			button.focus_mode = Control.FOCUS_NONE
			button.pressed.connect(_choose_section.bind(segment.index))
			row.add_child(button)
			_section_buttons.append(button)
	if _section_id >= siege.fortress.segments.size():
		_section_id = siege.fortress.gate_index
	_gates.bind_wall(siege.fortress)
	if not _gates.has_gate(_gate_choice):
		_gate_choice = -1
	if siege.fortress.segment(_repair_choice) == null:
		_repair_choice = -1


func _profile_buttons(
	row: HFlowContainer,
	profiles: Dictionary,
	buttons: Dictionary[StringName, Button],
	operation: SiegeCommand.Action
) -> void:
	for button: Button in buttons.values():
		row.remove_child(button)
		button.queue_free()
	buttons.clear()
	var tower := operation == ACTION.BUILD_TOWER
	var kind := &"build" if tower else &"traps"
	for profile: SiegeProfile in profiles.values():
		if tower and not _sources.can_build_tower(profile.id):
			continue
		var button := UiTiles.tile(tr(profile.title), "", kind, UiTiles.SMALL_SIZE)
		button.pressed.connect(_place_profile.bind(button, operation, profile.id))
		row.add_child(button)
		row.move_child(button, buttons.size())
		buttons[profile.id] = button
		var picture := UiIcons.tower(profile.id) if tower else UiIcons.trap(profile.mode)
		UiTiles.set_icon(button, picture)
		UiTiles.inspect_tile(button, _show_profile.bind(profile, tower))
	if not buttons.is_empty():
		_show_profile(profiles[buttons.keys()[0]] as SiegeProfile, tower)


func _place_profile(button: Button, operation: SiegeCommand.Action, profile: StringName) -> void:
	if not button.disabled:
		_emit(operation, profile)


func reason_for(action: SiegeCommand.Action, profile: StringName = &"") -> String:
	var reason: String = _reasons.get(action, "")
	if reason.is_empty():
		return UiAvailability.fortification(
			_preparation, _economy, _sources, _gold, action, profile
		)
	return reason


func tip(action: SiegeCommand.Action) -> String:
	var hint: String = UiHints.SIEGE.get(action, "")
	return UiHints.compose(hint, reason_for(action)) + _costs.get(action, "")


func request(action: SiegeCommand.Action, profile: StringName = &"") -> void:
	_emit(action, profile)


func tower_cost(id: StringName) -> int:
	if _economy == null or _sources == null or not _sources.towers.has(id):
		return 0
	return UiAvailability.fortification_cost(
		_preparation, _economy, ACTION.BUILD_TOWER, _sources.towers[id]
	)


func selected_section() -> int:
	return _section_id


func choose_section(index: int) -> void:
	_choose_section(index)


func choose_site(index: int, site: int) -> void:
	_choose_section(index)
	_site = site


func choose_gate(index: int) -> void:
	if _gates.has_gate(index):
		_gate_choice = index
		_active_gate = index


func choose_perimeter(index: int, is_gate: bool) -> void:
	if is_gate:
		choose_gate(index)
	_repair_choice = index


func selected_site() -> int:
	return _site


func paint_gate_marker(canvas: Node2D) -> void:
	_gates.paint_marker(canvas)


func chosen_tower(siege: SiegeBattle) -> SiegeTower:
	return siege.tower_near(_site) if _site >= 0 else siege.tower_on(_section_id)


func _choose_section(index: int) -> void:
	_section_id = index
	_site = -1
	choose_gate(index)
	_repair_choice = -1
	_mark_sections()


func _mark_sections() -> void:
	for index in _section_buttons.size():
		var button := _section_buttons[index]
		var pressed := index == _section_id
		if button.button_pressed != pressed:
			button.set_pressed_no_signal(pressed)


func refresh_key() -> Array:
	return [_binding, _section_id, _site, _gate_choice, _repair_choice, endless_record]


func update_scenario(
	world: SimWorld,
	squads: Array[SimSquad],
	management: bool = false,
	gold: int = -1,
	preparation: CampaignState = null
) -> void:
	var siege := world.siege
	if siege == null:
		return
	_preparation = preparation
	_mark_sections()
	var phase := siege.phase
	var wall := siege.fortress
	var gate := wall.segment(_gate_choice)
	if gate == null or not gate.gate:
		gate = wall.segments[wall.gate_index]
	_active_gate = gate.index
	_gates.mark(wall, _active_gate)
	_status.text = PANEL_TEXT.format_heading(world, siege, gate, endless_record)
	SideText.fill(_status, world, phase == PHASE.ASSAULT and not management)
	_buttons[ACTION.OPEN_GATE].text = "Close gate" if gate.leaves_open else "Open gate"
	_buttons[ACTION.LOWER_GRATE].text = "Lower grate" if gate.grate_raised else "Raise grate"
	_buttons[ACTION.NIGHT_REPAIR].text = (
		tr("Night repair %s") % ("on" if siege.night_repair_enabled() else "off")
	)
	_buttons[ACTION.NIGHT_REPAIR].visible = world.supplies == null
	_buttons[ACTION.LOWER_GRATE].visible = gate.hp > 0
	_reasons.clear()
	_costs.clear()
	var previous_economy := _economy
	_economy = null
	for action: int in _buttons.keys() + [ACTION.BUILD_TOWER, ACTION.BUILD_TRAP]:
		_block(action, phase != PHASE.ASSAULT, UiHints.NOT_NOW)
	if phase != PHASE.FINISHED:
		_reasons.erase(ACTION.NIGHT_REPAIR)
	if phase == PHASE.ASSAULT:
		_availability(siege, gate, squads)
	if world.supplies != null:
		_campaign_availability(siege, world.db.rules.economy, management)
	var camp := world.commander.camp if world.commander != null else null
	if camp != null:
		_economy = camp.economy
		for action in SiegeCommand.PREPARATION_ACTIONS:
			_block(action, not camp.in_truce(), "Available during the night truce.")
	_gold = (camp.gold if camp != null else gold) if _economy != null else -1
	if previous_economy != _economy:
		if _described_tower != null:
			_show_profile(_described_tower, true)
		if _described_trap != null:
			_show_profile(_described_trap, false)
	for action: int in _buttons:
		var reason: String = _reasons.get(action, "")
		_buttons[action].disabled = not reason.is_empty()
		var hint: String = UiHints.SIEGE.get(action, "")
		_buttons[action].tooltip_text = UiHints.compose(hint, reason) + _costs.get(action, "")
	_refresh_profile_buttons()
	_describe(siege)
	_update_gate_repair(world, gate, squads, management)


func _update_gate_repair(
	world: SimWorld, gate: SiegeSegment, squads: Array[SimSquad], management: bool
) -> void:
	var quote := SiegeGatePicker.repair_quote(
		world, gate, squads, management, _preparation, _economy, _gold
	)
	UiIcons.dress_gate(_gate_repair, world.siege.fortress, gate)
	_gate_repair.disabled = not quote[0].is_empty()
	_gate_repair.tooltip_text = UiHints.compose(UiHints.SIEGE[ACTION.REPAIR], quote[0]) + quote[1]
	_gates.update_info(_gate_info, world.siege.fortress, gate, quote, management)


func _repair_gate() -> void:
	if _active_gate >= 0 and not _gate_repair.disabled:
		order_requested.emit(ACTION.REPAIR, _active_gate, &"", -1)


## During a live fight with neither a shop nor a campaign account, the panel's action
## blocker is the only thing that can affect a tile. Morning prices and stock stay live.
func _refresh_profile_buttons() -> void:
	if _preparation != null or _economy != null or _gold >= 0:
		_fixed_profile_reasons.clear()
		_profile_state(_tower_buttons, ACTION.BUILD_TOWER, _sources.towers, UiHints.TOWERS)
		_profile_state(_trap_buttons, ACTION.BUILD_TRAP, _sources.traps, UiHints.TRAPS)
		return
	var locale := TranslationServer.get_locale()
	if locale != _fixed_profile_locale:
		_fixed_profile_locale = locale
		_fixed_profile_reasons.clear()
	if _fixed_tiles_changed(ACTION.BUILD_TOWER):
		_profile_state(_tower_buttons, ACTION.BUILD_TOWER, _sources.towers, UiHints.TOWERS)
	if _fixed_tiles_changed(ACTION.BUILD_TRAP):
		_profile_state(_trap_buttons, ACTION.BUILD_TRAP, _sources.traps, UiHints.TRAPS)


func _fixed_tiles_changed(action: SiegeCommand.Action) -> bool:
	var reason: String = _reasons.get(action, "")
	if _fixed_profile_reasons.has(action) and _fixed_profile_reasons[action] == reason:
		return false
	_fixed_profile_reasons[action] = reason
	return true


func _profile_state(
	buttons: Dictionary[StringName, Button],
	operation: SiegeCommand.Action,
	profiles: Dictionary,
	hints: Dictionary[StringName, String]
) -> void:
	var tower := operation == ACTION.BUILD_TOWER
	var described := _described_tower if tower else _described_trap
	if described != null:
		var card := _tower_card if tower else _trap_card
		card.show_blocker(reason_for(operation, described.id))
	for id: StringName in buttons:
		var profile: SiegeProfile = profiles[id]
		var hint: String = hints.get(profile.mode, UiHints.SIEGE[operation])
		if hints == UiHints.TOWERS:
			hint = UiHints.TOWER_ROLES.get(profile.id, hint)
			if profile.arc > 0.0:
				hint = tr(hint) + " " + tr(UiHints.sector_hint(profile))
		var blocked := reason_for(operation, id)
		if operation == ACTION.BUILD_TOWER:
			var price := tower_cost(id)
			var label := tr(profile.title) + ("\n" + tr("%d g") % price if price > 0 else "")
			if buttons[id].text != label:
				buttons[id].text = label
				UiTiles.fit(buttons[id])
		buttons[id].disabled = not blocked.is_empty()
		buttons[id].tooltip_text = UiHints.compose(hint, blocked) + _price(operation, profile)


func _price(operation: SiegeCommand.Action, profile: SiegeProfile) -> String:
	if _economy == null:
		return ""
	var price := (
		"\n"
		+ (
			tr("%d gold")
			% UiAvailability.fortification_cost(_preparation, _economy, operation, profile)
		)
	)
	if _preparation != null and operation == ACTION.BUILD_TOWER and _preparation.town_rules != null:
		price += " · " + tr("%d metal") % _preparation.town_rules.tower_metal
	return price


func _campaign_availability(
	siege: SiegeBattle, economy: RulesCatalog.Economy, management: bool
) -> void:
	_block(ACTION.NIGHT_REPAIR, true, UiHints.NOT_NOW)
	for operation in SiegeCommand.PREPARATION_ACTIONS:
		_block(operation, not management, UiHints.MANAGE_ONLY)
	if not management:
		return
	var tower_lock := UiAvailability.tower_limit(_preparation, siege)
	_block(ACTION.BUILD_TOWER, not tower_lock.is_empty(), tower_lock)
	var section := siege.fortress.segments[_section_id]
	if _repair_choice >= 0:
		var picked := siege.fortress.segment(_repair_choice)
		if picked != null:
			section = picked
	_reasons.erase(ACTION.REPAIR)  # paid with gold in the morning: no sappers needed
	_block(ACTION.REPAIR, not siege.needs_repair(section), UiHints.NO_DAMAGE)
	if (
		section.gate
		and _preparation != null
		and not CampaignSmithy.gate_refusal(_preparation).is_empty()
	):
		_reasons[ACTION.REPAIR] = CampaignSmithy.GATE_LOCK
	for action in SiegeCommand.SQUAD_ACTIONS:
		if action not in [ACTION.REPAIR, ACTION.MOUNT]:  # "send up" posts squads on the wall
			_block(action, true, UiHints.NOT_NOW)
	_block(ACTION.OPEN_GATE, true, UiHints.NOT_NOW)
	_block(ACTION.LOWER_GRATE, true, UiHints.NOT_NOW)
	_status.text = "Fortification work"
	_economy = economy  # towers and traps: each kind has its own price (_price)
	for action: SiegeCommand.Action in [ACTION.REPAIR, ACTION.UPGRADE_POWER, ACTION.UPGRADE_RANGE]:
		var price := CampaignFort.cost_of(economy, action)
		if action == ACTION.REPAIR:
			price = (
				CampaignTowerRepair.section_price(_preparation, siege, section)
				if _preparation != null
				else CampaignFort.repair_price(economy, section)
			)
		_costs[action] = "\n" + tr("%d gold") % price


func _availability(siege: SiegeBattle, gate: SiegeSegment, squads: Array[SimSquad]) -> void:
	var section := siege.fortress.segments[_section_id]
	var tower := chosen_tower(siege)
	var trap: SiegeTrap = siege.traps.get(section.index)
	var has_sapper := squads.any(func(squad: SimSquad) -> bool: return squad.def.has_tag(&"sapper"))
	var infantry := squads.any(
		func(squad: SimSquad) -> bool: return not squad.def.has_tag(&"cavalry")
	)
	var gate_lost := gate.hp == 0 or gate.captured
	_block(ACTION.OPEN_GATE, gate_lost, UiHints.SECTION_TAKEN)
	_block(ACTION.LOWER_GRATE, gate_lost, UiHints.SECTION_TAKEN)
	var broken := (
		siege.incidents != null
		and siege.incidents.gate_broken
		and gate.index == siege.fortress.gate_index
	)
	_block(ACTION.OPEN_GATE, broken, UiHints.GATE_BROKEN)
	_block(ACTION.LOWER_GRATE, broken, UiHints.GATE_BROKEN)
	var post := siege.fortress.segment(_repair_choice) if _repair_choice >= 0 else section
	_block(ACTION.MOUNT, post.hp == 0, UiHints.SECTION_DOWN)
	_block(ACTION.MOUNT, not infantry, UiHints.NEEDS_INFANTRY)
	_block(ACTION.MOUNT, post.tower_profile != &"", "No free wall positions for this squad.")
	_block(ACTION.REPAIR, not siege.needs_repair(post), UiHints.NO_DAMAGE)
	_block(ACTION.REPAIR, not has_sapper, UiHints.NEEDS_SAPPERS)
	_block(
		ACTION.UPGRADE_POWER,
		not _can_upgrade(tower, section, SiegeTower.Branch.POWER),
		UiHints.NO_TOWER
	)
	_block(
		ACTION.UPGRADE_RANGE,
		not _can_upgrade(tower, section, SiegeTower.Branch.RANGE),
		UiHints.NO_TOWER
	)
	_block(ACTION.IGNITE_TRAP, trap == null or trap.profile.mode != &"tar", UiHints.NO_TAR)
	_block(ACTION.IGNITE_TRAP, squads.is_empty(), UiHints.NO_SQUAD)


func _block(action: int, blocked: bool, reason: String) -> void:
	if blocked:
		_reasons[action] = reason


func _can_upgrade(tower: SiegeTower, section: SiegeSegment, branch: SiegeTower.Branch) -> bool:
	return (
		tower != null
		and tower.hp > 0
		and tower.level < 3
		and not section.captured
		and (tower.branch == SiegeTower.Branch.NONE or tower.branch == branch)
	)


func _describe(siege: SiegeBattle) -> void:
	var section := siege.fortress.segments[_section_id]
	var trap: SiegeTrap = siege.traps.get(section.index)
	var text := PANEL_TEXT.format_section(siege.fortress, section, chosen_tower(siege), trap)
	for label in _section_info:
		label.text = text


func _section_row(page: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	var caption := Label.new()
	caption.text = "Wall section:"
	caption.add_theme_color_override("font_color", Color("9fb0bd"))
	row.add_child(caption)
	page.add_child(row)
	_section_rows.append(row)


func _info(page: Container) -> void:
	var label := Label.new()
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.add_theme_color_override("font_color", Color("c9d3da"))
	page.add_child(label)
	_section_info.append(label)


func _flow(page: VBoxContainer) -> HFlowContainer:
	var row := UiTiles.flow()
	page.add_child(row)
	return row


func _label(body: VBoxContainer, size_px: int) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", size_px)
	body.add_child(label)
	return label


func _show_profile(profile: SiegeProfile, tower: bool) -> void:
	if tower:
		_described_tower = profile
	else:
		_described_trap = profile
	var action := ACTION.BUILD_TOWER if tower else ACTION.BUILD_TRAP
	var card := _tower_card if tower else _trap_card
	card.show_fortification(profile, tower, _price(action, profile).strip_edges())
	card.show_blocker(reason_for(action, profile.id))


func _button(
	row: Container, operation: SiegeCommand.Action, title: String, kind: StringName
) -> void:
	var button := UiTiles.tile(title, "", kind, UiTiles.SMALL_SIZE)
	button.pressed.connect(_emit.bind(operation))
	_buttons[operation] = button
	row.add_child(button)


func _emit(operation: SiegeCommand.Action, profile: StringName = &"") -> void:
	var target := -1
	if operation in SiegeCommand.GATE_ACTIONS:
		target = _active_gate
	elif _repair_choice >= 0 and operation in [ACTION.MOUNT, ACTION.REPAIR, ACTION.UPGRADE_WALL]:
		target = _repair_choice
	elif (
		operation in SiegeCommand.SECTION_ACTIONS
		or operation in [ACTION.DEMOLISH, ACTION.UPGRADE_WALL]
	):
		target = _section_id
	if operation == ACTION.OPEN_GATE and _buttons[operation].text == "Close gate":
		operation = ACTION.CLOSE_GATE
	elif operation == ACTION.LOWER_GRATE and _buttons[operation].text == "Raise grate":
		operation = ACTION.RAISE_GRATE
	if operation in [ACTION.BUILD_TOWER, ACTION.BUILD_TRAP]:
		place_requested.emit(operation, profile)
		return
	var towers := [ACTION.BUILD_TOWER, ACTION.UPGRADE_POWER, ACTION.UPGRADE_RANGE, ACTION.DEMOLISH]
	order_requested.emit(operation, target, profile, _site if operation in towers else -1)
