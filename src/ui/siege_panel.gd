class_name SiegePanel
extends PanelContainer
## Live fortification status and a compact set of replayable siege actions.

signal order_requested(operation: SiegeCommand.Action, target: int, profile: StringName)

const ACTION := SiegeCommand.Action
const PHASE := SiegeBattle.Phase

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


func _ready() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("222721ed")
	style.border_color = Color("a48d60")
	style.border_width_top = 2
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
	sections.add_child(_section)
	_button(sections, ACTION.MOUNT, "Wall walk")
	_button(sections, ACTION.REPAIR, "Repair")
	var towers := _row(body)
	towers.add_child(_tower)
	_button(towers, ACTION.BUILD_TOWER, "Build")
	_button(towers, ACTION.UPGRADE_POWER, "+ Power")
	_button(towers, ACTION.UPGRADE_RANGE, "+ Range")
	var traps := _row(body)
	traps.add_child(_trap)
	_button(traps, ACTION.BUILD_TRAP, "Place trap")
	_button(traps, ACTION.IGNITE_TRAP, "Light tar")
	var devices := _row(body)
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


func select_site(siege: SiegeBattle, point: Vector2) -> void:
	if not visible or siege == null:
		return
	var index := MarchFortress.pick_site(siege.fortress, point)
	if index >= 0:
		_section.select(_section.get_item_index(index))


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
		_status.text = UiText.wave(world.commander)
	_buttons[ACTION.OPEN_GATE].text = "Close gate" if gate.leaves_open else "Open gate"
	_buttons[ACTION.LOWER_GRATE].text = "Lower grate" if gate.grate_raised else "Raise grate"
	_buttons[ACTION.NIGHT_REPAIR].text = (
		tr("Night repair %s") % ("on" if siege.night_repair_enabled() else "off")
	)
	for action: int in _buttons:
		_buttons[action].disabled = phase != PHASE.ASSAULT
	_buttons[ACTION.NIGHT_REPAIR].disabled = phase == PHASE.FINISHED
	if phase == PHASE.ASSAULT:
		_availability(siege, gate, squads)
	if world.supplies != null:
		_campaign_availability(siege, management)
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


func _campaign_availability(siege: SiegeBattle, management: bool) -> void:
	_buttons[ACTION.NIGHT_REPAIR].disabled = true
	for operation in SiegeCommand.PREPARATION_ACTIONS:
		_buttons[operation].disabled = not management or _buttons[operation].disabled
	if not management:
		return
	var section := siege.fortress.segments[_section.get_selected_id()]
	_buttons[ACTION.REPAIR].disabled = not siege.needs_repair(section)
	for action in SiegeCommand.SQUAD_ACTIONS:
		if action != ACTION.REPAIR:
			_buttons[action].disabled = true
	_buttons[ACTION.OPEN_GATE].disabled = true
	_buttons[ACTION.LOWER_GRATE].disabled = true
	_status.text = "Fortification work"
	_buttons[ACTION.REPAIR].tooltip_text = "%d gold" % CampaignFort.REPAIR_COST
	_buttons[ACTION.BUILD_TOWER].tooltip_text = "%d gold" % CampaignFort.TOWER_COST
	_buttons[ACTION.BUILD_TRAP].tooltip_text = "%d gold" % CampaignFort.TRAP_COST
	for action: SiegeCommand.Action in [ACTION.UPGRADE_POWER, ACTION.UPGRADE_RANGE]:
		_buttons[action].tooltip_text = "%d gold" % CampaignFort.UPGRADE_COST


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
	_buttons[ACTION.OPEN_GATE].disabled = gate.hp == 0 or gate.captured
	_buttons[ACTION.LOWER_GRATE].disabled = gate.hp == 0 or gate.captured
	_buttons[ACTION.MOUNT].disabled = not infantry or section.hp == 0
	_buttons[ACTION.REPAIR].disabled = not has_sapper or not siege.needs_repair(section)
	_buttons[ACTION.COUNTERMINE].disabled = (
		not has_sapper or not engine_available or device.profile.mode != &"dig"
	)
	_buttons[ACTION.ATTACK_ENGINE].disabled = squads.is_empty() or not engine_available
	_buttons[ACTION.PUSH].disabled = (
		not infantry or not engine_available or device.profile.mode != &"access"
	)
	_buttons[ACTION.IGNITE_ENGINE].disabled = (
		squads.is_empty() or not engine_available or not device.profile.wood
	)
	_buttons[ACTION.BUILD_TOWER].disabled = (
		section.hp == 0 or section.captured or (tower != null and tower.hp > 0)
	)
	_buttons[ACTION.UPGRADE_POWER].disabled = not _can_upgrade(
		tower, section, SiegeTower.Branch.POWER
	)
	_buttons[ACTION.UPGRADE_RANGE].disabled = not _can_upgrade(
		tower, section, SiegeTower.Branch.RANGE
	)
	_buttons[ACTION.BUILD_TRAP].disabled = section.captured or (trap != null and not trap.spent)
	_buttons[ACTION.IGNITE_TRAP].disabled = (
		squads.is_empty() or trap == null or trap.profile.mode != &"tar"
	)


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
	_notice.text = (
		siege.warning_log[siege.warning_log.size() - 1] if not siege.warning_log.is_empty() else ""
	)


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
