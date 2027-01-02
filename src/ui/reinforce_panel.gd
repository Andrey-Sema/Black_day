class_name ReinforcePanel
extends PanelContainer
## Night raid reinforcements (RaidHireCommand): up to economy.raid_hires squads hired during
## the raid with the campaign's gold, paid when the raid is over. Shown only while a raid runs
## and the keep may still take a squad tonight; the sandbox turns a choice into the command.
## Expedition recruitment uses the same panel with a compact role filter and collapsible list.

signal requested(kind: StringName, price: int)

const Orders = preload("res://src/core/siege_live_orders.gd")
const NATIVE_BLOCKER := "The C++ battle cannot hire this squad right now."

var _title := Label.new()
var _info := Label.new()
var _notice := Label.new()
var _inspected: StringName = &""
var _hires := GridContainer.new()
var _buttons: Dictionary[StringName, Button] = {}
var _prices: Dictionary[StringName, int] = {}
## What the buttons show now (gold left, squads left): they are rebuilt only when it changes.
var _shown := Vector2i(-1, -1)
## The native quote table is fixed at admission. The budget/room above and the
## owner's generation, total spawned bodies and remaining squads change quotes.
## Also track accepted order revisions: a paused raid can reserve its kit, purse
## and slots without any of the committed counters changing.
## Never run native validation every rendered frame or every simulation tick.
var _shown_native: Array[int] = []
## The raid the buttons were priced for: a new battle prices them again (boons change prices).
var _priced: SimWorld
## A fallback can remove the native owner without replacing the projected world.
var _priced_owner_id := 0
var _requested_open: bool = false
var _toggle := Button.new()
var _scroll := ScrollContainer.new()
var _actions := HBoxContainer.new()
var _filter := OptionButton.new()
var _roles: Dictionary[StringName, StringName] = {}
var _role: StringName = &""
var _expedition: bool = false


func _init() -> void:
	visible = false
	var style := StyleBoxFlat.new()
	style.bg_color = Color("222721ed")
	style.border_color = Color("8fb0d8")
	style.border_width_top = 2
	style.set_content_margin_all(10)
	add_theme_stylebox_override("panel", style)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	add_child(body)
	_title.text = "Reinforcements"
	_title.add_theme_font_size_override("font_size", 20)
	_title.add_theme_color_override("font_color", Color("c9dcf2"))
	body.add_child(_title)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_info)
	_notice.add_theme_color_override("font_color", Color("e0b45f"))
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.hide()
	body.add_child(_notice)
	_toggle.pressed.connect(_toggle_roster)
	body.add_child(_actions)
	_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_actions.add_child(_toggle)
	_filter.accessibility_name = tr("Troop role")
	_filter.tooltip_text = tr("Filter troops by role")
	_filter.item_selected.connect(_select_role)
	_filter.hide()
	_actions.add_child(_filter)
	_scroll.resized.connect(_resize_grid)
	_scroll.custom_minimum_size = Vector2(0, 127)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(_scroll)
	_hires.columns = 2
	_hires.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_hires)


## Shows the raid of [param world] for the campaign [param state] (null outside the campaign).
func refresh(world: SimWorld, state: CampaignState, show: bool = true) -> void:
	if not show:
		hide()
		return
	if state != null and world.assault_player != null:
		_refresh_assault(world)
		return
	_expedition = false
	_title.text = "Reinforcements"
	_scroll.custom_minimum_size = Vector2(440, 150)
	_actions.hide()
	_scroll.show()
	_hires.columns = 2
	var supplies := world.supplies
	var raid := (
		state != null
		and supplies != null
		and world.commander != null
		and world.commander.raid
		and world.get_winner() == SimWorld.NO_WINNER
	)
	var left := supplies.raid_room - supplies.raid_squads.size() if raid else 0
	visible = left > 0
	if not visible:
		return
	if world != _priced:
		_clear()
		_priced = world
	_bind(world.db, state)
	var gold := supplies.starting_gold - supplies.raid_spent()
	var native := _native_signature(world)
	if _shown == Vector2i(gold, left) and _shown_native == native:
		return
	_shown = Vector2i(gold, left)
	_shown_native = native
	_show_raid_budget(world, gold, left)
	for kind: StringName in _buttons:
		var button := _buttons[kind]
		var refusal := HolyOrders.raid_refusal(state, world, kind)
		var quoted := supplies.raid_price(kind)
		_prices[kind] = quoted if quoted >= 0 else state.hire_price(world.db.get_unit(kind))
		button.text = "%s · %d g" % [UiText.unit(kind), _prices[kind]]
		if refusal.is_empty() and quoted < 0:
			refusal = "This squad is unavailable."
		elif refusal.is_empty() and quoted > gold:
			refusal = tr("You need %d more gold.") % (quoted - gold)
		if refusal.is_empty() and world.cpp_owner != null:
			refusal = _native_refusal(world, RaidHireCommand.create(world.tick + 1, kind, quoted))
		var hint := tr("%d soldiers") % world.db.get_unit(kind).squad_size
		_set_availability(kind, hint, refusal)


## Between jobs only, as refresh itself is. Native admission is governed by the
## owner's immutable quote list, its purse, room and cumulative actor limit.
## The cumulative spawned id (not the number currently alive) follows that limit.
## The active squad count also catches changes to the local field caps.
static func _native_signature(world: SimWorld) -> Array[int]:
	if world.cpp_owner == null:
		return []
	return [
		world.cpp_owner.get_instance_id(),
		world.cpp_generation,
		world._next_unit_id,
		world.squads.size(),
		world.supplies.raid_kits_used,
		int(world.cpp_failed),
		world._taken,
		world._pending.size(),
	]


## Quote validation owns the rules. The panel only displays the exact reason
## and preserves the current quoted price until a new tick actually applies the
## pending hires. No discount or unit admission is inferred from the UI.
static func _native_refusal(world: SimWorld, command: RaidHireCommand) -> String:
	if world.cpp_failed:
		return NATIVE_BLOCKER
	var owner := world.cpp_owner
	var why := Orders.raid_pending_refusal(world, owner, command)
	if why == Orders.raid_refusal(1):
		return NATIVE_BLOCKER
	if not why.is_empty():
		return why
	return "" if Orders.takes(world, owner, command) else NATIVE_BLOCKER


## Reservation display, not a second admission calculation: each accepted
## pending leaf already carries the price the player confirmed. The world still
## owns the unspent counters; these leaves disappear when their real tick runs.
func _show_raid_budget(world: SimWorld, gold: int, left: int) -> void:
	var count := 0
	var reserved := 0
	if world.cpp_owner != null:
		for order: SimCommand in world._pending:
			if order is RaidHireCommand:
				count += 1
				reserved += (order as RaidHireCommand).price
	_info.text = (
		tr("Gold %d · squads you may still hire tonight: %d") % [gold - reserved, left - count]
	)
	if count > 0:
		_info.text += (
			"\n"
			+ tr("Queued hires: %d squads · %d g reserved until the next tick.") % [count, reserved]
		)


## Expedition hires use only their sim-issued quotes, not keep prices or raid limits.
func _refresh_assault(world: SimWorld) -> void:
	_expedition = true
	var force := world.assault_player
	var left := force.room_left()
	visible = world.get_winner() == SimWorld.NO_WINNER
	if not visible:
		return
	var owner := world.cpp_owner
	var owner_id := owner.get_instance_id() if owner != null else 0
	if world != _priced or owner_id != _priced_owner_id:
		var new_battle := world != _priced
		_clear()
		_priced = world
		_priced_owner_id = owner_id
		if new_battle:
			_requested_open = false
		var ids := force.offers.keys()
		ids.sort()
		for kind: StringName in ids:
			# The owner admits a sparse set of quote indexes. A missing or negative
			# index cannot be hired by C++; the script's replay offers stay intact.
			if owner != null and not owner.can_quote_hire(kind):
				continue
			_prices[kind] = force.offers[kind]
			_roles[kind] = UiTiles.troop_class(world.db.get_unit(kind))
			_add_button(kind)
		_build_filter()
	_title.text = "Expedition reinforcements"
	_scroll.custom_minimum_size = Vector2(0, 127)
	_actions.show()
	_update_roster_visibility()
	var gold := force.gold_left()
	if _shown == Vector2i(gold, left):
		return
	_shown = Vector2i(gold, left)
	_info.text = tr("Gold %d · deployment slots %d") % [gold, left]
	for kind: StringName in _buttons:
		var button := _buttons[kind]
		var name := UiText.unit(kind)
		var price: int = _prices[kind]
		var size := world.db.get_unit(kind).squad_size
		button.text = "%s\n%s" % [name, tr("%d g") % price]
		var hint := "%s · %s · %s" % [name, tr("%d soldiers") % size, tr("%d g") % price]
		var reason := ""
		if left <= 0:
			reason = tr("Free a squad slot before hiring.")
		elif price > gold:
			reason = tr("You need %d more gold.") % (price - gold)
		_set_availability(kind, hint, reason)


func _toggle_roster() -> void:
	if _expedition:
		_requested_open = not _requested_open
		if not _requested_open:
			_inspect(&"")
		_update_roster_visibility()


func _update_roster_visibility() -> void:
	_toggle.text = "Close recruitment" if _requested_open else "Open recruitment"
	_scroll.visible = _requested_open
	_filter.visible = _requested_open and _filter.item_count > 1


func _build_filter() -> void:
	_filter.clear()
	UiTiles.picker_item(_filter, tr("All"), "")
	for role in UiTiles.TROOP_CLASSES:
		if role in _roles.values():
			UiTiles.picker_item(_filter, tr(UiTiles.CLASS_TITLES[role]), String(role))
	UiTiles.picker_select(_filter, String(_role))
	_select_role(_filter.selected)


func _select_role(_index: int) -> void:
	_inspect(&"")
	_role = StringName(UiTiles.picker_value(_filter))
	for kind: StringName in _buttons:
		_buttons[kind].visible = _role == &"" or _roles.get(kind) == _role
	_scroll.set_deferred("scroll_vertical", 0)


func _resize_grid() -> void:
	# Night raids retain their original 440-pixel two-column panel.
	_hires.columns = 1 if _expedition and _scroll.size.x < 332.0 else 2


## One button per hireable squad, cheapest first, at the campaign's price.
func _bind(db: GameDB, state: CampaignState) -> void:
	if not _buttons.is_empty():
		return
	var kinds: Array[StringName] = []
	for id: StringName in db.units:
		var def := db.get_unit(id)
		if def.is_player_offer() and not def.has_tag(&"mercenary"):  # mercenaries: their camp only
			kinds.append(id)
			_prices[id] = state.hire_price(db.get_unit(id))
	kinds.sort_custom(
		func(a: StringName, b: StringName) -> bool:
			return _prices[a] < _prices[b] or (_prices[a] == _prices[b] and String(a) < String(b))
	)
	for id in kinds:
		_add_button(id)


func _add_button(id: StringName) -> void:
	var button := Button.new()
	button.text = "%s · %d g" % [UiText.unit(id), _prices[id]]
	button.focus_mode = Control.FOCUS_NONE
	if _expedition:
		button.custom_minimum_size.y = 44.0
		button.clip_text = true
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(
		func() -> void:
			# Callbacks may run while the simulation owns the world: read widgets
			# only. The collected runner rechecks the command before accepting it.
			if (
				visible
				and _scroll.visible
				and _buttons.get(id) == button
				and button.visible
				and not button.disabled
				and _prices.has(id)
			):
				requested.emit(id, _prices[id])
	)
	UiTiles.inspect_tile(button, _inspect.bind(id))
	_hires.add_child(button)
	_buttons[id] = button


func _set_availability(kind: StringName, hint: String, reason: String) -> void:
	var button := _buttons[kind]
	button.disabled = not reason.is_empty()
	button.set_meta("blocker", reason)
	button.tooltip_text = UiHints.compose(hint, reason)
	if _inspected == kind:
		_inspect(kind)


func _inspect(kind: StringName) -> void:
	_inspected = kind
	var reason := str(_buttons[kind].get_meta("blocker", "")) if _buttons.has(kind) else ""
	_notice.text = ""
	if not reason.is_empty():
		_notice.text = "%s · %s" % [UiText.unit(kind), tr("Unavailable: %s") % tr(reason)]
	_notice.visible = not reason.is_empty()


func _clear() -> void:
	_inspect(&"")
	for button: Button in _buttons.values():
		_hires.remove_child(button)
		button.queue_free()
	_buttons.clear()
	_prices.clear()
	_roles.clear()
	_shown = Vector2i(-1, -1)
	_shown_native.clear()
