class_name SiegePanel
extends PanelContainer
## Live fortification status and a compact set of replayable siege actions.

signal order_requested(operation: SiegeCommand.Action, target: int, profile: StringName)

const ACTION := SiegeCommand.Action
const PHASE := SiegeBattle.Phase

## Best endless wave of the signed local record book (0 = none yet).
var endless_record: int = 0
var _status: Label
var _selection: Label
var _notice: Label
var _section := OptionButton.new()
var _engine := OptionButton.new()
var _tower := OptionButton.new()
var _trap := OptionButton.new()
var _buttons: Dictionary[int, Button] = {}
var _engine_revision: int = -1
var _active_gate: int = -1
var _sources: SiegeCatalog
## Why each disabled button is disabled, and the gold price shown in campaign tooltips.
var _reasons: Dictionary[int, String] = {}
var _costs: Dictionary[int, String] = {}


func _ready() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("172028")
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	add_theme_stylebox_override("panel", style)
	var body := VBoxContainer.new()
	add_child(body)
	_status = _label(body, 20)
	var gate := _row(body)
	_button(gate, ACTION.OPEN_GATE, "Open gate")
	_button(gate, ACTION.LOWER_GRATE, "Lower grate")
	_button(gate, ACTION.NIGHT_REPAIR, "Night repairs")
	var sections := _row(body)
	_caption(sections, "Wall")
	sections.add_child(_section)
	_button(sections, ACTION.MOUNT, "Wall walk")
	_button(sections, ACTION.REPAIR, "Repair")
	var towers := _row(body)
	_caption(towers, "Tower")
	towers.add_child(_tower)
	_button(towers, ACTION.BUILD_TOWER, "Build")
	_button(towers, ACTION.UPGRADE_POWER, "+ Power")
	_button(towers, ACTION.UPGRADE_RANGE, "+ Range")
	var traps := _row(body)
	_caption(traps, "Trap")
	traps.add_child(_trap)
	_button(traps, ACTION.BUILD_TRAP, "Place trap")
	_button(traps, ACTION.IGNITE_TRAP, "Light tar")
	var devices := _row(body)
	_caption(devices, "Enemy")
	devices.add_child(_engine)
	_button(devices, ACTION.ATTACK_ENGINE, "Attack")
	_button(devices, ACTION.PUSH, "Push")
	_button(devices, ACTION.IGNITE_ENGINE, "Burn")
	_button(devices, ACTION.COUNTERMINE, "Countermine")
	_selection = _label(body, 17)
	_notice = _label(body, 17)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.custom_minimum_size.y = 36
	for picker: OptionButton in [_section, _engine, _tower, _trap]:
		picker.focus_mode = Control.FOCUS_NONE
	_section.tooltip_text = "The wall section that Wall walk, Repair, towers and traps act on."
	_tower.tooltip_text = "Tower to build on the chosen wall section."
	_trap.tooltip_text = "Trap to place in front of the chosen wall section."
	_engine.tooltip_text = "Enemy siege engine for Attack, Push, Burn and Countermine."


func bind_scenario(siege: SiegeBattle) -> void:
	visible = siege != null
	var previous_section := _section.get_selected_id()
	_section.clear()
	_engine.clear()
	if siege == null:
		return
	if _sources != siege.catalog:
		_sources = siege.catalog
		_tower.clear()
		_trap.clear()
		for profile: SiegeProfile in _sources.towers.values():
			_tower.add_item(tr(profile.title))
			_tower.set_item_metadata(_tower.item_count - 1, profile.id)
		for profile: SiegeProfile in _sources.traps.values():
			_trap.add_item(tr(profile.title))
			_trap.set_item_metadata(_trap.item_count - 1, profile.id)
	for segment in siege.fortress.segments:
		_section.add_item(
			(
				tr("Gate %d") % (segment.index + 1)
				if segment.gate
				else tr("Section %d") % (segment.index + 1)
			),
			segment.index
		)
	_refresh_engines(siege)
	var section_index := _section.get_item_index(previous_section)
	_section.select(section_index if section_index >= 0 else siege.fortress.gate_index)


func update_scenario(world: SimWorld, squads: Array[SimSquad], management: bool = false) -> void:
	var siege := world.siege
	if siege == null:
		return
	if _engine_revision != siege.engine_revision:
		_refresh_engines(siege)
	var phase := siege.phase
	var selected := siege.fortress.segments[_section.get_selected_id()]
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
	_buttons[ACTION.OPEN_GATE].text = "Close gate" if gate.leaves_open else "Open gate"
	_buttons[ACTION.LOWER_GRATE].text = "Lower grate" if gate.grate_raised else "Raise grate"
	_buttons[ACTION.NIGHT_REPAIR].text = (
		tr("Night repair %s") % ("on" if siege.night_repair_enabled() else "off")
	)
	_reasons.clear()
	_costs.clear()
	for action: int in _buttons:
		_block(action, phase != PHASE.ASSAULT, UiHints.NOT_NOW)
	if phase != PHASE.FINISHED:
		_reasons.erase(ACTION.NIGHT_REPAIR)
	if phase == PHASE.ASSAULT:
		_availability(siege, gate, squads)
	if world.supplies != null:
		_campaign_availability(siege, world.db.rules.economy, management)
	for action: int in _buttons:
		var reason: String = _reasons.get(action, "")
		_buttons[action].disabled = not reason.is_empty()
		var hint: String = UiHints.SIEGE.get(action, "")
		_buttons[action].tooltip_text = UiHints.compose(hint, reason) + _costs.get(action, "")
	_describe(siege)


func _refresh_engines(siege: SiegeBattle) -> void:
	var previous := _engine.get_selected_id()
	_engine.clear()
	for engine in siege.machines:
		_engine.add_item(tr(engine.profile.title), engine.id)
	var index := _engine.get_item_index(previous)
	if index >= 0:
		_engine.select(index)
	_engine_revision = siege.engine_revision


func _campaign_availability(
	siege: SiegeBattle, economy: RulesCatalog.Economy, management: bool
) -> void:
	_block(ACTION.NIGHT_REPAIR, true, UiHints.NOT_NOW)
	for operation in SiegeCommand.PREPARATION_ACTIONS:
		_block(operation, not management, UiHints.MORNING_ONLY)
	if not management:
		return
	var section := siege.fortress.segments[_section.get_selected_id()]
	_reasons.erase(ACTION.REPAIR)  # paid with gold in the morning: no sappers needed
	_block(ACTION.REPAIR, not siege.needs_repair(section), UiHints.NO_DAMAGE)
	for action in SiegeCommand.SQUAD_ACTIONS:
		if action != ACTION.REPAIR:
			_block(action, true, UiHints.NOT_NOW)
	_block(ACTION.OPEN_GATE, true, UiHints.NOT_NOW)
	_block(ACTION.LOWER_GRATE, true, UiHints.NOT_NOW)
	_status.text = "Fortification work"
	for action: SiegeCommand.Action in [
		ACTION.REPAIR,
		ACTION.BUILD_TOWER,
		ACTION.BUILD_TRAP,
		ACTION.UPGRADE_POWER,
		ACTION.UPGRADE_RANGE
	]:
		_costs[action] = "\n" + tr("%d gold") % CampaignFort.cost_of(economy, action)


func _availability(siege: SiegeBattle, gate: SiegeSegment, squads: Array[SimSquad]) -> void:
	var section := siege.fortress.segments[_section.get_selected_id()]
	var device := siege.get_machine(_engine.get_selected_id())
	var tower: SiegeTower = siege.towers.get(section.index)
	var trap: SiegeTrap = siege.traps.get(section.index)
	var has_sapper := squads.any(func(squad: SimSquad) -> bool: return squad.def.has_tag(&"sapper"))
	var infantry := squads.any(
		func(squad: SimSquad) -> bool: return not squad.def.has_tag(&"cavalry")
	)
	var engine_available := device != null and device.active()
	var gate_lost := gate.hp == 0 or gate.captured
	_block(ACTION.OPEN_GATE, gate_lost, UiHints.SECTION_TAKEN)
	_block(ACTION.LOWER_GRATE, gate_lost, UiHints.SECTION_TAKEN)
	_block(ACTION.MOUNT, section.hp == 0, UiHints.SECTION_DOWN)
	_block(ACTION.MOUNT, not infantry, UiHints.NEEDS_INFANTRY)
	_block(ACTION.REPAIR, not siege.needs_repair(section), UiHints.NO_DAMAGE)
	_block(ACTION.REPAIR, not has_sapper, UiHints.NEEDS_SAPPERS)
	for action: SiegeCommand.Action in [
		ACTION.COUNTERMINE, ACTION.ATTACK_ENGINE, ACTION.PUSH, ACTION.IGNITE_ENGINE
	]:
		_block(action, not engine_available, UiHints.NO_ENGINE)
	if engine_available:
		_block(ACTION.COUNTERMINE, device.profile.mode != &"dig", UiHints.NO_ENGINE)
		_block(ACTION.PUSH, device.profile.mode != &"access", UiHints.NO_ENGINE)
		_block(ACTION.IGNITE_ENGINE, not device.profile.wood, UiHints.NO_ENGINE)
	_block(ACTION.COUNTERMINE, not has_sapper, UiHints.NEEDS_SAPPERS)
	_block(ACTION.PUSH, not infantry, UiHints.NEEDS_INFANTRY)
	_block(ACTION.ATTACK_ENGINE, squads.is_empty(), UiHints.NO_SQUAD)
	_block(ACTION.IGNITE_ENGINE, squads.is_empty(), UiHints.NO_SQUAD)
	_block(ACTION.BUILD_TOWER, tower != null and tower.hp > 0, UiHints.HAS_TOWER)
	_block(ACTION.BUILD_TOWER, section.captured, UiHints.SECTION_TAKEN)
	_block(ACTION.BUILD_TOWER, section.hp == 0, UiHints.SECTION_DOWN)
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
	_block(ACTION.BUILD_TRAP, trap != null and not trap.spent, UiHints.HAS_TRAP)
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
	var section := siege.fortress.segments[_section.get_selected_id()]
	var tower: SiegeTower = siege.towers.get(section.index)
	var device := siege.get_machine(_engine.get_selected_id())
	var wall_status: String = SiegeSegment.State.keys()[section.state()]
	var engine_state: String = SiegeMachine.State.keys()[device.state] if device != null else ""
	_selection.text = (
		"%s · %d/%d HP · %s"
		% [tr(wall_status.capitalize()), section.hp, section.max_hp, tr(engine_state.capitalize())]
	)
	if section.captured:
		_selection.text += " · captured"
	if tower != null and tower.hp > 0:
		_selection.text += " · %s %d" % [tr(tower.profile.title), tower.level]
	_notice.text = UiText.notice(siege)


func _caption(row: HBoxContainer, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.custom_minimum_size.x = 58
	label.add_theme_color_override("font_color", Color("9fb0bd"))
	row.add_child(label)


func _row(body: VBoxContainer) -> HBoxContainer:
	var row := HBoxContainer.new()
	body.add_child(row)
	return row


func _label(body: VBoxContainer, size_px: int) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", size_px)
	body.add_child(label)
	return label


func _button(row: HBoxContainer, operation: SiegeCommand.Action, title: String) -> void:
	var button := Button.new()
	button.text = title
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(_emit.bind(operation))
	_buttons[operation] = button
	row.add_child(button)


func _emit(operation: SiegeCommand.Action) -> void:
	var target := -1
	var profile: StringName
	if operation in SiegeCommand.GATE_ACTIONS:
		target = _active_gate
	elif operation in SiegeCommand.SECTION_ACTIONS:
		target = _section.get_selected_id()
	elif operation in SiegeCommand.ENGINE_ACTIONS:
		target = _engine.get_selected_id()
	if operation == ACTION.BUILD_TOWER:
		profile = _tower.get_item_metadata(_tower.selected)
	elif operation == ACTION.BUILD_TRAP:
		profile = _trap.get_item_metadata(_trap.selected)
	elif operation == ACTION.OPEN_GATE and _buttons[operation].text == "Close gate":
		operation = ACTION.CLOSE_GATE
	elif operation == ACTION.LOWER_GRATE and _buttons[operation].text == "Raise grate":
		operation = ACTION.RAISE_GRATE
	order_requested.emit(operation, target, profile)
