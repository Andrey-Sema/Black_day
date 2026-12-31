# gdlint: disable=max-file-lines
class_name BattleSandboxInput
extends RefCounted
## Queues battlefield input while the runner owns the world and handles it after collection.

enum TrayAction { SELECT, GROUP, DROP, PRESET }
const BATTLE_PROJECTION := BattleSpace.PROJECTION
const PLAYER_TEAM: int = 0
const FEEDBACK_MSEC: int = 950
const CLICK_DISTANCE: float = 4.0  ## viewport pixels
const SPEED_ACTIONS: Array[StringName] = [&"speed_1", &"speed_2", &"speed_3"]

var show_debug: bool = OS.is_debug_build()

var _battle: BattleSession
var _orders: BattleOrders
var _siege_requests: SiegeRequests
var _drag_start: Vector2 = Vector2.ZERO
var _dragging: bool = false
var _touch := TouchGesture.new()
var _gesture := OrderGesture.new()
var _touch_preview := OrderGesture.new()
var _pending_input: Array[BattleInput] = []
var _double_click: bool = false
var _watched_contacts: Dictionary[int, BattleInput] = {}
var _touch_mode: TouchBar.Mode = TouchBar.Mode.CAMERA
var _confirmed_at := Vector2.ZERO
var _confirmed_until: int = 0
var _tray: Array[Vector3i] = []
var _preset: int = -1


## Captures modifiers and time when the event arrives, before it waits in the queue.
class BattleInput:
	extends RefCounted
	var event: InputEvent
	var toggle_selection: bool
	var assign_group: bool
	var received_at: int
	var touch_mode: TouchBar.Mode = TouchBar.Mode.CAMERA
	var field_contact: bool = true

	func _init(p_event: InputEvent) -> void:
		event = p_event
		toggle_selection = Input.is_action_pressed(&"add_to_selection")
		assign_group = Input.is_action_pressed(&"group_assign")
		received_at = Time.get_ticks_msec()


func _init(battle: BattleSession, orders: BattleOrders, siege_requests: SiegeRequests) -> void:
	_battle = battle
	_orders = orders
	_siege_requests = siege_requests


func reset_gestures() -> void:
	_dragging = false
	_gesture.cancel()
	_touch.reset()
	_confirmed_until = 0
	_preset = -1


func clear_pending() -> void:
	reset_gestures()
	_pending_input.clear()
	_tray.clear()
	_watched_contacts.clear()


func cancel_mobile_contacts() -> void:
	reset_gestures()
	for i in range(_pending_input.size() - 1, -1, -1):
		var event := _pending_input[i].event
		if event is InputEventScreenTouch or event is InputEventScreenDrag:
			_pending_input.remove_at(i)
	_watched_contacts.clear()
	_orders.armed_action = &""
	_battle._hud.touch.reset_mode()


func is_dragging() -> bool:
	return _dragging or _gesture.active


## Preparations: where the line of posts being drawn begins (field px), INF without one.
func post_line_start() -> Vector2:
	if _gesture.posting and _gesture.dragged(FramePointer.in_viewport(_battle.get_viewport())):
		return _gesture.start
	return Vector2.INF


func draw_preview() -> void:
	var mouse := FramePointer.local(_battle)
	var viewport_mouse := FramePointer.in_viewport(_battle.get_viewport())
	var preview := _gesture
	_touch_preview.cancel()
	var hud := _battle._hud
	if hud.mobile_controls and _touch.single_contact() and hud.touch.mode == _touch_mode:
		var to_world := _battle.get_global_transform_with_canvas().affine_inverse()
		viewport_mouse = _touch.last_point()
		mouse = to_world * viewport_mouse
		var start := to_world * _touch.start
		if _touch_mode == TouchBar.Mode.FORMATION:
			_touch_preview.press(BATTLE_PROJECTION.affine_inverse() * start, _touch.start)
			preview = _touch_preview
		elif _touch_mode == TouchBar.Mode.SELECT:
			var box := Rect2(start, mouse - start).abs()
			_battle.draw_rect(box, Color(1, 1, 0.3, 0.9), false, 2.0)
	preview.draw_preview(
		_battle,
		_battle.world,
		_battle.selection,
		_orders,
		mouse,
		viewport_mouse,
		Input.is_action_pressed(&"add_to_selection") and not hud.mobile_controls
	)
	var remaining := _confirmed_until - Time.get_ticks_msec() if _confirmed_until > 0 else 0
	if remaining > 0:
		var fade := float(remaining) / FEEDBACK_MSEC
		var radius := lerpf(25.0, 13.0, fade) / _battle._camera.zoom.x
		var tint := Color(0.93, 0.80, 0.42, minf(fade * 2.0, 1.0))
		_battle.draw_circle(_confirmed_at, radius, tint, false, 2.5 / _battle._camera.zoom.x, true)
	elif _confirmed_until > 0:
		_confirmed_until = 0
	if _dragging:
		_battle.draw_rect(
			Rect2(_drag_start, mouse - _drag_start).abs(), Color(1, 1, 0.3, 0.9), false, 2.0
		)


## Watch raw press and release before GUI dispatch. A Control may eat either contact, and
## a GUI finger must not turn a two-finger gesture into a battlefield tap. receive() marks
## contacts that make it through the GUI as field contacts without altering event order.
func watch_touch(event: InputEventScreenTouch) -> void:
	if not _battle._hud.mobile_controls:
		return
	var entry := BattleInput.new(event)
	entry.field_contact = false
	_watched_contacts[event.index] = entry
	_pending_input.append(entry)


func receive(event: InputEvent) -> void:
	var hud := _battle._hud
	if _battle.runner == null or event.is_echo() or hud.bindings.visible:
		return
	if event.is_action_pressed(&"ui_cancel"):
		reset_gestures()
		if hud.engines.aiming or hud.engines.field_selected or hud.engines.camp_armed():
			hud.engines.clear_field_selection()
			hud.engines.cancel_camp()
			_battle.get_viewport().set_input_as_handled()
			return
		# Menus handle cancel immediately without accessing the simulation.
		hud.cancel(not _battle._story.open, _battle._can_continue())
		_battle.get_viewport().set_input_as_handled()
		return
	if _battle._story.open or hud.menu.visible:
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_queue_contact(event, hud)
		return
	if hud.mobile_controls and event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	# Input can arrive while the background job owns the world.
	if (
		event.is_pressed()
		or event.is_action_released(&"select")
		or event.is_action_released(&"order")
	):
		if not event is InputEventMouseMotion:
			_pending_input.append(BattleInput.new(event))


func _queue_contact(event: InputEvent, hud: BattleHud) -> void:
	var contact := event as InputEventScreenTouch
	if hud.mobile_controls and contact != null:
		var watched: BattleInput = _watched_contacts.get(contact.index)
		if watched != null:
			watched.event = event
			watched.field_contact = true
			watched.touch_mode = hud.touch.mode
			_watched_contacts.erase(contact.index)
			return
	var entry := BattleInput.new(event)
	entry.touch_mode = hud.touch.mode
	_pending_input.append(entry)


func arm_placement(action: SiegeCommand.Action, profile: StringName) -> void:
	_siege_requests.placing.arm(action, profile)
	if _battle._hud.mobile_controls:
		_battle._hud.touch.reset_mode()
		_battle._hud.touch.show_placement(true)
		_battle._hud.bar.hide()
		_battle._hud.building_popup.hide()
		_battle._hud.tower_popup.hide()
		_battle._hud.wall_popup.hide()


func request_action(action: StringName) -> void:
	if _battle.runner == null:
		return
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	_pending_input.append(BattleInput.new(event))


## HUD requests contain IDs only; any squad/world reads happen in flush().
func select_tray_squad(id: int, add: bool) -> void:
	_tray.append(Vector3i(TrayAction.SELECT, id, int(add)))


func select_tray_group(slot: int) -> void:
	_tray.append(Vector3i(TrayAction.GROUP, slot, 0))


func group_tray_squad(from_id: int, onto_id: int, slot: int) -> void:
	_tray.append(Vector3i(TrayAction.DROP, from_id, onto_id if slot < 0 else -slot))


func arm_tray_preset(index: int) -> void:
	_tray.append(Vector3i(TrayAction.PRESET, index, 0))


func _flush_tray() -> void:
	var requests := _tray
	_tray = []
	var hud := _battle._hud
	if hud.touch_blocked():
		_preset = -1
		return
	if not requests.is_empty():
		_battle._campaign.stop_recruiting()  # another squad was picked
	var layout := _battle.selection.group_layout()
	for item: Vector3i in requests:
		match item.x:
			TrayAction.SELECT:
				if _tray_live(item.y):
					_battle.selection.toggle_id(item.y, item.z != 0)
					_preset = -1
					hud.squad_tray.say("")
			TrayAction.GROUP:
				_battle.selection.select_slot(item.y)
				_preset = -1
				hud.squad_tray.say("")
			TrayAction.DROP:
				_group_tray(item.y, item.z, layout)
			TrayAction.PRESET:
				_arm_preset(item.y)


func _tray_live(id: int) -> bool:
	var squad := _battle.world.get_squad(id)
	var team := 1 if _battle.world.attacker_controlled else PLAYER_TEAM
	return squad != null and squad.team == team and Selection.can_pick(squad)


func _group_tray(id: int, dest: int, layout: SquadGroupLayout) -> void:
	if not _tray_live(id):
		return
	var hud := _battle._hud
	if dest > 0:
		if not _tray_live(dest) or not layout.combine(id, dest):
			hud.squad_tray.say(tr("All ten groups are in use. Drop on an existing group."))
			return
	else:
		layout.move(id, -dest)
	var slot := layout.group_of(id)
	if slot > 0:
		_battle.selection.select_slot(slot)
	else:
		_battle.selection.select_ids(PackedInt32Array([id]))
	hud.squad_tray.say("")


func _arm_preset(index: int) -> void:
	var staging := _battle._preparing_expedition()
	if index < 0 or index >= SquadPreset.LABELS.size():
		return
	if _battle.selection.is_empty() and not staging:
		return
	var hud := _battle._hud
	_preset = index
	_orders.armed_action = &""
	_gesture.cancel()
	_siege_requests.placing.cancel()
	hud.engines.clear_field_selection()
	hud.engines.cancel_camp()
	if hud.mobile_controls:
		hud.touch.arm_order()
	var tip := (
		"Stage %s: right-click or tap the front in your expedition camp."
		if staging
		else "Place %s: choose the front on the field."
	)
	hud.squad_tray.say(tr(tip) % tr(SquadPreset.LABELS[index]))


func _place_preset(point: Vector2, queued: bool) -> void:
	var world := _battle.world
	var hud := _battle._hud
	if _battle._preparing_expedition():
		var stage := SquadPreset.assault_stage(world, _battle.selection.ids(), _preset, point)
		if stage.is_empty():
			hud.squad_tray.say(tr(ExpeditionEngineStage.REFUSED))
			return
		_battle._campaign.receive("stage_expedition", JSON.stringify(stage))
		_preset = -1
		hud.squad_tray.say("")
		return
	var orders := SquadPreset.commands(world, _battle.selection.ids(), _preset, point, queued)
	if orders.is_empty():
		hud.squad_tray.say(
			tr("The formation does not fit here. Choose clear ground and ground squads.")
		)
		return
	var accepted := 0
	var preparing := _battle.scenario == 0 and _battle._campaign.state.can_manage()
	if preparing:
		for command: MoveCommand in orders:
			_battle._campaign.post(world, command.squad_ids, command.point)
		hud.squad_tray.say(tr("Deployment requested for %d squads.") % orders.size())
	else:
		for command: MoveCommand in orders:
			var before := _battle.replay.commands.size()
			_battle._submit(command)
			accepted += int(_battle.replay.commands.size() > before)
		hud.squad_tray.say(tr("Formation queued: %d of %d squads.") % [accepted, orders.size()])
	_preset = -1
	hud.formations += int(preparing or accepted > 0)


## Run after the battle collects its background ticks.
func flush() -> void:
	_flush_tray()
	for input in _pending_input:
		if input.event is InputEventScreenTouch or input.event is InputEventScreenDrag:
			_handle_touch(input.event, input.touch_mode, input.field_contact)
			continue
		var action := _input_action(input.event)
		var history := _battle._review.frame_history
		if action != &"" and history != null:
			(
				history
				. trace(
					Time.get_ticks_usec(),
					"action",
					{
						"name": String(action),
						"input_us": input.received_at * 1000,
						"pressed": input.event.is_pressed(),
						"selection": Array(_battle.selection.ids()).slice(0, 64),
					}
				)
			)
		if action in [&"select", &"order", &"zoom_in", &"zoom_out"]:
			_handle_pointer(action, input)
		elif action != &"":
			_handle_shortcut(action, input)
	_pending_input.clear()
	_watched_contacts.clear()
	_finish_lost_drag()


func _handle_touch(event: InputEvent, mode_at_event: TouchBar.Mode, field_contact: bool) -> void:
	var hud := _battle._hud
	if hud.mobile_controls and hud.touch_blocked():
		_touch.reset()
		return
	var contact := event as InputEventScreenTouch
	if field_contact and contact != null and contact.pressed and not _touch.active():
		_touch_mode = mode_at_event
	var pan_single := (
		hud.mobile_controls and _touch_mode in [TouchBar.Mode.CAMERA, TouchBar.Mode.ORDER]
	)
	var kind := _touch.feed(event, pan_single, field_contact)
	if kind == TouchGesture.Kind.CAMERA:
		var camera := _battle._camera
		if not is_equal_approx(_touch.zoom, 1.0):
			camera.zoom_at(_touch.end - _touch.pan, _touch.zoom)
		camera.center_on(camera.position - _touch.pan / camera.zoom)
	elif hud.mobile_controls:
		if _touch_mode == hud.touch.mode:
			if (
				_preset >= 0
				and kind == TouchGesture.Kind.TAP
				and _touch_mode == TouchBar.Mode.ORDER
			):
				var local := (
					_battle.get_global_transform_with_canvas().affine_inverse() * _touch.end
				)
				_place_preset(BATTLE_PROJECTION.affine_inverse() * local, false)
				if _preset < 0:
					hud.touch.reset_mode()
			else:
				_handle_mobile_gesture(kind, _touch_mode)
	elif kind in [TouchGesture.Kind.TAP, TouchGesture.Kind.DRAG]:
		var point := _battle.get_global_transform_with_canvas().affine_inverse() * _touch.end
		if kind == TouchGesture.Kind.TAP and _handle_engine_click(point):
			return
		var team := 1 if _battle.world.attacker_controlled else PLAYER_TEAM
		var own := Selection.unit_at(
			_battle.world.units, point, BATTLE_PROJECTION, _battle.ticker.drawn_alpha, team, true
		)
		if (
			kind == TouchGesture.Kind.TAP
			and not _siege_requests.placing.active
			and _open_tower(point)
		):
			return
		if kind == TouchGesture.Kind.TAP and own == null and not _battle.selection.ids().is_empty():
			_handle_order(_touch.end, true, false)
			_handle_order(_touch.end, false, false)
		else:
			_handle_selection(_touch.start, true, false, false)
			_handle_selection(_touch.end, false, false, false)


func _handle_mobile_gesture(kind: TouchGesture.Kind, mode: TouchBar.Mode) -> void:
	if kind not in [TouchGesture.Kind.TAP, TouchGesture.Kind.DRAG]:
		return
	var hud := _battle._hud
	var point := _battle.get_global_transform_with_canvas().affine_inverse() * _touch.end
	if _siege_requests.placing.active:
		if kind == TouchGesture.Kind.TAP and _siege_requests.place(_battle.world, point):
			hud.tower_popup.hide()
			if _siege_requests.placing.operation == SiegeCommand.Action.BUILD_BUILDING:
				# A second tap must not buy a duplicate or silently upgrade a new building.
				_siege_requests.placing.cancel()
				hud.touch.show_placement(false)
		return
	if kind == TouchGesture.Kind.TAP:
		var engines := hud.engines
		if (
			_attempt_tower_focus(point)
			or (
				(mode != TouchBar.Mode.ORDER or engines.aiming or engines.camp_armed())
				and _handle_engine_click(point)
			)
		):
			return
		if mode == TouchBar.Mode.ORDER:
			if not hud.touch.special_order:
				_orders.armed_action = &""
			if _orders.armed_action == &"set_rally_point":
				_orders.click(
					_battle.world,
					_battle.selection.ids(),
					BATTLE_PROJECTION.affine_inverse() * point,
					-1,
					false
				)
				hud.touch.reset_mode()
				_confirm(BATTLE_PROJECTION * _orders.rally)
				return
			_mobile_order(_touch.end, _touch.end, point)
			return
	if mode == TouchBar.Mode.FORMATION:
		if (
			kind == TouchGesture.Kind.DRAG
			and _touch.start.distance_to(_touch.end) >= OrderGesture.DRAW_LINE_DISTANCE
		):
			_orders.armed_action = &""
			_mobile_order(_touch.start, _touch.end, point, true)
		else:
			hud.touch.show_notice("Drag farther to set a formation.")
		return
	var toggle := mode == TouchBar.Mode.SELECT
	var start := _touch.end if kind == TouchGesture.Kind.TAP else _touch.start
	_handle_selection(start, true, false, toggle)
	_handle_selection(_touch.end, false, false, toggle)


func _mobile_order(from: Vector2, to: Vector2, point: Vector2, formation: bool = false) -> void:
	var commands := _battle.replay.commands.size()
	var preparing := _battle.scenario == 0 and _battle._campaign.state.can_manage()
	_handle_order(from, true, false)
	_handle_order(to, false, false)
	var touch := _battle._hud.touch
	if preparing:
		# The campaign validates posts on its next frame and shows any refusal in its panel.
		touch.reset_mode()
	elif _battle.replay.commands.size() > commands:
		touch.reset_mode()
		_confirm(point)
	else:
		_confirmed_until = 0
		if FormationPlan.collect(_battle.world, _battle.selection.ids()).is_empty():
			touch.reset_mode()
			touch.show_notice("Select a living squad first.")
		elif formation:
			touch.show_notice("The formation does not fit here.")
		else:
			touch.show_notice("Order refused. Try another target.")


func _confirm(point: Vector2) -> void:
	_confirmed_at = point
	_confirmed_until = Time.get_ticks_msec() + FEEDBACK_MSEC


func _mobile_back() -> void:
	reset_gestures()
	var hud := _battle._hud
	if hud.options_popup.visible:
		hud.options_popup.close_requested.emit()
	elif hud.music.visible:
		hud.music.close()
	elif hud.bindings.visible:
		hud.bindings.hide()
	elif hud.field_guide.visible:
		hud.field_guide.toggle()
	elif hud.journal.dismiss():
		return
	elif hud.menu.visible or hud.story.visible:
		hud.cancel(not _battle._story.open, _battle._can_continue())
	elif _siege_requests.placing.active:
		_siege_requests.placing.cancel()
	elif hud.engines.aiming or hud.engines.camp_armed():
		hud.engines.cancel_aim()
		hud.engines.cancel_camp()
	elif hud.touch.mode != TouchBar.Mode.CAMERA:
		_orders.armed_action = &""
		hud.touch.reset_mode()
	elif hud.tower_popup.visible or hud.wall_popup.visible or hud.building_popup.visible:
		hud.cancel(not _battle._story.open, _battle._can_continue())
	elif hud.bar.visible:
		hud.bar.hide()
	else:
		hud.cancel(not _battle._story.open, _battle._can_continue())


func _input_action(event: InputEvent) -> StringName:
	var requested := event as InputEventAction
	if requested != null and requested.action == &"touch_back":
		return requested.action
	if event.is_pressed():
		return InputConfig.action_pressed(event)
	if _dragging and event.is_action_released(&"select"):
		return &"select"
	if _gesture.active and event.is_action_released(&"order"):
		return &"order"
	return &""


func _handle_shortcut(action: StringName, input: BattleInput) -> void:
	if (
		(_battle._road_view or _battle._story.strategic_prologue)
		and action == &"switch_battlefield"
	):
		return
	if action == &"restart_battle":
		if _battle._road_view:
			return
		if (
			_battle._story.strategic_prologue
			and (
				_battle._campaign.retry.is_empty()
				or _battle._campaign.state.phase == CampaignState.Phase.VICTORY
			)
		):
			return
	var side := SideButtons.ACTIONS.find(action)
	if side >= 0:
		_pick_side(side, input.toggle_selection)
		return
	var speed := SPEED_ACTIONS.find(action)
	if speed >= 0:
		_battle.ticker.time_scale = float(speed + 1)
		return
	var label := String(action)
	if label.begins_with("formation_"):
		_battle._hud.formations += 1  # the tutorial's formation step
	var group := label.trim_prefix("group_").to_int() if label.begins_with("group_") else 0
	if group > 0:
		_battle._campaign.stop_recruiting()
		if input.assign_group:
			_battle.selection.assign_group(group)
		elif (
			input.event.is_action_pressed(action, false, true)
			and _battle.selection.recall_group(group, input.received_at)
		):
			_focus_selection()
		return
	match action:
		&"touch_back":
			_mobile_back()
		&"pause":
			_battle.ticker.paused = not _battle.ticker.paused
		&"restart_battle":
			var campaign := _battle._campaign
			var retry := _battle.scenario == 0 and not campaign.retry.is_empty()
			if retry and campaign.state.phase != CampaignState.Phase.VICTORY:
				campaign.receive("retry", "")  # a story day restarts from its morning
			else:
				_battle._new_battle()
		&"switch_battlefield":
			if not _battle._story.demo:
				_battle.scenario = (_battle.scenario + 1) % 6
				_battle._new_battle()
		&"toggle_debug":
			show_debug = not show_debug
		&"bug_report":
			_battle._start_manual_report(input.received_at * 1000)
		&"focus_selection":
			_focus_selection()
		&"open_bindings":
			_battle._hud.bindings.open()
		&"open_guide":
			_battle._hud.field_guide.toggle()
		&"tab_next":
			_battle._hud.bar.cycle(1)
		&"tab_previous":
			_battle._hud.bar.cycle(-1)
		_:
			var command := _orders.action(
				_battle.world, _battle.selection.ids(), action, input.toggle_selection
			)
			_battle._submit(command)
			if _battle._hud.mobile_controls and action in BattleOrders.POINTER_ACTIONS:
				if _orders.armed_action.is_empty():
					_battle._hud.touch.reset_mode()
				else:
					_battle._hud.touch.arm_order()
					_battle._hud.bar.hide()


func _handle_pointer(action: StringName, input: BattleInput) -> void:
	var event := input.event
	var mouse := event as InputEventMouseButton
	var point := mouse.position if mouse != null else _battle.get_viewport().get_mouse_position()
	match action:
		&"zoom_in":
			_battle._camera.zoom_at(point, 1.1)
		&"zoom_out":
			_battle._camera.zoom_at(point, 1.0 / 1.1)
		&"select":
			_handle_selection(
				point,
				event.is_pressed(),
				mouse != null and mouse.double_click,
				input.toggle_selection
			)
		&"order":
			_handle_order(point, event.is_pressed(), input.toggle_selection)


func _handle_selection(
	viewport_point: Vector2, pressed: bool, double_click: bool, toggle: bool
) -> void:
	var viewport_to_battle := _battle.get_global_transform_with_canvas().affine_inverse()
	var point := viewport_to_battle * viewport_point
	_battle._campaign.stop_recruiting()
	if pressed and _siege_requests.place(_battle.world, point):
		_battle._hud.tower_popup.hide()
		_battle._hud.sounds.build()
		return
	if pressed:
		_dragging = true
		_drag_start = point
		_touch.selection_start = viewport_point
		_double_click = double_click
	elif _dragging:
		_dragging = false
		var alpha := _battle.ticker.drawn_alpha
		var units := _battle.world.units
		if _touch.selection_start.distance_to(viewport_point) < CLICK_DISTANCE:
			if _double_click and not toggle and RangedPostInput.compact_at(_battle, point, alpha):
				return
			if _handle_engine_click(point):
				return
			_battle._hud.engines.clear_field_selection()
			var size := _battle.get_viewport_rect().size
			var popup := _battle._hud.wall_popup
			if _open_tower(point):
				return
			_battle._hud.tower_popup.hide()
			var building_popup := _battle._hud.building_popup
			if (
				not _battle._story.open
				and _battle.scenario == 0
				and building_popup.try_open(
					_battle.world, point, viewport_point, size, _battle._courtyard_plots()
				)
			):
				popup.hide()
				if building_popup.kind == "barracks" and _battle._campaign.state.can_manage():
					_battle._hud.show_recruitment()
				return
			building_popup.hide()
			if (
				not _battle._story.open
				and popup.try_open(_battle.world, point, viewport_point, size)
			):
				return
			popup.hide()
			_startle(point)
			var visible := viewport_to_battle * _battle.get_viewport_rect()
			_battle.selection.select_at(
				units, point, visible, BATTLE_PROJECTION, alpha, toggle, _double_click
			)
		else:
			_battle._hud.tower_popup.hide()
			_battle._hud.building_popup.hide()
			_battle._hud.engines.clear_field_selection()
			var rect := Rect2(_drag_start, point - _drag_start).abs()
			_battle.selection.select_rect(units, rect, BATTLE_PROJECTION, alpha, toggle)


## A click past the edge of the field scares the herds and birds of the countryside there.
func _startle(point: Vector2) -> void:
	var field := BATTLE_PROJECTION * _battle.world.bounds
	if not field.has_point(point) and _battle._poke_countryside(point):
		_battle._hud.sounds.flutter()


func _handle_engine_click(point: Vector2) -> bool:
	var panel := _battle._hud.engines
	if not panel.visible or _battle.world.assault_player == null:
		return false
	var siege := _battle.world.siege
	if panel.place_camp(_battle.world, point):
		return true
	if panel.target_at(siege, point):
		return true
	if not panel._combat.visible:
		return false
	var engine := SiegePicking.pick_player_engine(_battle.world, point)
	if engine < 0 or not panel.choose_on_field(engine):
		return false
	_battle.selection.clear()
	return true


func _attempt_tower_focus(point: Vector2) -> bool:
	var popup := _battle._hud.tower_popup
	if not popup.focus_armed():
		return false
	var command := popup.focus_order(_battle.world, point)
	if command != null:
		_battle._submit(command)
	return true


func _open_tower(point: Vector2) -> bool:
	if _attempt_tower_focus(point):
		return true
	var hud := _battle._hud
	if not hud.tower_popup.try_open(_battle.world, point, _battle.ticker.drawn_alpha):
		return false
	hud.wall_popup.hide()
	hud.building_popup.hide()
	return true


## A box whose release never reached the field (over a panel or the window edge) ends here.
func _finish_lost_drag() -> void:
	if _gesture.active and not Input.is_action_pressed(&"order"):
		_gesture.cancel()
	if _dragging and not _touch.active() and not Input.is_action_pressed(&"select"):
		_handle_selection(_battle.get_viewport().get_mouse_position(), false, false, false)


func _handle_order(viewport_point: Vector2, pressed: bool, queued: bool) -> void:
	if pressed:
		_battle._hud.tower_popup.hide()
	if _siege_requests.placing.active:
		_siege_requests.placing.cancel()  # a right click stops building
		return
	var projected := _battle.get_global_transform_with_canvas().affine_inverse() * viewport_point
	if _preset >= 0:
		if pressed:
			_place_preset(BATTLE_PROJECTION.affine_inverse() * projected, queued)
		return
	var engines := _battle._hud.engines
	if engines.visible and engines.camp_armed():
		if pressed:
			engines.cancel_camp()
		return
	if engines.visible and _battle.world.assault_player != null:
		var targeted := pressed and engines.target_at(_battle.world.siege, projected, true)
		if targeted:
			_gesture.cancel()
		if targeted or engines.aiming:
			return
	if _battle.scenario == 0 and _battle._campaign.state.can_manage():
		# Preparations: the right click posts the selected squads, a drag lines them up.
		var point := BATTLE_PROJECTION.affine_inverse() * projected
		if pressed:
			_gesture.press(point, viewport_point)
			_gesture.posting = true
		elif _gesture.dragged(viewport_point):
			_gesture.cancel()
			_battle._campaign.post_line(
				_battle.world, _battle.selection.ids(), _gesture.start, point
			)
		elif _gesture.active:
			_gesture.cancel()
			var siege := _battle.world.siege
			var index := -1
			if not _battle._campaign.state.story_assault:
				index = SiegePicking.pick_garrison_wall(siege, projected)
			_battle._campaign.post(_battle.world, _battle.selection.ids(), point, index)
		return
	if pressed:
		_gesture.press(BATTLE_PROJECTION.affine_inverse() * projected, viewport_point)
		return
	var alpha := _battle.ticker.drawn_alpha
	var command := _gesture.release(
		_battle.world, _battle.selection, _orders, projected, viewport_point, queued, alpha
	)
	if command != null:
		_battle._submit(command)


## A side button or key: the squads that guard that side of the castle (more of them with the
## selection modifier or while several squads are being picked by touch), and the camera there.
func _pick_side(side: int, add: bool) -> void:
	var world := _battle.world
	if not CastleSides.known(world) or world.attacker_controlled:
		return
	var hud := _battle._hud
	_battle._campaign.stop_recruiting()
	var ids := SideButtons.squads_of(world, side)
	if add or (hud.mobile_controls and hud.touch.mode == TouchBar.Mode.SELECT):
		_battle.selection.add_ids(ids)
	elif not ids.is_empty():
		_battle.selection.select_ids(ids)
	_preset = -1
	hud.squad_tray.say(tr("No free squads on this side.") if ids.is_empty() else "")
	_battle._camera.center_on(BattleSpace.project(SideButtons.focus_of(world, side)))


func _focus_selection() -> void:
	var squads := FormationPlan.collect(_battle.world, _battle.selection.ids())
	if not squads.is_empty():
		_battle._camera.center_on(BattleSpace.project(FormationPlan.center_of(squads)))
