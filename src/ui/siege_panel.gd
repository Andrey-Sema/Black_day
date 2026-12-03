class_name SiegePanel
extends PanelContainer
## Siege status at the top right (gate, time, threats, the commander's notices), and the
## siege actions sorted into three pages of the command bar's Building section: walls and
## gate, towers, and traps. Each page picks its wall section with buttons. (Enemy engines
## had a page of their own; squads attack one by a right click on it, and the garrison pushes
## off ladders and countermines by itself.)

## [param site]: where on the wall a tower goes or which tower to upgrade (field y, -1: the
## middle of the section).
signal order_requested(operation: SiegeCommand.Action, target: int, profile: StringName, site: int)
## A wall, tower or trap to build on the open field: the battlefield waits for the click.
signal place_requested(operation: SiegeCommand.Action, profile: StringName)

const ACTION := SiegeCommand.Action
const PHASE := SiegeBattle.Phase

## Best endless wave of the signed local record book (0 = none yet).
var endless_record: int = 0
## Command bar pages, filled in _ready() and mounted by BattleHud.
var walls_page := VBoxContainer.new()
var towers_page := VBoxContainer.new()
var traps_page := VBoxContainer.new()
var _status: Label
var _notice: Label
var _buttons: Dictionary[int, Button] = {}
var _tower_buttons: Dictionary[StringName, Button] = {}
var _trap_buttons: Dictionary[StringName, Button] = {}
var _section_rows: Array[HBoxContainer] = []
var _section_buttons: Array[Button] = []
var _section_info: Array[Label] = []
var _tower_row := UiTiles.flow()
var _trap_row := UiTiles.flow()
var _tower_reason := Label.new()
var _tower_card := StatCard.new()
var _walls_card := StatCard.new()
var _trap_card := StatCard.new()
var _trap_reason := Label.new()
var _section_id: int = 0
var _field := FieldModeToggles.new()  ## towers and traps placed by a click on the field
var _site: int = -1  ## the spot on the wall clicked last (WallPopup), -1 for the middle
var _active_gate: int = -1
var _sources: SiegeCatalog
## Why each disabled button is disabled, and the gold price shown in campaign tooltips.
var _reasons: Dictionary[int, String] = {}
var _costs: Dictionary[int, String] = {}
var _economy: RulesCatalog.Economy  ## set while fortification work is for sale
var _gold: int = -1
var _described_tower: SiegeProfile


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
	_notice = _label(body, 17)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_build_walls()
	_build_towers()
	_build_traps()
	_build_reasons()


## Pages never mounted in a command bar (tests, a panel without a HUD) go with the panel.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for page: Variant in [walls_page, towers_page, traps_page]:
			if is_instance_valid(page) and (page as Node).get_parent() == null:
				(page as Node).free()


func _build_reasons() -> void:
	for label: Label in [_tower_reason, _trap_reason]:
		label.add_theme_color_override("font_color", Color("e0b45f"))
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _build_walls() -> void:
	var column := _with_card(walls_page, _walls_card)
	var gate := _flow(column)
	var wall := UiIcons.section(&"walls")
	for entry: Array in [
		[ACTION.OPEN_GATE, "Open gate", &"gate", wall],
		[ACTION.LOWER_GRATE, "Lower grate", &"gate", wall],
		[ACTION.MOUNT, "Wall walk", &"squads", UiIcons.section(&"infantry")],
		[ACTION.REPAIR, "Repair", &"repair", UiIcons.section(&"wall_piece")],
		[ACTION.NIGHT_REPAIR, "Night repairs", &"repair", UiIcons.section(&"wall_piece")],
	]:
		var action: SiegeCommand.Action = entry[0]
		var title: String = entry[1]
		var kind: StringName = entry[2]
		var picture: Texture2D = entry[3]
		_button(gate, action, title, kind)
		UiTiles.set_icon(_buttons[action], picture)
		_buttons[action].mouse_entered.connect(
			_explain.bind(_walls_card, title, kind, UiHints.SIEGE[action], picture)
		)
	var field := _flow(column)
	for entry: Array in [[SiegeCommand.WALL_ALONG, "Wall ↕"], [SiegeCommand.WALL_ACROSS, "Wall ↔"]]:
		var piece := UiTiles.tile(str(entry[1]), "", &"build", UiTiles.SMALL_SIZE)
		piece.tooltip_text = UiHints.FIELD_WALL
		UiTiles.set_icon(piece, UiIcons.section(&"wall_piece"))
		piece.pressed.connect(place_requested.emit.bind(ACTION.BUILD_WALL, entry[0]))
		piece.mouse_entered.connect(
			_explain.bind(_walls_card, entry[1], &"build", UiHints.FIELD_WALL, piece.icon)
		)
		field.add_child(piece)
	_info(column)
	_buttons[ACTION.OPEN_GATE].mouse_entered.emit()


## The page's section picker, then a column of tiles with [param card] beside it.
func _with_card(page: VBoxContainer, card: StatCard) -> VBoxContainer:
	_section_row(page)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	page.add_child(body)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(column)
	body.add_child(card)
	return column


## Shows on [param card] what a plain action is for (the card sits beside the tiles, so the
## player reads it at once instead of waiting for a tooltip).
func _explain(
	card: StatCard, title: String, kind: StringName, why: String, picture: Texture2D
) -> void:
	card.show_entry(tr(title), "", kind, tr("Walls & gate"), [], tr(why), picture)


func _build_towers() -> void:
	var column := _with_card(towers_page, _tower_card)
	column.add_child(_field.make())
	column.add_child(_tower_row)
	column.add_child(_tower_reason)
	var upgrades := UiTiles.flow()
	column.add_child(upgrades)
	_button(upgrades, ACTION.UPGRADE_POWER, "+ Power", &"upgrade")
	_button(upgrades, ACTION.UPGRADE_RANGE, "+ Range", &"upgrade")
	_info(upgrades)


func _build_traps() -> void:
	var column := _with_card(traps_page, _trap_card)
	column.add_child(_field.make())
	column.add_child(_trap_row)
	column.add_child(_trap_reason)
	_button(_trap_row, ACTION.IGNITE_TRAP, "Light tar", &"danger")
	var why := UiHints.SIEGE[ACTION.IGNITE_TRAP]
	_buttons[ACTION.IGNITE_TRAP].mouse_entered.connect(
		_explain.bind(_trap_card, "Light tar", &"danger", why, UiIcons.trap(&"tar"))
	)
	_info(column)


func bind_scenario(siege: SiegeBattle) -> void:
	visible = siege != null
	if siege == null:
		return
	if _sources != siege.catalog:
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
			button.text = (
				tr("Gate %d") % (segment.index + 1) if segment.gate else str(segment.index + 1)
			)
			button.tooltip_text = _section_name(segment)
			button.custom_minimum_size = Vector2(34, 28)
			UiTiles.paint(button, &"gate" if segment.gate else &"neutral")
			button.toggle_mode = true
			button.focus_mode = Control.FOCUS_NONE
			button.pressed.connect(_choose_section.bind(segment.index))
			row.add_child(button)
			_section_buttons.append(button)
	if _section_id >= siege.fortress.segments.size():
		_section_id = siege.fortress.gate_index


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
	for profile: SiegeProfile in profiles.values():
		var button := UiTiles.tile(
			tr(profile.title), "", &"build" if tower else &"traps", UiTiles.SMALL_SIZE
		)
		button.pressed.connect(_emit.bind(operation, profile.id))
		row.add_child(button)
		row.move_child(button, buttons.size())
		buttons[profile.id] = button
		var picture := UiIcons.tower(profile.id) if tower else UiIcons.trap(profile.mode)
		UiTiles.set_icon(button, picture)
		button.mouse_entered.connect(_show_profile.bind(profile, tower))
	if not profiles.is_empty():
		_show_profile(profiles.values()[0] as SiegeProfile, tower)


## Why [param action] is unavailable now ("" when it is available), for other views of the
## same actions such as the wall popup.
func reason_for(action: SiegeCommand.Action, profile: StringName = &"") -> String:
	var reason: String = _reasons.get(action, "")
	if reason.is_empty() and action == ACTION.BUILD_TOWER and _gold >= 0:
		var price := tower_cost(profile)
		if price > _gold:
			return tr("This work costs %d gold.") % price
	return reason


## The tooltip the panel shows for [param action] (or for building tower [param profile]).
func tip(action: SiegeCommand.Action, profile: StringName = &"") -> String:
	if not profile.is_empty() and _tower_buttons.has(profile):
		return _tower_buttons[profile].tooltip_text
	return _buttons[action].tooltip_text if _buttons.has(action) else ""


func request(action: SiegeCommand.Action, profile: StringName = &"") -> void:
	_emit(action, profile)


func tower_title(id: StringName) -> String:
	return _sources.towers[id].title if _sources != null and _sources.towers.has(id) else ""


func tower_cost(id: StringName) -> int:
	if _economy == null or _sources == null or not _sources.towers.has(id):
		return 0
	return CampaignFort.cost_of(_economy, ACTION.BUILD_TOWER, _sources.towers[id])


func tower_profiles() -> Array[StringName]:
	return _tower_buttons.keys()


func selected_section() -> int:
	return _section_id


func choose_section(index: int) -> void:
	_choose_section(index)


## Chooses wall section [param index] and the spot [param site] on it (field y).
func choose_site(index: int, site: int) -> void:
	_choose_section(index)
	_site = site


func selected_site() -> int:
	return _site


## The tower the chosen spot refers to: the one near the clicked spot, else on the section.
func chosen_tower(siege: SiegeBattle) -> SiegeTower:
	return siege.tower_near(_site) if _site >= 0 else siege.tower_on(_section_id)


func _choose_section(index: int) -> void:
	_section_id = index
	_site = -1
	_mark_sections()


func _mark_sections() -> void:
	for button in _section_buttons:
		var index := _section_buttons.find(button)
		var count := maxi(1, _section_buttons.size() / maxi(1, _section_rows.size()))
		button.set_pressed_no_signal(index % count == _section_id)


func update_scenario(
	world: SimWorld, squads: Array[SimSquad], management: bool = false, gold: int = -1
) -> void:
	var siege := world.siege
	if siege == null:
		return
	_mark_sections()
	var phase := siege.phase
	var selected := siege.fortress.segments[_section_id]
	var gate := selected if selected.gate else siege.fortress.segments[siege.fortress.gate_index]
	_active_gate = gate.index
	var gate_state: String = SiegeSegment.GateState.keys()[gate.gate_state()]
	var heading := gate_state.capitalize()
	if phase == PHASE.NIGHT:
		heading = "Night repairs"
	elif phase == PHASE.FINISHED:
		heading = "Keep defended" if siege.winner == 0 else "Keep lost"
	var deadline := siege.night_end if phase == PHASE.NIGHT else siege.assault_end
	var time := (
		ceili(float(maxi(0, deadline - world.tick)) / SimWorld.TICK_RATE)
		if phase != PHASE.FINISHED
		else 0
	)
	_status.text = (
		tr("%s   ·   %ds   ·   %d threats") % [tr(heading), time, siege.active_engine_count()]
	)
	if world.commander != null and world.commander.endless:
		_status.text = UiText.wave(world.commander, endless_record)
	_status.text += "\n" + tr("Castle %d/%d") % [siege.keep.hp, siege.keep.max_hp]
	if siege.keep.hold_left() > 0:
		_status.text += "   ·   " + tr("enemy at the castle: %d s") % siege.keep.hold_left()
	_buttons[ACTION.OPEN_GATE].text = "Close gate" if gate.leaves_open else "Open gate"
	_buttons[ACTION.LOWER_GRATE].text = "Lower grate" if gate.grate_raised else "Raise grate"
	_buttons[ACTION.NIGHT_REPAIR].text = (
		tr("Night repair %s") % ("on" if siege.night_repair_enabled() else "off")
	)
	# A campaign battle has no night phase.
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
	_gold = gold if _economy != null else -1
	if previous_economy != _economy and _described_tower != null:
		_show_profile(_described_tower, true)
	for action: int in _buttons:
		var reason: String = _reasons.get(action, "")
		_buttons[action].disabled = not reason.is_empty()
		var hint: String = UiHints.SIEGE.get(action, "")
		_buttons[action].tooltip_text = UiHints.compose(hint, reason) + _costs.get(action, "")
	_profile_state(_tower_buttons, ACTION.BUILD_TOWER, _sources.towers, UiHints.TOWERS)
	_profile_state(_trap_buttons, ACTION.BUILD_TRAP, _sources.traps, UiHints.TRAPS)
	_describe(siege)


func _profile_state(
	buttons: Dictionary[StringName, Button],
	operation: SiegeCommand.Action,
	profiles: Dictionary,
	hints: Dictionary[StringName, String]
) -> void:
	var reason: String = _reasons.get(operation, "")
	var line := _tower_reason if operation == ACTION.BUILD_TOWER else _trap_reason
	line.text = tr(reason)
	line.visible = not reason.is_empty()
	for id: StringName in buttons:
		var profile: SiegeProfile = profiles[id]
		var hint: String = hints.get(profile.mode, UiHints.SIEGE[operation])
		if hints == UiHints.TOWERS:
			hint = UiHints.TOWER_ROLES.get(profile.id, hint)
		var blocked := reason_for(operation, id)
		if operation == ACTION.BUILD_TOWER:
			var price := tower_cost(id)
			var label := tr(profile.title) + ("\n" + tr("%d g") % price if price > 0 else "")
			if buttons[id].text != label:
				buttons[id].text = label
				UiTiles.fit(buttons[id])
		buttons[id].disabled = not blocked.is_empty()
		buttons[id].tooltip_text = UiHints.compose(hint, blocked) + _price(operation, profile)


## "\n<price> gold" of building [param profile] while fortification work is for sale, else "".
func _price(operation: SiegeCommand.Action, profile: SiegeProfile) -> String:
	if _economy == null:
		return ""
	return "\n" + tr("%d gold") % CampaignFort.cost_of(_economy, operation, profile)


func _campaign_availability(
	siege: SiegeBattle, economy: RulesCatalog.Economy, management: bool
) -> void:
	_block(ACTION.NIGHT_REPAIR, true, UiHints.NOT_NOW)
	for operation in SiegeCommand.PREPARATION_ACTIONS:
		_block(operation, not management, UiHints.MORNING_ONLY)
	if not management:
		return
	var section := siege.fortress.segments[_section_id]
	_reasons.erase(ACTION.REPAIR)  # paid with gold in the morning: no sappers needed
	_block(ACTION.REPAIR, not siege.needs_repair(section), UiHints.NO_DAMAGE)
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
			price = CampaignFort.repair_price(economy, section)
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
	var broken := siege.incidents != null and siege.incidents.gate_broken
	_block(ACTION.OPEN_GATE, broken, UiHints.GATE_BROKEN)
	_block(ACTION.LOWER_GRATE, broken, UiHints.GATE_BROKEN)
	_block(ACTION.MOUNT, section.hp == 0, UiHints.SECTION_DOWN)
	_block(ACTION.MOUNT, not infantry, UiHints.NEEDS_INFANTRY)
	_block(ACTION.REPAIR, not siege.needs_repair(section), UiHints.NO_DAMAGE)
	_block(ACTION.REPAIR, not has_sapper, UiHints.NEEDS_SAPPERS)
	var blocker := siege.tower_blocker(_site if _site >= 0 else SiegeBattle.default_site(section))
	var on_wall := not _field.on  # a spot on the field is checked when it is clicked
	_block(ACTION.BUILD_TOWER, on_wall and not blocker.is_empty(), UiHints.SECTION_DOWN)
	_block(ACTION.BUILD_TOWER, on_wall and blocker == SiegeBattle.TOO_CLOSE, UiHints.HAS_TOWER)
	_block(ACTION.BUILD_TOWER, on_wall and section.captured, UiHints.SECTION_TAKEN)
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
	_block(ACTION.BUILD_TRAP, on_wall and trap != null and not trap.spent, UiHints.HAS_TRAP)
	_block(ACTION.BUILD_TRAP, section.captured, UiHints.SECTION_TAKEN)
	_block(ACTION.IGNITE_TRAP, trap == null or trap.profile.mode != &"tar", UiHints.NO_TAR)
	_block(ACTION.IGNITE_TRAP, squads.is_empty(), UiHints.NO_SQUAD)


## Disables [param action] for [param reason] when [param blocked]; the last reason wins.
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
	var tower := chosen_tower(siege)
	var trap: SiegeTrap = siege.traps.get(section.index)
	var wall_status: String = SiegeSegment.State.keys()[section.state()]
	var text := (
		"%s · %s · %d/%d HP"
		% [_section_name(section), tr(wall_status.capitalize()), section.hp, section.max_hp]
	)
	if section.captured:
		text += " · " + tr("captured")
	text += (
		" · "
		+ (
			tr("%s, level %d") % [tr(tower.profile.title), tower.level]
			if tower != null and tower.hp > 0
			else tr("no tower")
		)
	)
	text += " · " + (tr(trap.profile.title) if trap != null and not trap.spent else tr("no trap"))
	for label in _section_info:
		label.text = text
	_notice.text = UiText.notice(siege)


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


## The tower card for [param profile]: what a new tower of this kind does.
## The card of a tower (on the towers page) or a trap (on the traps page).
func _show_profile(profile: SiegeProfile, tower: bool) -> void:
	var rows: Array = [[tr("Damage"), str(profile.damage)], [tr("Reach"), "%.0f" % profile.reach]]
	if tower:
		_described_tower = profile
		rows.append([tr("Reload"), tr("%.1fs") % (float(profile.period) / SimWorld.TICK_RATE)])
		rows.append([tr("Health"), str(profile.hp)])
	if profile.splash > 0.0:
		rows.append([tr("Splash"), "%.0f" % profile.splash])
	if tower and profile.damage > 0:
		rows.append([tr("Armour pierce"), "%d%%" % roundi(profile.pierce * 100.0)])
	var hints := UiHints.TOWERS if tower else UiHints.TRAPS
	var hint: String = hints.get(profile.mode, "")
	if tower:
		hint = UiHints.TOWER_ROLES.get(profile.id, hint)
	var action := ACTION.BUILD_TOWER if tower else ACTION.BUILD_TRAP
	var price := _price(action, profile).strip_edges()
	var card := _tower_card if tower else _trap_card
	var picture := UiIcons.tower(profile.id) if tower else UiIcons.trap(profile.mode)
	var kind := &"build" if tower else &"traps"
	var subtitle := tr("Tower") if tower else tr("Trap")
	card.show_entry(tr(profile.title), price, kind, subtitle, rows, tr(hint), picture)


func _section_name(segment: SiegeSegment) -> String:
	return tr("Gate %d" if segment.gate else "Section %d") % (segment.index + 1)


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
	elif operation in SiegeCommand.SECTION_ACTIONS or operation == ACTION.DEMOLISH:
		target = _section_id
	if operation == ACTION.OPEN_GATE and _buttons[operation].text == "Close gate":
		operation = ACTION.CLOSE_GATE
	elif operation == ACTION.LOWER_GRATE and _buttons[operation].text == "Raise grate":
		operation = ACTION.RAISE_GRATE
	if _field.on and operation in [ACTION.BUILD_TOWER, ACTION.BUILD_TRAP]:
		place_requested.emit(operation, profile)
		return
	var towers := [ACTION.BUILD_TOWER, ACTION.UPGRADE_POWER, ACTION.UPGRADE_RANGE, ACTION.DEMOLISH]
	order_requested.emit(operation, target, profile, _site if operation in towers else -1)
