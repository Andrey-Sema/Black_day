class_name TowerPopup
extends PanelContainer
## Context actions for a tower or repairable castle foundation.
## The target survives a campaign scene rebuild.

signal work_requested(command: SiegeCommand)

const ACTION := SiegeCommand.Action
const REVIEW_NOTES: Dictionary[DefenseReview.Issue, String] = {
	DefenseReview.Issue.OPEN_GATE: "The gate is open; no gate leaf or grate bars the passage.",
	DefenseReview.Issue.BREACH: "There is a breach wide enough for men to come through.",
	DefenseReview.Issue.CAPTURED: "We've lost the wall walk there.",
	DefenseReview.Issue.CRITICAL_STONE: "The masonry is close to coming down.",
	DefenseReview.Issue.CRACKED_STONE: "Cracks have opened in the stonework there.",
	DefenseReview.Issue.DEAD_GROUND:
	"There's a strip outside the wall that none of our weapons cover.",
	DefenseReview.Issue.NO_FOOT: "There isn't a line of foot nearby to meet a rush.",
	DefenseReview.Issue.NO_POWDER: "The guns have the angle, but their powder won't last a shot.",
}

## Turns the player asked for (the tutorial waits for one).
var turns: int = 0
var aim_inspections: int = 0

var _site: int = -1
var _ring_site: int = -1
var _point := Vector2.INF
var _section: int = -1
var _title := Label.new()
var _condition := Label.new()
var _repair := Button.new()
var _power := Button.new()
var _range := Button.new()
var _demolish := Button.new()
var _survey := VBoxContainer.new()
var _survey_title := Label.new()
var _survey_text := Label.new()
## Sector towers (ballista, catapult, cannon, bombard): turn the field of fire.
var _aim_row := HBoxContainer.new()
var _aim_left := Button.new()
var _aim_right := Button.new()
var _focus := Button.new()


func _init() -> void:
	hide()
	custom_minimum_size.x = 208.0
	var style := UiTheme.panel_style(7.0, 0.96, true)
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
	_survey.hide()
	_survey.add_child(HSeparator.new())
	_survey_title.add_theme_color_override("font_color", Color("efd79e"))
	_survey.add_child(_survey_title)
	_survey_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_survey_text.add_theme_color_override("font_color", Color("e0d6be"))
	_survey.add_child(_survey_text)
	body.add_child(_survey)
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
	_focus.text = tr("Focus enemy gun")
	_focus.tooltip_text = tr("Prioritize one shot at an enemy gun in the current field of fire.")
	_focus.focus_mode = Control.FOCUS_NONE
	_focus.toggle_mode = true
	_focus.toggled.connect(_focus_hint)
	_focus.hide()
	body.add_child(_focus)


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
	if tower == null:
		tower = CastleDress.pick_turret(siege, point)
	if tower == null:
		return false
	_ring_site = tower.site if tower.ring_turret else -1
	_section = tower.section
	_site = tower.site
	_point = tower.ground
	_focus.set_pressed_no_signal(false)
	_focus_hint(false)
	_focus.visible = BatteryFocusCommand.can_order(world, tower)
	if tower.sector():
		aim_inspections += 1
	_show_defense_report(world, tower)
	show()
	return true


## Hold the report from the instant of the click. Rendering never re-reads defenses.
func _show_defense_report(world: SimWorld, tower: SiegeTower) -> void:
	var section := world.siege.fortress.segment(tower.section)
	var active := (
		tower.hp > 0
		and tower.profile.mode == &"watch"
		and (section == null or not section.captured)
	)
	_survey.visible = active
	custom_minimum_size.x = 374.0 if active else 208.0
	if not active:
		return
	_survey_title.text = tr("Lieutenant's report")
	_survey_text.text = _defense_words(world.siege.fortress, DefenseReview.inspect(world))


func _defense_words(wall: SiegeFortress, finding: DefenseReview.Finding) -> String:
	if finding.most_at_risk < 0:
		return (
			tr("No clear approach from here, sir.")
			+ " "
			+ tr("I can't name a weak point without a line to the wall.")
			+ " "
			+ tr("I won't guess where they'll come.")
		)
	if finding.score < DefenseReview.REPORT_RISK or finding.issues.is_empty():
		var note := "The approaches we can see have both fire and men behind the wall."
		if not finding.issues.is_empty():
			note = "The walls hold, but the approaches aren't all covered equally."
		return (
			tr("I see no clear opening along the approaches, sir.")
			+ " "
			+ tr(note)
			+ " "
			+ tr("I wouldn't wager on which side they'll probe first.")
		)
	var lines: PackedStringArray = [
		tr("Sir, the weak point is %s.") % tr(WallNames.of(wall, finding.most_at_risk)),
	]
	for index in mini(2, finding.issues.size()):
		lines.append(tr(REVIEW_NOTES[finding.issues[index]]))
	lines.append(tr("If they can read our line, I expect them to try this spot first."))
	return " ".join(lines)


func selected_tower(siege: SiegeBattle) -> SiegeTower:
	if not visible or siege == null:
		return null
	if _ring_site != -1:
		return siege.ring_turrets.by_site(_ring_site) if siege.ring_turrets != null else null
	var tower: SiegeTower = (
		siege.works.tower_at(_point, 0.0, true) if _point.is_finite() else siege.towers.get(_site)
	)
	return tower


func refresh(world: SimWorld, state: CampaignState, canvas_to_viewport: Transform2D) -> void:
	if not visible:
		return
	var siege := world.siege
	var tower := selected_tower(siege)
	if tower == null or world.attacker_controlled:
		hide()
		return
	_focus.visible = BatteryFocusCommand.can_order(world, tower)
	_title.text = tr(tower.profile.title)
	var full := tower.max_hp(siege.catalog)
	if tower.ring_turret:
		_refresh_ring(world, state, tower)
		_place_below(canvas_to_viewport * BattleSpace.project(tower.ground))
		return
	_demolish.show()
	_condition.text = tr("%d/%d HP · Level %d") % [tower.hp, full, tower.level]
	var powder := BattleSupplies.powder_stock(world)
	var shot := tower.powder_cost(world.db.rules.economy)
	if powder >= 0 and shot > powder:
		_condition.text += "\n" + tr("Not enough gunpowder")
	if tower.sabotaged_until > world.tick:
		var left := ceili(float(tower.sabotaged_until - world.tick) / SimWorld.TICK_RATE)
		_condition.text += "\n" + tr("Sabotaged: silent for %d s") % left
	elif not tower.on_field() and siege.fortress.segment(tower.section).captured:
		_condition.text += "\n" + tr("The enemy holds this section: the tower is silent")
	var preparing := state != null and state.can_manage()
	var camp := world.commander.camp if world.commander != null else null
	var at_battle := (
		state == null
		and world.supplies == null
		and siege.phase == SiegeBattle.Phase.ASSAULT
		and (camp == null or camp.in_truce())
	)
	_refresh_upkeep(siege, tower, full, state, preparing)
	if world.commander != null and world.commander.camp != null and tower.hp > 0:
		_refresh_truce(world, tower, full)
	_refresh_upgrade(_power, tower, SiegeTower.Branch.POWER, state, preparing, at_battle)
	_refresh_upgrade(_range, tower, SiegeTower.Branch.RANGE, state, preparing, at_battle)
	_aim_row.visible = tower.hp > 0 and tower.sector() and not tower.automatic_gun(siege)
	if tower.hp > 0 and tower.automatic_gun(siege):
		_condition.text += "\n" + tr("Auto aim: nearest enemy")
	if _aim_row.visible:
		_condition.text += (
			"\n" + tr("Field of fire %d°, turned %+d°") % [roundi(tower.profile.arc), tower.aim]
		)
		if tower.profile.id == &"catapult":
			# A cocked spoon points away from the target. Show the actual projected sector.
			var aim := BattleSpace.project(tower.facing()).angle()
			var arrows := "→↘↓↙←↖↑↗"
			_condition.text += "  " + arrows[posmod(roundi(aim / (PI * 0.25)), 8)]
		var can_turn := preparing or siege.phase == SiegeBattle.Phase.ASSAULT
		_aim_left.disabled = not can_turn
		_aim_right.disabled = not can_turn
	var foot := (
		FieldWorksArt.tower_foot(siege, tower)
		if tower.on_field()
		else MarchFortress.tower_foot(siege, tower.site)
	)
	_place_below(canvas_to_viewport * foot)


func _refresh_ring(world: SimWorld, state: CampaignState, tower: SiegeTower) -> void:
	var siege := world.siege
	var full := tower.max_hp(siege.catalog)
	_condition.text = tr("Tower %d/%d HP") % [tower.hp, full]
	_power.hide()
	_range.hide()
	_demolish.hide()
	_aim_row.hide()
	var price := 0
	var reason := "Fortification work is available in the morning and at night."
	var camp := world.commander.camp if world.commander != null else null
	if state != null and state.can_manage():
		price = CampaignTowerRepair.field_wall_price(state)
		reason = RingTurrets.repair_blocker(siege, tower)
		if reason.is_empty() and state.gold < price:
			reason = "Not enough gold."
	elif camp != null:
		price = camp.wall_repair_price()
		var command := SiegeCommand.create(0, ACTION.REPAIR_RING_TURRET, tower.site)
		reason = command.ring_repair_refusal(world)
	var label := "Rebuild" if tower.hp == 0 else "Repair"
	_repair.text = tr(label)
	if price > 0:
		_repair.text += " · " + tr("%d g") % price
	_repair.disabled = not reason.is_empty()
	_repair.tooltip_text = tr(reason) if _repair.disabled else ""


func _refresh_upkeep(
	siege: SiegeBattle, tower: SiegeTower, full: int, state: CampaignState, preparing: bool
) -> void:
	var price := CampaignTowerRepair.price(state, tower) if preparing else 0
	var label := "Rebuild · %d g" if tower.hp == 0 else "Repair · %d g"
	_repair.text = tr(label) % price if preparing else tr("Repair")
	var blocker := CampaignTowerRepair.restoration_blocker(siege, tower, state)
	_repair.disabled = (
		not preparing or tower.hp >= full or state.gold < price or not blocker.is_empty()
	)
	_demolish.text = tr("Demolish")
	_demolish.disabled = not preparing
	var limit := tr("Fortification work is available in the morning and at night.")
	_repair.tooltip_text = limit if not preparing else ""
	if preparing and _repair.disabled:
		var reason := (
			"This section is already repaired." if tower.hp >= full else "Not enough gold."
		)
		if not blocker.is_empty():
			reason = blocker
		_repair.tooltip_text = tr(reason)
	_demolish.tooltip_text = limit
	if preparing and tower.hp == 0:
		var removal := state.economy.tower_ruin_removal_cost
		_demolish.text = tr("Clear ruins · %d g") % removal
		_demolish.disabled = state.gold < removal
		_demolish.tooltip_text = tr(
			"Not enough gold." if _demolish.disabled else "Clear the ruins without a refund."
		)
	elif preparing:
		var share := CampaignDemolition.refund_percent(state.economy, tower.hp, full)
		var refund := CampaignDemolition.tower_price(state, state.economy, tower) * share / 100
		_demolish.text = tr("Demolish · +%d g") % refund
		_demolish.tooltip_text = "Tear the tower down: 70% of its price comes back, less if damaged."


func _refresh_truce(world: SimWorld, tower: SiegeTower, full: int) -> void:
	var camp := world.commander.camp
	var price := camp.repair_price()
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
	elif not tower.on_field() and world.siege.fortress.segment(tower.section).captured:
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
	button.visible = (
		tower.hp > 0 and tower.level < 3 and tower.branch in [SiegeTower.Branch.NONE, branch]
	)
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


func focus_armed() -> bool:
	return visible and _focus.visible and _focus.button_pressed


func focus_order(world: SimWorld, projected: Vector2) -> BatteryFocusCommand:
	var tower := selected_tower(world.siege)
	if not BatteryFocusCommand.can_order(world, tower):
		return null
	var id := SiegePicking.pick_battery_target(world, projected)
	if id <= 0:
		return null
	_focus.button_pressed = false
	return BatteryFocusCommand.create(world.tick + 1, tower.site, id)


func _focus_hint(armed: bool) -> void:
	_focus.text = tr("Click an enemy gun") if armed else tr("Focus enemy gun")


func _request_aim(side: StringName) -> void:
	turns += 1
	var command := SiegeCommand.create(0, ACTION.AIM_TOWER, _section, [], side)
	command.spot = _site if not _point.is_finite() else -1
	command.point = _point
	work_requested.emit(command)


func _request(action: SiegeCommand.Action) -> void:
	if _ring_site != -1:
		if action == ACTION.REPAIR_TOWER and not _repair.disabled:
			work_requested.emit(SiegeCommand.create(0, ACTION.REPAIR_RING_TURRET, _ring_site))
		return
	var command := SiegeCommand.create(0, action, _section)
	command.spot = _site if not _point.is_finite() else -1
	command.point = _point
	work_requested.emit(command)
