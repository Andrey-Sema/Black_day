class_name SquadTray
extends PanelContainer
## Bottom roster; widget callbacks only emit IDs or preset choices, never read SimWorld.

signal squad_selected(id: int, add: bool)
signal group_selected(slot: int)
signal grouping_changed(from_id: int, onto_id: int, slot: int)
signal preset_chosen(index: int)
signal footprint_changed
## These contacts stop before the battlefield's _input; it still needs to suppress an order
## if a second finger lands on a card while a finger is already down on the field.
signal touch_captured(event: InputEventScreenTouch)

const DROP_OTHER_CARD: int = -1
const UNGROUPED: int = 0
const DRAG_DISTANCE: float = 13.0
## Squads of one side from which the roster can fold the squads of one kind and group into one
## card (big garrisons: 40 squads and more did not fit a screen of cards).
const STACK_FROM: int = 24

var _slots := HBoxContainer.new()
var _cards := HBoxContainer.new()
var _roster := ScrollContainer.new()
var _roster_row := HBoxContainer.new()
var _notice := Label.new()
var _presets := MenuButton.new()
var _collapse := Button.new()
var _multiple := CheckButton.new()
var _stack := CheckButton.new()
## Folded cards by "kind:group", their squads, and each squad's card key.
var _stacks: Dictionary[String, Button] = {}
var _stack_members: Dictionary[String, PackedInt32Array] = {}
var _key_of: Dictionary[int, String] = {}
var _stacked_now: bool = false
## The squads a press on a card picks or drags: one, or the whole folded card.
var _drag_ids := PackedInt32Array()
var _by_id: Dictionary[int, Button] = {}
var _by_slot: Dictionary[int, Button] = {}
var _ordered := PackedInt32Array()
var _last_locale: String = ""
var _stage_ready: bool = false
var _detail_tick: int = -1
var _world_key: int = -1
var _layout_version: int = -1
var _last_selection := PackedInt32Array()
var _pointer_id: int = -2
var _squad_id: int = 0
var _origin := Vector2.ZERO
var _cursor := Vector2.ZERO
var _with_add: bool = false
var _is_dragging: bool = false
var _emulated_until: int = 0
var _overlay: Control
var _bar: CommandBar
var _touch: TouchBar
var _mobile_right: float = 12.0


func _init() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	add_child(box)
	var header := HBoxContainer.new()
	box.add_child(header)
	_collapse.text = "Squads"
	_collapse.tooltip_text = "Show or hide the squad roster"
	_collapse.focus_mode = Control.FOCUS_NONE
	_collapse.pressed.connect(_toggle)
	header.add_child(_collapse)
	var tabs := ScrollContainer.new()
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	header.add_child(tabs)
	tabs.add_child(_slots)
	_make_slots()
	_multiple.text = "+"
	_multiple.tooltip_text = "Add squads to selection"
	_multiple.focus_mode = Control.FOCUS_NONE
	header.add_child(_multiple)
	_stack.text = "Stack"
	_stack.tooltip_text = "Fold squads of one kind and group into one card"
	_stack.focus_mode = Control.FOCUS_NONE
	_stack.button_pressed = true
	_stack.visible = false
	_stack.toggled.connect(func(_on: bool) -> void: _detail_tick = -1)
	header.add_child(_stack)
	_presets.text = "Formations"
	_presets.tooltip_text = "Choose a layout, then click or tap its front on the field."
	header.add_child(_presets)
	box.add_child(_roster_row)
	_roster_row.add_child(_scroll_button("‹", -1))
	_roster_row.add_child(_roster)
	_roster_row.add_child(_scroll_button("›", 1))
	_roster.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roster.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_roster.custom_minimum_size.y = 52
	_roster.add_child(_cards)
	box.add_child(_notice)
	_notice.visible = false
	_notice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_notice.add_theme_font_size_override("font_size", 13)
	visibility_changed.connect(_visibility)


## Lies over the bars and the field, under every window (hints, popups, the menu): the tray
## covered the lower half of a building's window (playtest 0.34.0).
func attach(overlay: Control, bar: CommandBar, touch: TouchBar) -> void:
	_overlay = overlay
	_bar = bar
	_touch = touch
	overlay.add_child(self)
	overlay.move_child(self, touch.get_index() + 1)
	set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	offset_left = 12
	offset_right = -12
	hide()
	footprint_changed.connect(_dock)


func sync(
	world: SimWorld, selection: Selection, shown: bool, mobile: bool, staging: bool = false
) -> void:
	visible = shown
	if not visible:
		return
	var locale := TranslationServer.get_locale()
	if locale != _last_locale or staging != _stage_ready:
		_last_locale = locale
		_stage_ready = staging
		_make_presets()
	refresh(world, selection, 1 if world.attacker_controlled else 0)
	offset_right = -_mobile_right if mobile else (-12.0 if _overlay.size.x < 760.0 else -300.0)
	_dock()


func layout_mobile_safe(left: float, right: float) -> void:
	offset_left = maxf(12.0, left + 8.0)
	_mobile_right = maxf(12.0, right + 8.0)
	offset_right = -_mobile_right


func _dock() -> void:
	var bottom := 12.0
	if _bar.visible:
		bottom = maxf(bottom, _overlay.size.y - _bar.position.y + 4.0)
	if _touch.visible:
		bottom = maxf(bottom, _overlay.size.y - _touch.position.y + 4.0)
	offset_bottom = -bottom
	offset_top = -bottom - get_combined_minimum_size().y


func _make_slots() -> void:
	for slot in range(SquadGroupLayout.COUNT + 1):
		var button := Button.new()
		button.custom_minimum_size = Vector2(43, 32)
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(group_selected.emit.bind(slot))
		_by_slot[slot] = button
		_slots.add_child(button)


func _make_presets() -> void:
	var popup := _presets.get_popup()
	popup.clear()
	for index in SquadPreset.LABELS.size():
		popup.add_item(tr(SquadPreset.LABELS[index]), index)
		popup.set_item_tooltip(index, SquadPreset.preview(index))
	popup.add_separator()
	popup.add_item(
		(
			tr("Stages your four starting siege engines")
			if _stage_ready
			else tr("Engines keep their own orders")
		)
	)
	popup.set_item_disabled(popup.item_count - 1, true)
	if not popup.id_pressed.is_connected(preset_chosen.emit):
		popup.id_pressed.connect(preset_chosen.emit)


func _toggle() -> void:
	_roster_row.visible = not _roster_row.visible
	footprint_changed.emit()


func _visibility() -> void:
	if not is_visible_in_tree():
		_clear_pointer()
		_presets.get_popup().hide()
		notice_cleared()


func notice_cleared() -> void:
	_notice.hide()
	_notice.text = ""


## Safe frame only. Retains existing button instances across snapshots and live order changes.
func refresh(world: SimWorld, selection: Selection, team: int) -> void:
	var layout := selection.group_layout()
	var roster: Dictionary[int, SimSquad] = {}
	for squad: SimSquad in world.squads:
		if squad.team == team and Selection.can_pick(squad):
			roster[squad.id] = squad
	var ids := PackedInt32Array(roster.keys())
	if ids.size() != layout.order.size():
		layout.remember(ids)
	var stacked := _stack.button_pressed and roster.size() >= STACK_FROM
	_stack.visible = roster.size() >= STACK_FROM
	if stacked != _stacked_now:
		_clear_cards()
		_stacked_now = stacked
		_detail_tick = -1
	if not stacked:
		for id: int in _by_id.keys():
			if not roster.has(id):
				_by_id[id].queue_free()
				_by_id.erase(id)
	var selected := selection.ids()
	var changed_order := layout.order != _ordered
	var changed_groups := layout.revision != _layout_version or selected != _last_selection
	var details_changed := (
		changed_order
		or changed_groups
		or world.tick != _detail_tick
		or _world_key != world.get_instance_id()
	)
	if not details_changed:
		return
	_sync_slots(layout, selection)
	_presets.disabled = selection.is_empty()
	if stacked:
		_refresh_stacks(roster, layout, selection)
	else:
		_refresh_cards(world, roster, layout, selection, changed_order)
	_ordered = layout.order.duplicate()
	_layout_version = layout.revision
	_last_selection = selected
	_detail_tick = world.tick
	_world_key = world.get_instance_id()


func _refresh_cards(
	world: SimWorld,
	roster: Dictionary[int, SimSquad],
	layout: SquadGroupLayout,
	selection: Selection,
	changed_order: bool
) -> void:
	for index in layout.order.size():
		var id := layout.order[index]
		var squad := roster[id]
		var button: Button = _by_id.get(id)
		if button == null:
			button = _add_card(squad)
		elif _world_key != world.get_instance_id():
			button.icon = UiIcons.unit(squad.def)
		if changed_order:
			_cards.move_child(button, index)
		_refresh_card(button, squad, layout.group_of(id), selection.has(id))


## One card for the squads of each kind and group, in the order of their first squad.
func _refresh_stacks(
	roster: Dictionary[int, SimSquad], layout: SquadGroupLayout, selection: Selection
) -> void:
	var keys: Array[String] = []
	var members: Dictionary[String, PackedInt32Array] = {}
	for id: int in layout.order:
		var key := "%s:%d" % [roster[id].def.id, layout.group_of(id)]
		var list: PackedInt32Array = members.get(key, PackedInt32Array())
		if list.is_empty():
			keys.append(key)
		list.append(id)
		members[key] = list
	for key: String in _stacks.keys():
		if not members.has(key):
			_cards.remove_child(_stacks[key])
			_stacks[key].queue_free()
			_stacks.erase(key)
	_by_id.clear()
	_key_of.clear()
	_stack_members = members
	for index in keys.size():
		var key := keys[index]
		var list := members[key]
		var first := roster[list[0]]
		var button: Button = _stacks.get(key)
		if button == null:
			button = _add_card(first, key)
			_stacks[key] = button
		if button.get_index() != index:
			_cards.move_child(button, index)
		var icon := UiIcons.unit(first.def)
		if button.icon != icon:
			button.icon = icon
		var squads: Array[SimSquad] = []
		var chosen := true
		for id: int in list:
			squads.append(roster[id])
			_by_id[id] = button
			_key_of[id] = key
			chosen = chosen and selection.has(id)
		_refresh_stack(button, squads, layout.group_of(list[0]), chosen)


func _refresh_stack(button: Button, squads: Array[SimSquad], slot: int, chosen: bool) -> void:
	if squads.size() == 1:
		_refresh_card(button, squads[0], slot, chosen)
		return
	var count := 0
	var hp := 0
	var total := 0
	var routed := 0
	for squad in squads:
		count += squad.members.size()
		routed += int(squad.routed)
		for soldier: SimUnit in squad.members:
			hp += soldier.hp
			total += soldier.max_hp
	var health := roundi(hp * 100.0 / maxi(1, total))
	var badge := str(slot) + " · " if slot > 0 else ""
	var label := "%s×%d\n%d" % [badge, squads.size(), count]
	if button.text != label:
		button.text = label
	var hint := (
		tr("%s · %d squads\n%d fighters · %d%% health\nClick: select them all")
		% [UiText.unit(squads[0].def.id), squads.size(), count, health]
	)
	if button.tooltip_text != hint:
		button.tooltip_text = hint
	button.set_pressed_no_signal(chosen)
	button.self_modulate = (
		Color("ffb3a0") if health < 40 or routed * 2 > squads.size() else Color.WHITE
	)


## Frees every card (switching between single and folded cards).
func _clear_cards() -> void:
	for child in _cards.get_children():
		_cards.remove_child(child)
		child.queue_free()
	_by_id.clear()
	_stacks.clear()
	_stack_members.clear()
	_key_of.clear()
	_ordered = PackedInt32Array()


func _sync_slots(layout: SquadGroupLayout, selection: Selection) -> void:
	for slot: int in _by_slot:
		var button := _by_slot[slot]
		button.text = "—" if slot == UNGROUPED else "%d · %d" % [slot, layout.members(slot).size()]
		button.tooltip_text = (
			tr("Drop a squad here to remove it from its group.")
			if slot == UNGROUPED
			else tr("Select group %d. Drag squads here to add them.") % slot
		)
		var ids := layout.members(slot)
		button.modulate = (
			Color("ffe4af") if not ids.is_empty() and ids == selection.ids() else Color.WHITE
		)


func _add_card(squad: SimSquad, key: String = "") -> Button:
	var button := Button.new()
	button.custom_minimum_size = Vector2(69, 45)
	button.icon = UiIcons.unit(squad.def)
	button.add_theme_constant_override("icon_max_width", 28)
	button.add_theme_font_size_override("font_size", 13)
	button.focus_mode = Control.FOCUS_NONE
	button.toggle_mode = true
	if key.is_empty():
		button.gui_input.connect(_on_card_input.bind(squad.id))
	else:
		button.gui_input.connect(_on_stack_input.bind(key))
	_cards.add_child(button)
	_by_id[squad.id] = button
	return button


func _refresh_card(button: Button, squad: SimSquad, slot: int, chosen: bool) -> void:
	var mode := _status(squad)
	var count := squad.members.size()
	var hp := 0
	var total := 0
	for soldier: SimUnit in squad.members:
		hp += soldier.hp
		total += soldier.max_hp
	var health := roundi(hp * 100.0 / maxi(1, total))
	var badge := str(slot) + " · " if slot > 0 else ""
	var label := "%s%d\n%s" % [badge, count, mode]
	if button.text != label:
		button.text = label
	var hint := (
		tr("%s · %s\n%d fighters · %d%% health · %d morale\n%s")
		% [
			UiText.unit(squad.def.id),
			tr(SquadPreset.ROLES[SquadPreset.role(squad.def)]),
			count,
			health,
			squad.resolve,
			mode
		]
	)
	if button.tooltip_text != hint:
		button.tooltip_text = hint
	button.set_pressed_no_signal(chosen)
	button.self_modulate = Color("ffb3a0") if health < 40 or squad.routed else Color.WHITE


func _status(squad: SimSquad) -> String:
	if squad.routed:
		return tr("Routed")
	if squad.wall_section >= 0:
		return tr("On wall")
	match squad.order:
		SimSquad.Order.MOVE:
			return tr("Moving")
		SimSquad.Order.ATTACK, SimSquad.Order.ATTACK_MOVE:
			return tr("Attacking")
		SimSquad.Order.RETREAT:
			return tr("Retreating")
	return tr("Fighting") if squad.mode == SimSquad.Mode.ENGAGE else tr("Holding")


func say(message: String) -> void:
	_notice.text = message
	_notice.visible = not message.is_empty()
	footprint_changed.emit()


func _scroll_button(label: String, direction: int) -> Button:
	var button := Button.new()
	button.text = label
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.x = 32
	button.tooltip_text = tr("Scroll squads")
	button.pressed.connect(func() -> void: _roster.scroll_horizontal += direction * 216)
	return button


## A folded card answers for its first squad still standing (the card outlives the squad it
## was made for).
func _on_stack_input(event: InputEvent, key: String) -> void:
	var members: PackedInt32Array = _stack_members.get(key, PackedInt32Array())
	if not members.is_empty() and _by_id.has(members[0]):
		_on_card_input(event, members[0])


func _on_card_input(event: InputEvent, id: int) -> void:
	if _squad_id > 0:
		return
	var touch := event as InputEventScreenTouch
	var mouse := event as InputEventMouseButton
	if touch != null and touch.pressed:
		_pointer_id = touch.index
		_emulated_until = Time.get_ticks_msec() + 250
	elif (
		mouse != null
		and mouse.pressed
		and mouse.button_index == MOUSE_BUTTON_LEFT
		and not (
			mouse.device == InputEvent.DEVICE_ID_EMULATION
			and Time.get_ticks_msec() < _emulated_until
		)
	):
		_pointer_id = -1
	else:
		return
	var button := _by_id[id]
	_begin_pointer(id, button.get_global_transform_with_canvas() * _event_position(event))
	button.accept_event()


func _begin_pointer(id: int, at: Vector2) -> void:
	var key: String = _key_of.get(id, "")
	_drag_ids = PackedInt32Array([id])
	if _stacked_now and _stack_members.has(key):
		_drag_ids = _stack_members[key]
	_origin = at
	_cursor = at
	_with_add = _multiple.button_pressed or Input.is_action_pressed(&"add_to_selection")
	_squad_id = id


func _input(event: InputEvent) -> void:
	var touch := event as InputEventScreenTouch
	if _squad_id == 0:
		_start_touch(touch)
		return
	var contact := event as InputEventScreenDrag
	var mouse := event as InputEventMouseButton
	var motion := event as InputEventMouseMotion
	if (contact != null and contact.index == _pointer_id) or (motion != null and _pointer_id == -1):
		_cursor = _event_position(event)
		_is_dragging = _is_dragging or _cursor.distance_to(_origin) >= DRAG_DISTANCE
		queue_redraw()
	elif (
		(touch != null and touch.index == _pointer_id and not touch.pressed)
		or (
			mouse != null
			and _pointer_id == -1
			and not mouse.pressed
			and mouse.button_index == MOUSE_BUTTON_LEFT
		)
	):
		if touch != null:
			touch_captured.emit(touch)
		_finish_pointer(_event_position(event), touch != null and touch.canceled)
	else:
		return
	get_viewport().set_input_as_handled()


func _start_touch(touch: InputEventScreenTouch) -> void:
	if touch == null or not touch.pressed or not _point_in(_roster, touch.position):
		return
	for id: int in _by_id:
		if _point_in(_by_id[id], touch.position):
			_pointer_id = touch.index
			_emulated_until = Time.get_ticks_msec() + 250
			_begin_pointer(id, touch.position)
			touch_captured.emit(touch)
			get_viewport().set_input_as_handled()
			return


func _finish_pointer(point: Vector2, canceled: bool) -> void:
	if not canceled:
		if _is_dragging or point.distance_to(_origin) >= DRAG_DISTANCE:
			_drop(point)
		elif _drag_ids.size() > 1:
			_select_many(_drag_ids, _with_add)
		else:
			squad_selected.emit(_squad_id, _with_add)
	_clear_pointer()


## A folded card picks all its squads: alone, or (adding) the ones not picked yet; when all of
## them are picked already, adding drops them. The selection toggles squad by squad.
func _select_many(ids: PackedInt32Array, add: bool) -> void:
	if not add:
		squad_selected.emit(ids[0], false)
		for index in range(1, ids.size()):
			squad_selected.emit(ids[index], true)
		return
	var all := true
	for id in ids:
		all = all and id in _last_selection
	for id in ids:
		if all or id not in _last_selection:
			squad_selected.emit(id, true)


func _drop(point: Vector2) -> void:
	var moving := _drag_ids if not _drag_ids.is_empty() else PackedInt32Array([_squad_id])
	for slot: int in _by_slot:
		if _point_in(_by_slot[slot], point):
			for squad_id in moving:
				grouping_changed.emit(squad_id, 0, slot)
			return
	if not _point_in(_roster, point):
		return
	for id: int in _by_id:
		if id not in moving and _point_in(_by_id[id], point):
			for squad_id in moving:
				grouping_changed.emit(squad_id, id, DROP_OTHER_CARD)
			return


func _clear_pointer() -> void:
	_pointer_id = -2
	_squad_id = 0
	_drag_ids = PackedInt32Array()
	_is_dragging = false
	queue_redraw()


func _draw() -> void:
	if _is_dragging:
		var at := get_global_transform_with_canvas().affine_inverse() * _cursor
		draw_circle(at, 15.0, Color(0.95, 0.76, 0.38, 0.70))


static func _point_in(control: Control, point: Vector2) -> bool:
	return (
		control.is_visible_in_tree()
		and Rect2(Vector2.ZERO, control.size).has_point(
			control.get_global_transform_with_canvas().affine_inverse() * point
		)
	)


static func _event_position(event: InputEvent) -> Vector2:
	if event is InputEventMouse:
		return (event as InputEventMouse).position
	if event is InputEventScreenTouch:
		return (event as InputEventScreenTouch).position
	return (event as InputEventScreenDrag).position
