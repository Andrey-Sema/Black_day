class_name SelectionPanel
extends PanelContainer
## Displays live squad details and emits the same actions as the keyboard shortcuts.

signal action_requested(action: StringName)
signal hero_requested

const FORMATION_ACTIONS: Array[StringName] = [
	&"formation_line",
	&"formation_column",
	&"formation_wedge",
	&"formation_square",
	&"formation_tight",
	&"formation_loose",
	&"formation_turtle",
]
const COMBAT_ACTIONS: Array[StringName] = [
	&"stance_aggressive",
	&"stance_defensive",
	&"stance_hold",
	&"fire_at_will",
	&"fire_volley",
	&"fire_hold_fire",
]
const ORDER_ACTIONS: Array[StringName] = [&"attack_move", &"retreat", &"set_rally_point", &"sortie"]
const TEAM_ICON: String = "◆"

var _summary: Label
var _hero: Button
var _card: Button
var _detail := AcceptDialog.new()
var _buttons: Dictionary[StringName, Button] = {}
var _tooltip_locale := ""
var _tooltip_reasons: Dictionary[StringName, String] = {}


func _ready() -> void:
	# A page of the command bar, which draws the background.
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var content := VBoxContainer.new()
	add_child(content)
	_summary = Label.new()
	_summary.text = "Select a squad"
	_summary.add_theme_font_size_override("font_size", 19)
	var header := HBoxContainer.new()
	content.add_child(header)
	_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_summary)
	_card = Button.new()
	_card.text = "Unit card"
	_card.visible = false
	_card.pressed.connect(_detail.popup_centered.bind(Vector2i(470, 360)))
	header.add_child(_card)
	# An information card, not a modal choice: it may open while another window (key
	# bindings) holds the exclusive slot without an engine error.
	_detail.exclusive = false
	add_child(_detail)
	_add_row(content, FORMATION_ACTIONS)
	_add_row(content, COMBAT_ACTIONS)
	_add_row(content, ORDER_ACTIONS)
	_hero = Button.new()
	_hero.focus_mode = Control.FOCUS_NONE
	_hero.visible = false
	_hero.pressed.connect(hero_requested.emit)
	content.add_child(_hero)
	refresh_shortcuts()


func _add_row(content: VBoxContainer, actions: Array[StringName]) -> void:
	var row := HFlowContainer.new()
	content.add_child(row)
	for action in actions:
		var button := Button.new()
		button.add_theme_font_size_override("font_size", 20)
		button.custom_minimum_size.y = 34
		button.toggle_mode = action != &"retreat"
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(action_requested.emit.bind(action))
		row.add_child(button)
		_buttons[action] = button


func refresh_shortcuts() -> void:
	for action: StringName in _buttons:
		var key := InputConfig.shortcut(action)
		_buttons[action].text = "%s [%s]" % [tr(InputConfig.ACTIONS[action]), key]


func update_selection(
	squads: Array[SimSquad],
	orders: BattleOrders,
	tick: int,
	heroes: RulesCatalog.Heroes,
	progress: ProgressRules = null
) -> void:
	var has_selection := not squads.is_empty()
	# Collapse the selection's orders once; each button used to scan the same squads.
	var cavalry := has_selection
	var shields := has_selection
	var shooters := false
	var formation: int = squads[0].formation if has_selection else -1
	var stance: int = squads[0].stance if has_selection else -1
	var fire_mode := -1
	for squad in squads:
		cavalry = cavalry and squad.def.has_tag(&"cavalry")
		shields = shields and squad.def.has_tag(&"shield")
		if formation != squad.formation:
			formation = -1
		if stance != squad.stance:
			stance = -1
		if squad.def.is_ranged():
			if not shooters:
				fire_mode = squad.fire_mode
			elif fire_mode != squad.fire_mode:
				fire_mode = -1
			shooters = true
	_hero.visible = squads.size() == 1 and squads[0].def.has_tag(&"hero")
	if _hero.visible:
		var hero := squads[0]
		var title := tr("Level %d · %s") % [hero.hero_level, tr(HeroCommand.ability(hero.def))]
		for perk in Leadership.perks(heroes, hero.hero_level, hero.hero_mastery, progress):
			title += " · " + tr(perk)
		_hero.text = title
		_hero.disabled = hero.routed or hero.support_ready > tick
	_summary.text = _describe(squads)
	_card.visible = has_selection
	if has_selection:
		_card_for(squads[0])
	var locale := TranslationServer.get_locale()
	if _tooltip_locale != locale:
		_tooltip_locale = locale
		_tooltip_reasons.clear()
	var common := Vector3i(formation, stance, fire_mode)
	for action: StringName in _buttons:
		var button := _buttons[action]
		var disabled := not has_selection and action != &"set_rally_point"
		if action == &"formation_wedge":
			disabled = not cavalry
		elif action == &"formation_turtle":
			disabled = not shields
		elif BattleOrders.FIRE_MODES.has(action):
			disabled = not shooters
		if button.disabled != disabled:
			button.disabled = disabled
		var reason := _reason(action, disabled, has_selection)
		if not _tooltip_reasons.has(action) or _tooltip_reasons[action] != reason:
			_tooltip_reasons[action] = reason
			var hint: String = UiHints.ORDERS.get(action, "")
			button.tooltip_text = UiHints.compose(hint, reason)
		if button.toggle_mode:
			var pressed := _active(action, has_selection, common, orders)
			if button.button_pressed != pressed:
				button.set_pressed_no_signal(pressed)


## Screen centre of the order button [param action], or (-1, -1) while it is not shown.
func button_center(action: StringName) -> Vector2:
	var button: Button = _buttons.get(action)
	if button == null or not button.is_visible_in_tree():
		return Vector2(-1, -1)
	return button.get_global_rect().get_center()


static func _reason(action: StringName, disabled: bool, has_selection: bool) -> String:
	if not disabled:
		return ""
	if action == &"formation_wedge" and has_selection:
		return UiHints.NEEDS_CAVALRY
	if action == &"formation_turtle" and has_selection:
		return UiHints.NEEDS_SHIELDS
	if BattleOrders.FIRE_MODES.has(action) and has_selection:
		return UiHints.NEEDS_SHOOTERS
	return UiHints.NO_SQUAD


func _card_for(squad: SimSquad) -> void:
	var def := squad.def
	_detail.title = UiText.unit(def.id)
	var format := tr(
		(
			"Tier %d · %s\nHealth %d · Armor %d · Morale %d\nDamage %d · Reach %.0f\n"
			+ "Speed %.0f · Reload %.1fs\nSquad size %d · Cost %d gold"
		)
	)
	var reload_time := float(def.attack_interval_ticks) / SimWorld.TICK_RATE
	_detail.dialog_text = (
		format
		% [
			def.tier,
			tr(String(def.branch).capitalize()),
			_max_health(squad),
			def.armor,
			def.morale,
			def.damage,
			squad.attack_range(),
			def.speed,
			reload_time,
			def.squad_size,
			def.cost_gold
		]
	)


static func _max_health(squad: SimSquad) -> int:
	return squad.def.max_hp if squad.members.is_empty() else squad.members[0].max_hp


func _describe(squads: Array[SimSquad]) -> String:
	if squads.is_empty():
		return "Select a squad to see its orders"
	var first := squads[0]
	var soldiers := 0
	var capacity := 0
	var hp := 0
	var max_hp := 0
	var queued := 0
	var same_type := true
	var same_mode := true
	for squad in squads:
		same_type = same_type and squad.def == first.def
		same_mode = same_mode and squad.mode == first.mode and squad.order == first.order
		soldiers += squad.members.size()
		capacity += squad.def.squad_size
		max_hp += _max_health(squad) * maxi(0, squad.def.squad_size - squad.members.size())
		queued += squad.order_queue.size()
		for member in squad.members:
			hp += member.hp
			max_hp += member.max_hp
	var title := UiText.unit(first.def.id) if same_type else "Mixed selection"
	var mode: String = SimSquad.Mode.keys()[first.mode]
	if first.order != SimSquad.Order.NONE:
		mode = SimSquad.Order.keys()[first.order]
	var status := mode.capitalize() if same_mode else "Mixed orders"
	if queued > 0:
		status += " · %d queued" % queued
	return (
		"%s  %s ×%d    %d/%d soldiers    %d/%d HP    %s"
		% [
			TEAM_ICON,
			title,
			squads.size(),
			soldiers,
			capacity,
			hp,
			max_hp,
			status,
		]
	)


static func _active(
	action: StringName, has_selection: bool, common: Vector3i, orders: BattleOrders
) -> bool:
	if action in BattleOrders.POINTER_ACTIONS:
		return orders.armed_action == action
	if not has_selection:
		return false
	if BattleOrders.ARRANGEMENTS.has(action):
		return orders.arrangement == BattleOrders.ARRANGEMENTS[action]
	if BattleOrders.FORMATIONS.has(action):
		return common.x == BattleOrders.FORMATIONS[action]
	if BattleOrders.STANCES.has(action):
		return common.y == BattleOrders.STANCES[action]
	if BattleOrders.FIRE_MODES.has(action):
		return common.z == BattleOrders.FIRE_MODES[action]
	return true
