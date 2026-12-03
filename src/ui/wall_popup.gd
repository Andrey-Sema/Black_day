class_name WallPopup
extends PanelContainer
## Shows the condition and upkeep of a wall section or field work. Clicks on soldiers still
## select them directly. The list also selects defenders when the wall is crowded.

signal squads_selected(ids: PackedInt32Array)
signal work_requested(action: SiegeCommand.Action, point: Vector2)

const ACTION := SiegeCommand.Action

var siege_panel: SiegePanel
var _title := Label.new()
var _state := Label.new()
var _actions := HFlowContainer.new()
var _squads_caption := Label.new()
var _squads := HFlowContainer.new()
var _buttons: Dictionary[int, Button] = {}
var _work_point := Vector2.INF
var _reinforce := Button.new()
var _field_repair := Button.new()
var _squad_ids: Array[PackedInt32Array] = []
## Tears the section's tower down for part of its price (between campaign battles).
var _demolish := Button.new()


func _ready() -> void:
	visible = false
	custom_minimum_size.x = 430
	var style := StyleBoxFlat.new()
	style.bg_color = Color("172028")
	style.border_color = Color("c8a45a")
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(10)
	add_theme_stylebox_override("panel", style)
	var body := VBoxContainer.new()
	add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	_title.add_theme_font_size_override("font_size", 19)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	var close := Button.new()
	close.text = "✕"
	close.tooltip_text = "Close (Esc)"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(hide)
	header.add_child(close)
	_state.add_theme_color_override("font_color", Color("c9d3da"))
	body.add_child(_state)
	body.add_child(_actions)
	for entry: Array in [
		[ACTION.REPAIR, "Repair"],
		[ACTION.UPGRADE_POWER, "+ Power"],
		[ACTION.UPGRADE_RANGE, "+ Range"],
		[ACTION.MOUNT, "Send selected up"],
	]:
		var action: int = entry[0]
		var button := Button.new()
		button.text = str(entry[1])
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(_request.bind(action))
		_actions.add_child(button)
		_buttons[action] = button
	_demolish.focus_mode = Control.FOCUS_NONE
	_demolish.tooltip_text = "Tear the tower down: 70% of its price comes back, less if damaged."
	_demolish.pressed.connect(_request.bind(ACTION.DEMOLISH))
	_actions.add_child(_demolish)
	_reinforce.focus_mode = Control.FOCUS_NONE
	_reinforce.pressed.connect(_request.bind(ACTION.UPGRADE_WALL))
	_actions.add_child(_reinforce)
	_field_repair.focus_mode = Control.FOCUS_NONE
	_field_repair.pressed.connect(_request.bind(ACTION.REPAIR_FIELD_WALL))
	_actions.add_child(_field_repair)
	_squads_caption.text = "Defenders on this section:"
	_squads_caption.add_theme_color_override("font_color", Color("9fb0bd"))
	body.add_child(_squads_caption)
	body.add_child(_squads)


## A click on the wall (not on a soldier standing on it) opens the popup for that section.
## Soldiers win: clicking an archer on the wall still selects the archers. True when opened.
func try_open(world: SimWorld, point: Vector2, at: Vector2, viewport_size: Vector2) -> bool:
	if world.siege == null or world.attacker_controlled:
		return false
	if Selection.unit_at(world.units, point, BattleSpace.PROJECTION, 1.0, 0) != null:
		return false
	var siege := world.siege
	var field_wall := FieldWorksArt.pick_wall(siege, point)
	var field_tower := FieldWorksArt.pick_tower(siege, point)
	if field_wall != null or field_tower != null:
		_work_point = field_tower.ground if field_tower != null else field_wall.center
		_position(at, viewport_size)
		return true
	var index := section_at(siege, point)
	if index >= 0:
		open(index, at, viewport_size, site_at(world.siege, point))
	return index >= 0


## Opens the popup for wall section [param index] next to [param at] (viewport pixels), for
## the spot [param site] on it (field y; -1: the middle of the section).
func open(index: int, at: Vector2, viewport_size: Vector2, site: int = -1) -> void:
	_work_point = Vector2.INF
	siege_panel.choose_site(index, site)
	_position(at, viewport_size)


func _position(at: Vector2, viewport_size: Vector2) -> void:
	visible = true
	reset_size()
	var spot := at + Vector2(24.0, -40.0)
	spot.x = clampf(spot.x, 8.0, viewport_size.x - size.x - 8.0)
	spot.y = clampf(spot.y, 60.0, viewport_size.y - size.y - 260.0)
	position = spot


## Refreshes the section's state and which actions are available. [param campaign]: the
## campaign between battles (towers can be demolished), or null.
func refresh(world: SimWorld, campaign: CampaignState = null) -> void:
	if not visible or world.siege == null:
		visible = false
		return
	var siege := world.siege
	if _work_point.is_finite():
		_refresh_field(siege, campaign)
		return
	_field_repair.hide()
	var section := siege.fortress.segments[siege_panel.selected_section()]
	var tower := siege_panel.chosen_tower(siege)
	var has_tower := tower != null and tower.hp > 0
	_title.text = (
		tr("Gate %d") % (section.index + 1)
		if section.gate
		else tr("Section %d") % (section.index + 1)
	)
	_state.text = tr("Wall %d/%d HP") % [section.hp, section.max_hp]
	_state.text += " · " + tr("Level %d") % section.level
	if not section.gate:
		var taken := siege.works.defenders_on(world, section.index)
		var capacity := siege.works.rampart_capacity(section) if section.hp > 0 else 0
		_state.text += " · " + tr("%d/%d defenders") % [taken, capacity]
	_reinforce.visible = (
		campaign != null and not section.gate and section.hp > 0 and section.level == 1
	)
	_reinforce_label(siege, campaign)
	if has_tower:
		_state.text += " · " + tr("%s, level %d") % [tr(tower.profile.title), tower.level]
	if section.captured:
		_state.text += " · " + tr("captured")
	for action: int in _buttons:
		var button := _buttons[action]
		var upgrade := action in [ACTION.UPGRADE_POWER, ACTION.UPGRADE_RANGE]
		button.visible = has_tower or not upgrade
		button.disabled = not siege_panel.reason_for(action).is_empty()
		button.tooltip_text = siege_panel.tip(action)
	var tower_kept := tower != null and campaign != null
	_demolish.visible = tower_kept
	if tower_kept:
		var economy := campaign.economy
		var percent := CampaignDemolition.refund_percent(
			economy, tower.hp, tower.max_hp(siege.catalog)
		)
		var refund := CampaignDemolition.tower_price(campaign, economy, tower) * percent / 100
		_demolish.text = tr("Demolish · +%d g") % refund
	_refresh_squads(world, section.index)


func _request(action: SiegeCommand.Action) -> void:
	if _work_point.is_finite():
		work_requested.emit(action, _work_point)
	else:
		siege_panel.request(action)


func _reinforce_label(siege: SiegeBattle, campaign: CampaignState) -> void:
	if campaign == null:
		return
	var cost := campaign.economy.wall_upgrade_cost
	var bonus := roundi(siege.catalog.number("wall_upgrade_hp"))
	_reinforce.text = tr("Reinforce · +%d HP · %d g") % [bonus, cost]
	_reinforce.disabled = campaign.gold < cost


func _refresh_field(siege: SiegeBattle, campaign: CampaignState) -> void:
	var wall := siege.works.wall_at(_work_point)
	var tower := siege.works.tower_at(_work_point, 0.0)
	_squads_caption.hide()
	_squads.hide()
	_buttons[ACTION.MOUNT].hide()
	_buttons[ACTION.REPAIR].hide()
	_demolish.hide()
	if wall == null and tower == null:
		hide()
		return
	_reinforce.visible = wall != null and wall.level == 1 and campaign != null
	_field_repair.visible = wall != null and campaign != null
	_reinforce_label(siege, campaign)
	for action: SiegeCommand.Action in [ACTION.UPGRADE_POWER, ACTION.UPGRADE_RANGE]:
		var button := _buttons[action]
		var branch := (
			SiegeTower.Branch.POWER if action == ACTION.UPGRADE_POWER else SiegeTower.Branch.RANGE
		)
		button.visible = tower != null
		button.disabled = (
			tower == null
			or tower.level >= 3
			or tower.branch not in [SiegeTower.Branch.NONE, branch]
		)
		if tower != null and campaign != null:
			var cost := CampaignFort.cost_of(campaign.economy, action)
			button.disabled = button.disabled or campaign.gold < cost
	if wall != null:
		_title.text = tr("Field wall")
		_state.text = (
			tr("Wall %d/%d HP") % [wall.hp, wall.max_hp] + " · " + tr("Level %d") % wall.level
		)
		if campaign != null:
			var price := Doctrine.discount(campaign, "repair_percent", campaign.economy.repair_cost)
			_field_repair.text = tr("Repair · %d g") % price
			_field_repair.disabled = wall.hp >= wall.max_hp or campaign.gold < price
	else:
		_title.text = tr(tower.profile.title)
		_state.text = (
			tr("%d/%d HP · Level %d") % [tower.hp, tower.max_hp(siege.catalog), tower.level]
		)


func _refresh_squads(world: SimWorld, index: int) -> void:
	_squads.show()
	var groups: Dictionary[StringName, PackedInt32Array] = {}
	var soldiers: Dictionary[StringName, int] = {}
	for squad in world.squads:
		if squad.team == 0 and squad.is_alive() and squad.wall_section == index:
			var ids: PackedInt32Array = groups.get(squad.def.id, PackedInt32Array())
			ids.append(squad.id)
			groups[squad.def.id] = ids
			soldiers[squad.def.id] = soldiers.get(squad.def.id, 0) + squad.members.size()
	var kinds := groups.keys()
	kinds.sort()
	_squads_caption.visible = not kinds.is_empty()
	while _squads.get_child_count() > kinds.size():
		var last := _squads.get_child(_squads.get_child_count() - 1)
		_squads.remove_child(last)
		last.queue_free()
	_squad_ids.resize(kinds.size())
	for i in kinds.size():
		if i >= _squads.get_child_count():
			var button := Button.new()
			button.focus_mode = Control.FOCUS_NONE
			button.tooltip_text = "Select these squads"
			button.pressed.connect(func() -> void: squads_selected.emit(_squad_ids[i]))
			_squads.add_child(button)
		var kind: StringName = kinds[i]
		_squad_ids[i] = groups[kind]
		var label := _squads.get_child(i) as Button
		label.text = "%s ×%d · %d" % [UiText.unit(kind), groups[kind].size(), soldiers[kind]]


## The wall section under [param point] (battlefield canvas coordinates), destroyed ones
## included, or -1 off the wall.
static func section_at(siege: SiegeBattle, point: Vector2) -> int:
	var site := site_at(siege, point)
	return siege.fortress.section_at(site).index if site >= 0 else -1


## The spot on the wall under [param point] (battlefield canvas) as a field y: a tower's own
## site, a tower platform inside the wall, or the wall walk; -1 off the wall.
static func site_at(siege: SiegeBattle, point: Vector2) -> int:
	var wall := siege.fortress
	var tower := MarchFortress.pick_tower(siege, point)
	if tower != null:
		return tower.site
	var platform := MarchFortress.platform_y(wall, point)
	if not is_nan(platform):
		return roundi(platform)
	if absf(point.x - wall.x) > wall.half_width + 10.0:
		return -1
	for elevation: float in [wall.height * BattleSpace.HEIGHT, 0.0]:
		var world_y := (point.y + elevation) / BattleSpace.DEPTH
		if world_y >= wall.bounds.position.y and world_y <= wall.bounds.end.y:
			return roundi(world_y)
	return -1
