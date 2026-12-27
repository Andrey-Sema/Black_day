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
var _ring_section: int = -1
var _ring_door := Button.new()
var _ring_grate := Button.new()
var _door_order := ACTION.OPEN_GATE
var _grate_order := ACTION.LOWER_GRATE
var _reinforce := Button.new()
var _field_repair := Button.new()
var _squad_ids: Array[PackedInt32Array] = []
## Tears down the chosen tower or field wall between campaign battles.
var _demolish := Button.new()
var _sell_wall := Button.new()


func _ready() -> void:
	visible = false
	custom_minimum_size.x = 430
	var style := UiTheme.panel_style(10.0, 0.96, true, 2)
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
	_sell_wall.focus_mode = Control.FOCUS_NONE
	_sell_wall.pressed.connect(_request_wall_sale)
	_actions.add_child(_sell_wall)
	_reinforce.focus_mode = Control.FOCUS_NONE
	_reinforce.pressed.connect(_request.bind(ACTION.UPGRADE_WALL))
	_actions.add_child(_reinforce)
	_field_repair.focus_mode = Control.FOCUS_NONE
	_field_repair.pressed.connect(_request.bind(ACTION.REPAIR_FIELD_WALL))
	_actions.add_child(_field_repair)
	for button: Button in [_ring_door, _ring_grate]:
		button.focus_mode = Control.FOCUS_NONE
		button.hide()
		_actions.add_child(button)
	_ring_door.pressed.connect(func() -> void: _request_gate(_door_order))
	_ring_grate.pressed.connect(func() -> void: _request_gate(_grate_order))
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
	if field_wall != null:
		_work_point = field_wall.center
		_ring_section = -1
		_position(at, viewport_size)
		return true
	var piece := _breach_gate_at(siege.fortress, point)
	if piece == null:
		piece = rampart_at(siege, point)
	if piece != null and piece.index >= siege.fortress.segments.size():
		_work_point = Vector2.INF
		_ring_section = piece.index
		siege_panel.choose_perimeter(piece.index, piece.gate)
		_position(at, viewport_size)
		return true
	var index := piece.index if piece != null else section_at(siege, point)
	if index >= 0:
		var site := site_at(siege, point)
		if site >= 0 and siege.fortress.section_at(site).index != index:
			site = -1
		open(index, at, viewport_size, site)
	return index >= 0


## Opens the popup for wall section [param index] next to [param at] (viewport pixels), for
## the spot [param site] on it (field y; -1: the middle of the section).
func open(index: int, at: Vector2, viewport_size: Vector2, site: int = -1) -> void:
	_work_point = Vector2.INF
	_ring_section = -1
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
func refresh(world: SimWorld, campaign: CampaignState = null, squads: Array[SimSquad] = []) -> void:
	if not visible or world.siege == null:
		visible = false
		return
	var siege := world.siege
	_sell_wall.hide()
	if _ring_section >= 0:
		var section := siege.fortress.segment(_ring_section)
		if section != null and not section.dismantled:
			_refresh_perimeter(world, section, campaign, squads)
		else:
			hide()
		return
	_ring_door.hide()
	_ring_grate.hide()
	if _work_point.is_finite():
		_refresh_field(siege, campaign)
		return
	_field_repair.hide()
	var section := siege.fortress.segments[siege_panel.selected_section()]
	if section.dismantled:
		hide()
		return
	var tower := siege_panel.chosen_tower(siege)
	var has_tower := tower != null and tower.hp > 0
	_title.text = UiText.place(siege.fortress, section.index)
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
		if action == ACTION.REPAIR:
			button.text = "Repair"
		button.disabled = not siege_panel.reason_for(action).is_empty()
		button.tooltip_text = siege_panel.tip(action)
	if section.gate and campaign != null:
		_prepare_gate(world.siege, section, campaign)
	var tower_kept := tower != null and campaign != null
	_demolish.visible = tower_kept
	if tower_kept:
		var economy := campaign.economy
		var percent := CampaignDemolition.refund_percent(
			economy, tower.hp, tower.max_hp(siege.catalog)
		)
		var refund := CampaignDemolition.tower_price(campaign, economy, tower) * percent / 100
		_demolish.text = tr("Demolish · +%d g") % refund
		_demolish.tooltip_text = tr(
			"Tear the tower down: 70% of its price comes back, less if damaged."
		)
	_refresh_squads(world, section.index)
	_refresh_wall_sale(world, section, campaign)


func _request_wall_sale() -> void:
	var index := _ring_section if _ring_section >= 0 else siege_panel.selected_section()
	siege_panel.order_requested.emit(ACTION.DEMOLISH, index, SiegeCommand.DEMOLISH_RAMPART, -1)


func _refresh_wall_sale(world: SimWorld, section: SiegeSegment, campaign: CampaignState) -> void:
	if campaign == null or section.gate or section.hp <= 0:
		return
	var reason := CampaignDemolition.rampart_blocker(world.siege, section)
	if reason.is_empty() and world.siege.works.defenders_on(world, section.index) > 0:
		reason = "Move the defenders off this wall before selling it."
	var refund := CampaignDemolition.rampart_refund(campaign, section)
	_sell_wall.text = tr("Sell wall · +%d g") % refund
	_sell_wall.tooltip_text = (
		tr("Permanently opens this section. It cannot be repaired after sale.")
		if reason.is_empty()
		else tr(reason)
	)
	_sell_wall.disabled = not reason.is_empty()
	_sell_wall.show()


func _request(action: SiegeCommand.Action) -> void:
	if _work_point.is_finite():
		work_requested.emit(action, _work_point)
	else:
		if _ring_section >= 0:
			siege_panel.choose_perimeter(_ring_section, action in SiegeCommand.GATE_ACTIONS)
		siege_panel.request(action)


## A gate's own controls already know the explicit operation, regardless of the siege tab.
func _request_gate(action: SiegeCommand.Action) -> void:
	if _ring_section >= 0:
		siege_panel.choose_gate(_ring_section)
		siege_panel.order_requested.emit(action, _ring_section, &"", -1)


func _reinforce_label(siege: SiegeBattle, campaign: CampaignState) -> void:
	if campaign == null:
		return
	var cost := campaign.economy.wall_upgrade_cost
	var bonus := roundi(siege.catalog.number("wall_upgrade_hp"))
	_reinforce.text = tr("Reinforce · +%d HP · %d g") % [bonus, cost]
	_reinforce.disabled = campaign.gold < cost


func _refresh_field(siege: SiegeBattle, campaign: CampaignState) -> void:
	var wall := siege.works.wall_at(_work_point)
	_squads_caption.hide()
	_squads.hide()
	for button: Button in _buttons.values():
		button.hide()
	_demolish.visible = wall != null and campaign != null
	if wall == null:
		hide()
		return
	_reinforce.visible = wall.level == 1 and campaign != null
	_field_repair.visible = campaign != null
	_reinforce_label(siege, campaign)
	_title.text = tr("Field wall")
	_state.text = tr("Wall %d/%d HP") % [wall.hp, wall.max_hp] + " · " + tr("Level %d") % wall.level
	if campaign != null:
		_demolish.text = (
			tr("Remove wall · +%d g") % CampaignDemolition.field_wall_refund(campaign, wall)
		)
		_demolish.tooltip_text = tr("Sell this field wall for a partial refund.")
		var price := CampaignTowerRepair.price(campaign)
		_field_repair.text = tr("Repair · %d g") % price
		_field_repair.disabled = wall.hp >= wall.max_hp or campaign.gold < price


func _refresh_perimeter(
	world: SimWorld, section: SiegeSegment, campaign: CampaignState, squads: Array[SimSquad]
) -> void:
	# Hiding a pressed BaseButton cancels mouse capture before its release can emit pressed.
	var gate_controls := campaign == null and section.gate
	_ring_door.visible = gate_controls
	_ring_grate.visible = gate_controls
	# Repair stays visible across frames too, or a click is lost before its release.
	for action: int in _buttons:
		if action != ACTION.REPAIR:
			_buttons[action].hide()
	_reinforce.hide()
	_demolish.hide()
	_field_repair.hide()
	_squads_caption.hide()
	_squads.hide()
	_title.text = UiText.place(world.siege.fortress, section.index)
	_state.text = tr("Wall %d/%d HP") % [section.hp, section.max_hp]
	if (
		CampaignDeployment.protected_postern(
			world.siege.fortress, world.siege.keep.level, section.index
		)
		and not section.gate
	):
		_title.text = tr("Northern relief postern")
		_state.text += "\n" + tr("The north postern is reserved for reinforcements.")
	if not section.gate and section.tower_profile == &"":
		var works := world.siege.works
		_state.text += (
			" · "
			+ (
				tr("%d/%d defenders")
				% [works.defenders_on(world, section.index), works.rampart_capacity(section)]
			)
		)
		var mount := _buttons[ACTION.MOUNT]
		mount.disabled = not siege_panel.reason_for(ACTION.MOUNT).is_empty()
		mount.tooltip_text = siege_panel.tip(ACTION.MOUNT)
		mount.show()
		_refresh_squads(world, section.index)
	if campaign != null:
		_refresh_wall_sale(world, section, campaign)
		if world.siege.fortress.west_field and world.siege.fortress.west_section(section.index):
			_state.text += " · " + tr("Level %d") % section.level
			_reinforce.visible = (
				not section.gate and not section.captured and section.hp > 0 and section.level == 1
			)
			_reinforce_label(world.siege, campaign)
		var repair := _buttons[ACTION.REPAIR]
		if section.gate:
			_prepare_gate(world.siege, section, campaign)
			return
		var price := CampaignTowerRepair.section_price(campaign, world.siege, section)
		repair.text = tr("Repair · %d g") % price
		repair.disabled = section.hp >= section.max_hp or campaign.gold < price
		repair.tooltip_text = UiHints.compose(UiHints.SIEGE[ACTION.REPAIR], "")
		repair.show()
	else:
		_live_perimeter(world, section, squads)


func _live_perimeter(world: SimWorld, section: SiegeSegment, squads: Array[SimSquad]) -> void:
	var repair := _buttons[ACTION.REPAIR]
	repair.text = tr("Repair")
	if section.gate:
		_door_order = ACTION.CLOSE_GATE if section.leaves_open else ACTION.OPEN_GATE
		_grate_order = ACTION.LOWER_GRATE if section.grate_raised else ACTION.RAISE_GRATE
		_ring_door.text = "Close gate" if section.leaves_open else "Open gate"
		_ring_grate.text = "Lower grate" if section.grate_raised else "Raise grate"
		var mechanism := SiegeGatePicker.mechanism_reason(world.siege, section)
		_ring_door.disabled = not mechanism.is_empty()
		_ring_grate.disabled = not mechanism.is_empty()
		_ring_door.tooltip_text = UiHints.compose(UiHints.SIEGE[ACTION.OPEN_GATE], mechanism)
		_ring_grate.tooltip_text = UiHints.compose(UiHints.SIEGE[ACTION.LOWER_GRATE], mechanism)
		var quote := SiegeGatePicker.repair_quote(world, section, squads, false, null, null, -1)
		repair.disabled = not quote[0].is_empty()
		repair.tooltip_text = UiHints.compose(UiHints.SIEGE[ACTION.REPAIR], quote[0])
	else:
		repair.disabled = not siege_panel.reason_for(ACTION.REPAIR).is_empty()
		repair.tooltip_text = siege_panel.tip(ACTION.REPAIR)
	repair.show()


func _prepare_gate(siege: SiegeBattle, gate: SiegeSegment, state: CampaignState) -> void:
	var quote := SiegeGatePicker.preparation_quote(siege, gate, state)
	var repair := _buttons[ACTION.REPAIR]
	repair.text = tr("Repair") + quote[1]
	repair.disabled = not quote[0].is_empty()
	repair.tooltip_text = UiHints.compose(UiHints.SIEGE[ACTION.REPAIR], quote[0]) + quote[1]
	repair.show()


## Unlike a wall walk or construction pick, the live popup can also be reached through the
## visible caption above a destroyed gate. Do not reserve any invisible roof area.
static func _breach_gate_at(wall: SiegeFortress, point: Vector2) -> SiegeSegment:
	for gate in wall.all_gates:
		if gate.hp <= 0 and not gate.dismantled:
			var center := BattleSpace.project(wall.center(gate), wall.height)
			if _breach_caption_rect(center).has_point(point):
				return gate
	return null


static func _breach_caption_rect(center: Vector2) -> Rect2:
	# Measure the same translated caption and baseline the fortress paints.
	var font := ThemeDB.fallback_font
	var size := SiegeView.BREACH_CAPTION_SIZE
	var width := (
		font
		. get_string_size(UiText.t(SiegeView.BREACH_CAPTION), HORIZONTAL_ALIGNMENT_LEFT, -1.0, size)
		. x
	)
	var drop := Vector2(0, font.get_ascent(size))
	return Rect2(
		center + SiegeView.SECTION_MARKER_OFFSET - drop, Vector2(width, font.get_height(size))
	)


## Compare the front and returns together: near a corner the side's elevated sprite can
## cover a frontage cell. Consider both roof and facade centers, including for gates.
static func rampart_at(siege: SiegeBattle, point: Vector2) -> SiegeSegment:
	var wall := siege.fortress
	var closest: SiegeSegment
	var best := INF
	for index in CampaignPerimeter.count_sections(wall):
		var piece := wall.segment(index)
		if piece.dismantled:
			continue
		var area := _piece_area(wall, piece)
		var rise := wall.height if piece.hp > 0 else 0.0
		area.position.y -= rise * BattleSpace.HEIGHT
		area.size.y += rise * BattleSpace.HEIGHT
		if area.has_point(point):
			var roof := BattleSpace.project(wall.center(piece), rise)
			var distance := minf(
				point.distance_squared_to(roof), point.distance_squared_to(area.get_center())
			)
			if distance < best:
				closest = piece
				best = distance
	return closest


static func _piece_area(wall: SiegeFortress, piece: SiegeSegment) -> Rect2:
	var area: Rect2
	if piece.index >= wall.segments.size():
		area = wall.ring.rect(piece)
	else:
		area = Rect2(
			wall.x - wall.half_width,
			piece.band.x,
			wall.half_width * 2.0,
			piece.band.y - piece.band.x
		)
	return BattleSpace.PROJECTION * area


func _refresh_squads(world: SimWorld, index: int) -> void:
	_squads.show()
	var groups: Dictionary[StringName, PackedInt32Array] = {}
	var soldiers: Dictionary[StringName, int] = {}
	for squad in world.squads:
		if (
			squad.team == 0
			and squad.is_alive()
			and (squad.wall_section == index or index in squad.wall_modules)
		):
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
## site or the wall walk; empty courtyard ground is not an invisible tower platform.
static func site_at(siege: SiegeBattle, point: Vector2) -> int:
	var wall := siege.fortress
	var tower := MarchFortress.pick_tower(siege, point)
	if tower != null:
		return tower.site
	if absf(point.x - wall.x) > wall.half_width + 10.0:
		return -1
	for elevation: float in [wall.height * BattleSpace.HEIGHT, 0.0]:
		var world_y := (point.y + elevation) / BattleSpace.DEPTH
		if world_y >= wall.bounds.position.y and world_y <= wall.bounds.end.y:
			return roundi(world_y)
	return -1
