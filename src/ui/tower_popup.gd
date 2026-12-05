class_name TowerPopup
extends PanelContainer
## Context actions for one standing tower. The target survives a campaign scene rebuild.

signal work_requested(command: SiegeCommand)

const ACTION := SiegeCommand.Action

## Turns the player asked for (the tutorial waits for one).
var turns: int = 0

var _site: int = -1
var _point := Vector2.INF
var _section: int = -1
var _title := Label.new()
var _condition := Label.new()
var _repair := Button.new()
var _power := Button.new()
var _range := Button.new()
var _demolish := Button.new()
## Sector towers (ballista, catapult, cannon, bombard): turn the field of fire.
var _aim_row := HBoxContainer.new()
var _aim_left := Button.new()
var _aim_right := Button.new()


func _init() -> void:
	hide()
	custom_minimum_size.x = 208.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color("172028")
	style.border_color = Color("c8a45a")
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(7)
	add_theme_stylebox_override("panel", style)
	var body := VBoxContainer.new()
	add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(_title)
	var close := Button.new()
	close.text = "✕"
	close.tooltip_text = "Close (Esc)"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(hide)
	header.add_child(close)
	_condition.add_theme_color_override("font_color", Color("c9d3da"))
	body.add_child(_condition)
	var upgrades := HBoxContainer.new()
	_add_action(body, _repair, ACTION.REPAIR_TOWER)
	body.add_child(upgrades)
	_add_action(upgrades, _power, ACTION.UPGRADE_POWER)
	_add_action(upgrades, _range, ACTION.UPGRADE_RANGE)
	_add_action(body, _demolish, ACTION.DEMOLISH)
	body.add_child(_aim_row)
	for entry: Array in [
		[_aim_left, "⟲", SiegeCommand.AIM_LEFT], [_aim_right, "⟳", SiegeCommand.AIM_RIGHT]
	]:
		var button: Button = entry[0]
		button.text = entry[1]
		button.tooltip_text = "Turn the field of fire"
		button.focus_mode = Control.FOCUS_NONE
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_request_aim.bind(entry[2] as StringName))
		_aim_row.add_child(button)


func _add_action(row: Container, button: Button, action: SiegeCommand.Action) -> void:
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(_request.bind(action))
	row.add_child(button)


func try_open(world: SimWorld, point: Vector2, alpha: float) -> bool:
	var siege := world.siege
	if siege == null or world.attacker_controlled:
		return false
	if Selection.unit_at(world.units, point, BattleSpace.PROJECTION, alpha, 0) != null:
		return false
	var tower := FieldWorksArt.pick_tower(siege, point)
	if tower == null:
		tower = MarchFortress.pick_tower_body(siege, point)
	if tower == null or tower.hp <= 0:
		return false
	_section = tower.section
	_site = tower.site
	_point = tower.ground
	show()
	return true


func selected_tower(siege: SiegeBattle) -> SiegeTower:
	if not visible or siege == null:
		return null
	var tower: SiegeTower = (
		siege.works.tower_at(_point, 0.0) if _point.is_finite() else siege.towers.get(_site)
	)
	return tower if tower != null and tower.hp > 0 else null


func refresh(world: SimWorld, state: CampaignState, canvas_to_viewport: Transform2D) -> void:
	if not visible:
		return
	var siege := world.siege
	var tower := selected_tower(siege)
	if tower == null or world.attacker_controlled:
		hide()
		return
	_title.text = tr(tower.profile.title)
	var full := tower.max_hp(siege.catalog)
	_condition.text = tr("%d/%d HP · Level %d") % [tower.hp, full, tower.level]
	var powder := BattleSupplies.powder_stock(world)
	var shot := tower.powder_cost(world.db.rules.economy)
	if powder >= 0 and shot > powder:
		_condition.text += "\n" + tr("Not enough gunpowder")
	var preparing := state != null and state.can_manage()
	var camp := world.commander.camp if world.commander != null else null
	var at_battle := (
		state == null
		and world.supplies == null
		and siege.phase == SiegeBattle.Phase.ASSAULT
		and (camp == null or camp.in_truce())
	)
	_refresh_upkeep(tower, full, state, preparing)
	if world.commander != null and world.commander.camp != null:
		_refresh_truce(world, tower, full)
	_refresh_upgrade(_power, tower, SiegeTower.Branch.POWER, state, preparing, at_battle)
	_refresh_upgrade(_range, tower, SiegeTower.Branch.RANGE, state, preparing, at_battle)
	_aim_row.visible = tower.sector()
	if tower.sector():
		_condition.text += (
			"\n" + tr("Field of fire %d°, turned %+d°") % [roundi(tower.profile.arc), tower.aim]
		)
		var can_turn := preparing or siege.phase == SiegeBattle.Phase.ASSAULT
		_aim_left.disabled = not can_turn
		_aim_right.disabled = not can_turn
	var foot := (
		FieldWorksArt.tower_foot(siege, tower)
		if tower.on_field()
		else MarchFortress.tower_foot(siege, tower.site)
	)
	_place_below(canvas_to_viewport * foot)


func _refresh_upkeep(tower: SiegeTower, full: int, state: CampaignState, preparing: bool) -> void:
	var price := CampaignTowerRepair.price(state) if preparing else 0
	_repair.text = tr("Repair · %d g") % price if preparing else tr("Repair")
	_repair.disabled = not preparing or tower.hp >= full or state.gold < price
	_demolish.text = tr("Demolish")
	_demolish.disabled = not preparing
	var limit := tr("Fortification work is available in the morning and at night.")
	_repair.tooltip_text = limit if not preparing else ""
	if preparing and _repair.disabled:
		var reason := (
			"This section is already repaired." if tower.hp >= full else "Not enough gold."
		)
		_repair.tooltip_text = tr(reason)
	_demolish.tooltip_text = limit
	if preparing:
		var share := CampaignDemolition.refund_percent(state.economy, tower.hp, full)
		var refund := CampaignDemolition.tower_price(state, state.economy, tower) * share / 100
		_demolish.text = tr("Demolish · +%d g") % refund
		_demolish.tooltip_text = "Tear the tower down: 70% of its price comes back, less if damaged."


func _refresh_truce(world: SimWorld, tower: SiegeTower, full: int) -> void:
	var camp := world.commander.camp
	var price := camp.economy.repair_cost
	_repair.text = tr("Repair · %d g") % price
	var reason := ""
	if not camp.in_truce():
		reason = "Available during the night truce."
	elif tower.hp >= full:
		reason = "This section is already repaired."
	elif camp.gold < price:
		reason = "Not enough gold."
	elif tower.heat_until > world.tick or tower.struck_until > world.tick:
		reason = "This tower cannot be repaired yet."
	elif not tower.on_field() and world.siege.fortress.segments[tower.section].captured:
		reason = "This section is captured."
	_repair.disabled = not reason.is_empty()
	_repair.tooltip_text = tr(reason) if _repair.disabled else ""


func _refresh_upgrade(
	button: Button,
	tower: SiegeTower,
	branch: SiegeTower.Branch,
	state: CampaignState,
	preparing: bool,
	at_battle: bool
) -> void:
	button.visible = tower.level < 3 and tower.branch in [SiegeTower.Branch.NONE, branch]
	var power := branch == SiegeTower.Branch.POWER
	button.text = tr("+ Power") if power else tr("+ Range")
	button.disabled = not preparing and not at_battle
	if preparing:
		var action := ACTION.UPGRADE_POWER if power else ACTION.UPGRADE_RANGE
		var price := Doctrine.discount(
			state, "fort_percent", CampaignFort.cost_of(state.economy, action)
		)
		button.text += " · " + (tr("%d g") % price)
		button.disabled = state.gold < price or state.has_trial(CampaignState.Trial.BARE_WALLS)


func _place_below(foot: Vector2) -> void:
	var overlay := get_parent() as Control
	if overlay == null:
		return
	var viewport_to_overlay := overlay.get_global_transform_with_canvas().affine_inverse()
	var area: Rect2 = viewport_to_overlay * get_viewport_rect()
	var at := viewport_to_overlay * foot
	reset_size()
	var margin := Vector2(8.0, 8.0)
	var desired := at + Vector2(-size.x * 0.5, 12.0)
	var minimum := area.position + margin
	position = desired.clamp(minimum, (area.end - size - margin).max(minimum))


## Centre of the turn button on screen, or (-1, -1) when the menu shows none.
func aim_center() -> Vector2:
	if not visible or not _aim_row.visible:
		return Vector2(-1, -1)
	return _aim_right.get_global_rect().get_center()


func _request_aim(side: StringName) -> void:
	turns += 1
	var command := SiegeCommand.create(0, ACTION.AIM_TOWER, _section, [], side)
	command.spot = _site if not _point.is_finite() else -1
	command.point = _point
	work_requested.emit(command)


func _request(action: SiegeCommand.Action) -> void:
	var command := SiegeCommand.create(0, action, _section)
	command.spot = _site if not _point.is_finite() else -1
	command.point = _point
	work_requested.emit(command)
