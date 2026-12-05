class_name ReinforcePanel
extends PanelContainer
## Night raid reinforcements (RaidHireCommand): up to economy.raid_hires squads hired during
## the raid with the campaign's gold, paid when the raid is over. Shown only while a raid runs
## and the keep may still take a squad tonight; the sandbox turns a choice into the command.

signal requested(kind: StringName, price: int)

var _title := Label.new()
var _info := Label.new()
var _hires := GridContainer.new()
var _buttons: Dictionary[StringName, Button] = {}
var _prices: Dictionary[StringName, int] = {}
## What the buttons show now (gold left, squads left): they are rebuilt only when it changes.
var _shown := Vector2i(-1, -1)
## The raid the buttons were priced for: a new battle prices them again (boons change prices).
var _priced: SimWorld
var _requested_open: bool = false
var _toggle := Button.new()
var _scroll := ScrollContainer.new()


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
	_toggle.pressed.connect(func() -> void: _requested_open = not _requested_open)
	body.add_child(_toggle)
	_scroll.custom_minimum_size = Vector2(370, 127)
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
	_title.text = "Reinforcements"
	_scroll.custom_minimum_size = Vector2(440, 150)
	_toggle.hide()
	_scroll.show()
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
	if _shown == Vector2i(gold, left):
		return
	_shown = Vector2i(gold, left)
	_info.text = tr("Gold %d · squads you may still hire tonight: %d") % [gold, left]
	for kind: StringName in _buttons:
		var button := _buttons[kind]
		var refusal := CampaignBattle.raid_refusal(state, world.db.get_unit(kind))
		var quoted := supplies.raid_price(kind)
		_prices[kind] = quoted if quoted >= 0 else state.hire_price(world.db.get_unit(kind))
		button.text = "%s · %d g" % [UiText.unit(kind), _prices[kind]]
		button.disabled = not refusal.is_empty() or quoted < 0 or quoted > gold
		button.tooltip_text = (
			tr(refusal)
			if not refusal.is_empty()
			else tr("%d soldiers") % world.db.get_unit(kind).squad_size
		)


## Expedition hires use only their sim-issued quotes, not keep prices or raid limits.
func _refresh_assault(world: SimWorld) -> void:
	var force := world.assault_player
	var left := force.room_left()
	visible = world.get_winner() == SimWorld.NO_WINNER
	if not visible:
		return
	if world != _priced:
		_clear()
		_priced = world
		_requested_open = false
		var ids := force.offers.keys()
		ids.sort()
		for kind: StringName in ids:
			_prices[kind] = force.offers[kind]
			_add_button(kind)
	_title.text = "Expedition reinforcements"
	_scroll.custom_minimum_size = Vector2(370, 127)
	_toggle.text = "Close recruitment" if _requested_open else "Open recruitment"
	_toggle.show()
	_scroll.visible = _requested_open
	var gold := force.gold_left()
	if _shown == Vector2i(gold, left):
		return
	_shown = Vector2i(gold, left)
	_info.text = tr("Gold %d · deployment slots %d") % [gold, left]
	for kind: StringName in _buttons:
		var button := _buttons[kind]
		button.text = "%s · %d g" % [UiText.unit(kind), _prices[kind]]
		button.tooltip_text = tr("%d soldiers") % world.db.get_unit(kind).squad_size
		button.disabled = left <= 0 or _prices[kind] > gold


## One button per hireable squad, cheapest first, at the campaign's price.
func _bind(db: GameDB, state: CampaignState) -> void:
	if not _buttons.is_empty():
		return
	var kinds: Array[StringName] = []
	for id: StringName in db.units:
		var def := db.get_unit(id)
		if def.is_hireable() and not def.has_tag(&"mercenary"):  # mercenaries: their camp only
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
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(func() -> void: requested.emit(id, _prices[id]))
	_hires.add_child(button)
	_buttons[id] = button


func _clear() -> void:
	for button: Button in _buttons.values():
		_hires.remove_child(button)
		button.queue_free()
	_buttons.clear()
	_prices.clear()
	_shown = Vector2i(-1, -1)
